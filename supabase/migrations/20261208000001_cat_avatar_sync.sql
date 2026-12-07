-- ============================================================================
-- 20261208000001_cat_avatar_sync.sql
-- 支持猫咪头像云同步（私有 Storage 桶 cat-avatars + cats.avatar_version）；
-- 记录照片（records.photo_paths）仍严格仅保存在本机，不上传云端。
-- ============================================================================

-- 1. public.cats 增加 avatar_version 列（记录云端头像内容版本号，NULL 表示无头像）
ALTER TABLE public.cats
  ADD COLUMN IF NOT EXISTS avatar_version TEXT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'cats_avatar_version_len_chk'
      AND conrelid = 'public.cats'::regclass
  ) THEN
    ALTER TABLE public.cats
      ADD CONSTRAINT cats_avatar_version_len_chk CHECK (
        avatar_version IS NULL OR char_length(btrim(avatar_version)) BETWEEN 1 AND 64
      );
  END IF;
END;
$$;

-- 2. 私有 Storage 桶 cat-avatars（仅限同猫成员通过 RLS 读写，单张上限 1 MB）
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'cat-avatars',
  'cat-avatars',
  false,
  1048576,
  ARRAY['image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO UPDATE
SET public = EXCLUDED.public,
    file_size_limit = EXCLUDED.file_size_limit,
    allowed_mime_types = EXCLUDED.allowed_mime_types;

-- 3. 私有 RLS 辅助函数：严格校验对象路径为 <cat_uuid>/avatar.jpg 且当前用户为该猫成员
CREATE OR REPLACE FUNCTION private.is_cat_member_avatar_object(p_name TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_folders TEXT[];
  v_cat_id UUID;
  v_uid UUID := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL OR p_name IS NULL THEN
    RETURN false;
  END IF;
  v_folders := storage.foldername(p_name);
  IF v_folders IS NULL OR array_length(v_folders, 1) <> 1 THEN
    RETURN false;
  END IF;
  IF storage.filename(p_name) <> 'avatar.jpg' THEN
    RETURN false;
  END IF;
  BEGIN
    v_cat_id := v_folders[1]::UUID;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;
  END;
  RETURN EXISTS (
    SELECT 1
    FROM public.cat_members cm
    WHERE cm.cat_id = v_cat_id
      AND cm.user_id = v_uid
  );
END;
$$;

REVOKE ALL ON FUNCTION private.is_cat_member_avatar_object(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_cat_member_avatar_object(TEXT) TO authenticated;

-- 4. storage.objects RLS 策略（upsert 需同时允许 SELECT + INSERT + UPDATE，移除头像需 DELETE）
DROP POLICY IF EXISTS "cat_avatars_select_member" ON storage.objects;
CREATE POLICY "cat_avatars_select_member"
  ON storage.objects
  FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'cat-avatars'
    AND (SELECT private.is_cat_member_avatar_object(name))
  );

DROP POLICY IF EXISTS "cat_avatars_insert_member" ON storage.objects;
CREATE POLICY "cat_avatars_insert_member"
  ON storage.objects
  FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'cat-avatars'
    AND (SELECT private.is_cat_member_avatar_object(name))
  );

DROP POLICY IF EXISTS "cat_avatars_update_member" ON storage.objects;
CREATE POLICY "cat_avatars_update_member"
  ON storage.objects
  FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'cat-avatars'
    AND (SELECT private.is_cat_member_avatar_object(name))
  )
  WITH CHECK (
    bucket_id = 'cat-avatars'
    AND (SELECT private.is_cat_member_avatar_object(name))
  );

DROP POLICY IF EXISTS "cat_avatars_delete_member" ON storage.objects;
CREATE POLICY "cat_avatars_delete_member"
  ON storage.objects
  FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'cat-avatars'
    AND (SELECT private.is_cat_member_avatar_object(name))
  );

-- 5. 升级 upsert_cat RPC：支持同步 avatar_version（带默认值向后兼容旧客户端）
DROP FUNCTION IF EXISTS public.upsert_cat(
  UUID, TEXT, BIGINT, TEXT, TEXT, BOOLEAN, BIGINT, INTEGER, BIGINT, BIGINT, BIGINT
);

CREATE OR REPLACE FUNCTION public.upsert_cat(
  p_id UUID,
  p_name TEXT,
  p_birthday BIGINT,
  p_gender TEXT,
  p_breed TEXT,
  p_is_neutered BOOLEAN,
  p_adopted_at BIGINT,
  p_theme_color_index INTEGER,
  p_created_at BIGINT,
  p_updated_at BIGINT,
  p_deleted_at BIGINT,
  p_avatar_version TEXT DEFAULT NULL,
  p_update_avatar BOOLEAN DEFAULT false
)
RETURNS public.cats
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_existing public.cats;
  v_role TEXT;
  v_result public.cats;
  v_name TEXT := btrim(coalesce(p_name, ''));
  v_avatar_version TEXT := nullif(btrim(coalesce(p_avatar_version, '')), '');
  v_share_code TEXT;
  v_now TIMESTAMPTZ := clock_timestamp();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;
  IF char_length(v_name) < 1 OR char_length(v_name) > 256 THEN
    RAISE EXCEPTION 'INVALID_CAT_NAME' USING ERRCODE = '22023';
  END IF;
  IF v_avatar_version IS NOT NULL AND char_length(v_avatar_version) > 64 THEN
    RAISE EXCEPTION 'INVALID_AVATAR_VERSION' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_existing
  FROM public.cats
  WHERE id = p_id
  FOR UPDATE;

  IF NOT FOUND THEN
    IF p_deleted_at IS NOT NULL THEN
      RAISE EXCEPTION 'CAT_ALREADY_DELETED' USING ERRCODE = 'P0002';
    END IF;

    v_share_code := private.next_unique_cat_share_code();

    INSERT INTO public.cats (
      id, share_code, owner_id, name, birthday, gender, breed,
      is_neutered, adopted_at, theme_color_index, avatar_version,
      created_at, updated_at, deleted_at, updated_by,
      server_updated_at, sync_seq
    )
    VALUES (
      p_id, v_share_code, v_uid, v_name, p_birthday, coalesce(p_gender, 'unknown'),
      p_breed, coalesce(p_is_neutered, false), p_adopted_at,
      coalesce(p_theme_color_index, 0),
      CASE WHEN p_update_avatar THEN v_avatar_version ELSE NULL END,
      p_created_at, p_updated_at, NULL, v_uid,
      v_now, nextval('public.sync_seq_global')
    )
    RETURNING * INTO v_result;

    INSERT INTO public.cat_members (cat_id, user_id, role)
    VALUES (p_id, v_uid, 'owner');

    RETURN v_result;
  END IF;

  SELECT cm.role INTO v_role
  FROM public.cat_members cm
  WHERE cm.cat_id = p_id AND cm.user_id = v_uid;

  IF v_role IS NULL THEN
    RAISE EXCEPTION 'FORBIDDEN_NOT_MEMBER' USING ERRCODE = '42501';
  END IF;

  IF v_existing.deleted_at IS NOT NULL THEN
    RETURN v_existing;
  END IF;

  IF p_deleted_at IS NOT NULL THEN
    IF v_role <> 'owner' THEN
      RAISE EXCEPTION 'FORBIDDEN_ONLY_OWNER_CAN_DELETE_CAT' USING ERRCODE = '42501';
    END IF;

    UPDATE public.cats
    SET deleted_at = p_deleted_at,
        updated_at = GREATEST(updated_at, p_updated_at),
        updated_by = v_uid,
        server_updated_at = v_now,
        sync_seq = nextval('public.sync_seq_global')
    WHERE id = p_id
    RETURNING * INTO v_result;

    UPDATE public.records
    SET deleted_at = p_deleted_at,
        updated_at = GREATEST(updated_at, p_updated_at),
        updated_by = v_uid,
        server_updated_at = v_now,
        sync_seq = nextval('public.sync_seq_global')
    WHERE cat_id = p_id AND deleted_at IS NULL;

    UPDATE public.reminder_rules
    SET deleted_at = p_deleted_at,
        updated_at = GREATEST(updated_at, p_updated_at),
        updated_by = v_uid,
        server_updated_at = v_now,
        sync_seq = nextval('public.sync_seq_global')
    WHERE cat_id = p_id AND deleted_at IS NULL;

    UPDATE public.cat_invite_codes
    SET revoked_at = coalesce(revoked_at, now())
    WHERE cat_id = p_id AND revoked_at IS NULL;

    UPDATE public.cat_direct_invites
    SET status = 'revoked', responded_at = coalesce(responded_at, now())
    WHERE cat_id = p_id AND status = 'pending';

    RETURN v_result;
  END IF;

  IF p_updated_at >= v_existing.updated_at THEN
    UPDATE public.cats
    SET name = v_name,
        birthday = p_birthday,
        gender = coalesce(p_gender, 'unknown'),
        breed = p_breed,
        is_neutered = coalesce(p_is_neutered, false),
        adopted_at = p_adopted_at,
        theme_color_index = coalesce(p_theme_color_index, 0),
        avatar_version = CASE
          WHEN p_update_avatar THEN v_avatar_version
          ELSE avatar_version
        END,
        updated_at = p_updated_at,
        updated_by = v_uid,
        server_updated_at = v_now,
        sync_seq = nextval('public.sync_seq_global')
    WHERE id = p_id
    RETURNING * INTO v_result;
    RETURN v_result;
  END IF;

  RETURN v_existing;
END;
$$;

REVOKE ALL ON FUNCTION public.upsert_cat(
  UUID, TEXT, BIGINT, TEXT, TEXT, BOOLEAN, BIGINT, INTEGER, BIGINT, BIGINT, BIGINT, TEXT, BOOLEAN
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.upsert_cat(
  UUID, TEXT, BIGINT, TEXT, TEXT, BOOLEAN, BIGINT, INTEGER, BIGINT, BIGINT, BIGINT, TEXT, BOOLEAN
) TO authenticated;

-- 6. 升级 pull_sync_bundle RPC：cats 列表中返回 avatar_version
CREATE OR REPLACE FUNCTION public.pull_sync_bundle(
  p_cat_cursors JSONB DEFAULT '{}'::JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_server_now TIMESTAMPTZ := clock_timestamp();
  v_my_profile JSONB;
  v_cats JSONB;
  v_records JSONB;
  v_rules JSONB;
  v_profiles JSONB;
  v_members JSONB;
  v_incoming_count INTEGER;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;

  SELECT jsonb_build_object(
    'id', p.id,
    'username', p.username,
    'display_name', p.display_name,
    'avatar_key', p.avatar_key,
    'updated_at', p.updated_at
  )
  INTO v_my_profile
  FROM public.profiles p
  WHERE p.id = v_uid;

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'id', c.id,
      'share_code', c.share_code,
      'owner_id', c.owner_id,
      'my_role', cm.role,
      'name', c.name,
      'birthday', c.birthday,
      'gender', c.gender,
      'breed', c.breed,
      'is_neutered', c.is_neutered,
      'adopted_at', c.adopted_at,
      'theme_color_index', c.theme_color_index,
      'avatar_version', c.avatar_version,
      'created_at', c.created_at,
      'updated_at', c.updated_at,
      'deleted_at', c.deleted_at,
      'server_updated_at', c.server_updated_at,
      'sync_seq', c.sync_seq
    )
    ORDER BY c.created_at ASC, c.id ASC
  ), '[]'::JSONB)
  INTO v_cats
  FROM public.cat_members cm
  JOIN public.cats c ON c.id = cm.cat_id
  WHERE cm.user_id = v_uid;

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'cat_id', m.cat_id,
      'user_id', m.user_id,
      'role', m.role,
      'joined_at', m.joined_at
    )
  ), '[]'::JSONB)
  INTO v_members
  FROM public.cat_members my_m
  JOIN public.cat_members m ON m.cat_id = my_m.cat_id
  WHERE my_m.user_id = v_uid;

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'id', p.id,
      'username', p.username,
      'display_name', p.display_name,
      'avatar_key', p.avatar_key
    )
  ), '[]'::JSONB)
  INTO v_profiles
  FROM public.profiles p
  WHERE p.id = v_uid
     OR p.id IN (
       SELECT DISTINCT m.user_id
       FROM public.cat_members my_m
       JOIN public.cat_members m ON m.cat_id = my_m.cat_id
       WHERE my_m.user_id = v_uid
     )
     OR p.id IN (
       SELECT DISTINCT r.created_by
       FROM public.cat_members my_m
       JOIN public.records r ON r.cat_id = my_m.cat_id
       WHERE my_m.user_id = v_uid AND r.created_by IS NOT NULL
     );

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'id', r.id,
      'cat_id', r.cat_id,
      'type', r.type,
      'occurred_at', r.occurred_at,
      'num_value', r.num_value,
      'text_value', r.text_value,
      'extra_json', r.extra_json,
      'created_by', r.created_by,
      'updated_by', r.updated_by,
      'created_at', r.created_at,
      'updated_at', r.updated_at,
      'deleted_at', r.deleted_at,
      'server_updated_at', r.server_updated_at,
      'sync_seq', r.sync_seq
    )
    ORDER BY r.sync_seq ASC
  ), '[]'::JSONB)
  INTO v_records
  FROM public.cat_members cm
  JOIN public.records r ON r.cat_id = cm.cat_id
  WHERE cm.user_id = v_uid
    AND (
      coalesce(p_cat_cursors ->> cm.cat_id::TEXT, '') = ''
      OR r.server_updated_at >= ((p_cat_cursors ->> cm.cat_id::TEXT)::TIMESTAMPTZ - INTERVAL '10 seconds')
    );

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'id', rr.id,
      'cat_id', rr.cat_id,
      'record_type', rr.record_type,
      'interval_days', rr.interval_days,
      'advance_days', rr.advance_days,
      'enabled', rr.enabled,
      'created_at', rr.created_at,
      'updated_at', rr.updated_at,
      'deleted_at', rr.deleted_at,
      'server_updated_at', rr.server_updated_at,
      'sync_seq', rr.sync_seq
    )
    ORDER BY rr.sync_seq ASC
  ), '[]'::JSONB)
  INTO v_rules
  FROM public.cat_members cm
  JOIN public.reminder_rules rr ON rr.cat_id = cm.cat_id
  WHERE cm.user_id = v_uid
    AND (
      coalesce(p_cat_cursors ->> cm.cat_id::TEXT, '') = ''
      OR rr.server_updated_at >= ((p_cat_cursors ->> cm.cat_id::TEXT)::TIMESTAMPTZ - INTERVAL '10 seconds')
    );

  SELECT count(*) INTO v_incoming_count
  FROM public.cat_direct_invites di
  JOIN public.cats c ON c.id = di.cat_id AND c.deleted_at IS NULL
  WHERE di.invitee_id = v_uid
    AND di.status = 'pending';

  RETURN jsonb_build_object(
    'server_now', v_server_now,
    'my_profile', v_my_profile,
    'cats', v_cats,
    'cat_members', v_members,
    'profiles', v_profiles,
    'records', v_records,
    'reminder_rules', v_rules,
    'incoming_invites_count', v_incoming_count
  );
END;
$$;
