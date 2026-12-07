-- ============================================================================
-- 04_functions_and_triggers.sql
-- 私有辅助函数、用户注册触发器与业务 RPC 函数
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. 私有辅助函数（不暴露给 PostgREST）
-- ----------------------------------------------------------------------------

-- 生成无歧义短码（排除 0/O/1/I）
CREATE OR REPLACE FUNCTION private.generate_short_code(
  p_prefix TEXT,
  p_len INTEGER
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_alphabet CONSTANT TEXT := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_bytes BYTEA;
  v_result TEXT := coalesce(p_prefix, '');
  v_i INTEGER;
  v_idx INTEGER;
BEGIN
  IF p_len < 4 OR p_len > 32 THEN
    RAISE EXCEPTION 'INVALID_CODE_LENGTH';
  END IF;
  v_bytes := extensions.gen_random_bytes(p_len);
  FOR v_i IN 0..(p_len - 1) LOOP
    v_idx := (get_byte(v_bytes, v_i) % length(v_alphabet)) + 1;
    v_result := v_result || substr(v_alphabet, v_idx, 1);
  END LOOP;
  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION private.generate_short_code(TEXT, INTEGER)
  FROM PUBLIC, anon, authenticated;

-- 生成唯一猫咪短码 CAT-XXXXXXXX
CREATE OR REPLACE FUNCTION private.next_unique_cat_share_code()
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_code TEXT;
  v_attempt INTEGER := 0;
BEGIN
  LOOP
    v_attempt := v_attempt + 1;
    v_code := private.generate_short_code('CAT-', 8);
    IF NOT EXISTS (SELECT 1 FROM public.cats WHERE share_code = v_code) THEN
      RETURN v_code;
    END IF;
    IF v_attempt >= 20 THEN
      RAISE EXCEPTION 'FAILED_TO_GENERATE_SHARE_CODE';
    END IF;
  END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION private.next_unique_cat_share_code()
  FROM PUBLIC, anon, authenticated;

-- 生成唯一 8 位邀请码
CREATE OR REPLACE FUNCTION private.next_unique_invite_code()
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_code TEXT;
  v_attempt INTEGER := 0;
BEGIN
  LOOP
    v_attempt := v_attempt + 1;
    v_code := private.generate_short_code('', 8);
    IF NOT EXISTS (SELECT 1 FROM public.cat_invite_codes WHERE code = v_code) THEN
      RETURN v_code;
    END IF;
    IF v_attempt >= 20 THEN
      RAISE EXCEPTION 'FAILED_TO_GENERATE_INVITE_CODE';
    END IF;
  END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION private.next_unique_invite_code()
  FROM PUBLIC, anon, authenticated;

-- RLS 辅助：判断当前登录用户是否为某只猫的成员
CREATE OR REPLACE FUNCTION private.is_cat_member(p_cat_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.cat_members cm
    WHERE cm.cat_id = p_cat_id
      AND cm.user_id = (SELECT auth.uid())
  );
$$;

-- RLS 辅助：判断当前登录用户是否为某只猫的创建者
CREATE OR REPLACE FUNCTION private.is_cat_owner(p_cat_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.cat_members cm
    WHERE cm.cat_id = p_cat_id
      AND cm.user_id = (SELECT auth.uid())
      AND cm.role = 'owner'
  );
$$;

-- RLS 辅助：判断是否可查看另一用户的基础档案（同猫共同管理员或存在定向邀请关系）
CREATE OR REPLACE FUNCTION private.can_view_profile(p_target_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT
    p_target_user_id = (SELECT auth.uid())
    OR EXISTS (
      SELECT 1
      FROM public.cat_members m1
      JOIN public.cat_members m2 ON m1.cat_id = m2.cat_id
      WHERE m1.user_id = (SELECT auth.uid())
        AND m2.user_id = p_target_user_id
    )
    OR EXISTS (
      SELECT 1
      FROM public.cat_direct_invites di
      WHERE (di.inviter_id = (SELECT auth.uid()) AND di.invitee_id = p_target_user_id)
         OR (di.invitee_id = (SELECT auth.uid()) AND di.inviter_id = p_target_user_id)
    );
$$;

-- RLS 辅助：用于 Realtime 频道鉴权（topic 格式为 cat:<uuid>）
CREATE OR REPLACE FUNCTION private.is_cat_member_topic(p_topic TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cat_id UUID;
BEGIN
  IF p_topic IS NULL OR left(p_topic, 4) <> 'cat:' THEN
    RETURN false;
  END IF;
  BEGIN
    v_cat_id := substring(p_topic FROM 5)::UUID;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;
  END;
  RETURN EXISTS (
    SELECT 1
    FROM public.cat_members cm
    WHERE cm.cat_id = v_cat_id
      AND cm.user_id = (SELECT auth.uid())
  );
END;
$$;

-- 仅授予 authenticated 执行上述布尔判断函数（用于 RLS 求值）；private schema 不对外暴露 REST
GRANT USAGE ON SCHEMA private TO authenticated;
REVOKE ALL ON FUNCTION private.is_cat_member(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.is_cat_owner(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.can_view_profile(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.is_cat_member_topic(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_cat_member(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_cat_owner(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_view_profile(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_cat_member_topic(TEXT) TO authenticated;

-- ----------------------------------------------------------------------------
-- 2. 注册触发器：auth.users 插入后自动创建 public.profiles
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION private.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_raw_username TEXT;
  v_username TEXT;
  v_display_name TEXT;
  v_avatar_key TEXT;
BEGIN
  v_raw_username := btrim(coalesce(NEW.raw_user_meta_data ->> 'username', ''));
  IF v_raw_username = '' THEN
    -- 兜底：若通过控制台手动建号未提供 username，生成稳定默认用户名
    v_username := 'user_' || left(replace(NEW.id::TEXT, '-', ''), 8);
  ELSE
    IF v_raw_username !~ '^[A-Za-z0-9_]{3,24}$' THEN
      RAISE EXCEPTION 'INVALID_USERNAME_FORMAT'
        USING HINT = '用户名需为 3-24 位字母、数字或下划线';
    END IF;
    v_username := v_raw_username;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.profiles WHERE username_lower = lower(v_username)
  ) THEN
    RAISE EXCEPTION 'USERNAME_ALREADY_TAKEN'
      USING ERRCODE = '23505';
  END IF;

  v_display_name := btrim(coalesce(NEW.raw_user_meta_data ->> 'display_name', ''));
  IF v_display_name = '' THEN
    v_display_name := v_username;
  END IF;
  v_display_name := left(v_display_name, 32);

  v_avatar_key := btrim(coalesce(NEW.raw_user_meta_data ->> 'avatar_key', ''));
  IF v_avatar_key = '' OR char_length(v_avatar_key) > 32 THEN
    v_avatar_key := 'cream_paw';
  END IF;

  INSERT INTO public.profiles (id, username, display_name, avatar_key)
  VALUES (NEW.id, v_username, v_display_name, v_avatar_key);

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.handle_new_user() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION private.handle_new_user();

-- ----------------------------------------------------------------------------
-- 3. 公开 RPC 函数（仅授予 authenticated 调用，内部严检 auth.uid()）
-- ----------------------------------------------------------------------------

-- 3.1 更新本人昵称与预设头像
CREATE OR REPLACE FUNCTION public.update_my_profile(
  p_display_name TEXT,
  p_avatar_key TEXT
)
RETURNS public.profiles
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_name TEXT := btrim(coalesce(p_display_name, ''));
  v_avatar TEXT := btrim(coalesce(p_avatar_key, ''));
  v_row public.profiles;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;
  IF char_length(v_name) < 1 OR char_length(v_name) > 32 THEN
    RAISE EXCEPTION 'INVALID_DISPLAY_NAME' USING ERRCODE = '22023';
  END IF;
  IF char_length(v_avatar) < 1 OR char_length(v_avatar) > 32 THEN
    RAISE EXCEPTION 'INVALID_AVATAR_KEY' USING ERRCODE = '22023';
  END IF;

  UPDATE public.profiles
  SET display_name = v_name,
      avatar_key = v_avatar,
      updated_at = now()
  WHERE id = v_uid
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'PROFILE_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  RETURN v_row;
END;
$$;

-- 3.2 同步写入猫咪（新增自动成为 owner 并生成唯一短码；更新走 LWW；软删除仅 owner 且级联）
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
  p_deleted_at BIGINT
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
  v_share_code TEXT;
  v_now TIMESTAMPTZ := clock_timestamp();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;
  IF char_length(v_name) < 1 OR char_length(v_name) > 256 THEN
    RAISE EXCEPTION 'INVALID_CAT_NAME' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_existing
  FROM public.cats
  WHERE id = p_id
  FOR UPDATE;

  IF NOT FOUND THEN
    IF p_deleted_at IS NOT NULL THEN
      -- 从未上云就已经在本地删除的猫，无需在云端建立记录
      RAISE EXCEPTION 'CAT_ALREADY_DELETED' USING ERRCODE = 'P0002';
    END IF;

    v_share_code := private.next_unique_cat_share_code();

    INSERT INTO public.cats (
      id, share_code, owner_id, name, birthday, gender, breed,
      is_neutered, adopted_at, theme_color_index,
      created_at, updated_at, deleted_at, updated_by,
      server_updated_at, sync_seq
    )
    VALUES (
      p_id, v_share_code, v_uid, v_name, p_birthday, coalesce(p_gender, 'unknown'),
      p_breed, coalesce(p_is_neutered, false), p_adopted_at,
      coalesce(p_theme_color_index, 0),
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

  -- 已软删的猫不被迟到的编辑复活
  IF v_existing.deleted_at IS NOT NULL THEN
    RETURN v_existing;
  END IF;

  -- 软删除猫咪：仅创建者（owner）允许，且级联软删该猫云端记录与提醒规则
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

  -- 普通更新走 LWW（updated_at 更新者胜出）
  IF p_updated_at >= v_existing.updated_at THEN
    UPDATE public.cats
    SET name = v_name,
        birthday = p_birthday,
        gender = coalesce(p_gender, 'unknown'),
        breed = p_breed,
        is_neutered = coalesce(p_is_neutered, false),
        adopted_at = p_adopted_at,
        theme_color_index = coalesce(p_theme_color_index, 0),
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

-- 3.3 同步写入单条记录（不存照片，保留 created_by 并记录 updated_by，LWW）
CREATE OR REPLACE FUNCTION public.upsert_record(
  p_id UUID,
  p_cat_id UUID,
  p_type TEXT,
  p_occurred_at BIGINT,
  p_num_value DOUBLE PRECISION,
  p_text_value TEXT,
  p_extra_json TEXT,
  p_created_at BIGINT,
  p_updated_at BIGINT,
  p_deleted_at BIGINT
)
RETURNS public.records
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_cat public.cats;
  v_existing public.records;
  v_result public.records;
  v_now TIMESTAMPTZ := clock_timestamp();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;
  IF NOT private.is_cat_member(p_cat_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_NOT_MEMBER' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_cat FROM public.cats WHERE id = p_cat_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'CAT_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  IF v_cat.deleted_at IS NOT NULL AND p_deleted_at IS NULL THEN
    RAISE EXCEPTION 'CAT_DELETED' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_existing
  FROM public.records
  WHERE id = p_id
  FOR UPDATE;

  IF NOT FOUND THEN
    INSERT INTO public.records (
      id, cat_id, type, occurred_at, num_value, text_value, extra_json,
      created_by, updated_by, created_at, updated_at, deleted_at,
      server_updated_at, sync_seq
    )
    VALUES (
      p_id, p_cat_id, p_type, p_occurred_at, p_num_value, p_text_value, p_extra_json,
      v_uid, v_uid, p_created_at, p_updated_at, p_deleted_at,
      v_now, nextval('public.sync_seq_global')
    )
    RETURNING * INTO v_result;
    RETURN v_result;
  END IF;

  IF v_existing.cat_id <> p_cat_id THEN
    RAISE EXCEPTION 'RECORD_CAT_MISMATCH' USING ERRCODE = '42501';
  END IF;

  IF v_existing.deleted_at IS NOT NULL AND p_deleted_at IS NULL THEN
    RETURN v_existing;
  END IF;

  IF p_updated_at >= v_existing.updated_at THEN
    UPDATE public.records
    SET occurred_at = p_occurred_at,
        num_value = p_num_value,
        text_value = p_text_value,
        extra_json = p_extra_json,
        updated_by = v_uid,
        updated_at = p_updated_at,
        deleted_at = coalesce(v_existing.deleted_at, p_deleted_at),
        server_updated_at = v_now,
        sync_seq = nextval('public.sync_seq_global')
    WHERE id = p_id
    RETURNING * INTO v_result;
    RETURN v_result;
  END IF;

  RETURN v_existing;
END;
$$;

-- 3.4 同步写入提醒规则（按 (cat_id, record_type) 自动收敛并发双 UUID，LWW）
CREATE OR REPLACE FUNCTION public.upsert_reminder_rule(
  p_id UUID,
  p_cat_id UUID,
  p_record_type TEXT,
  p_interval_days INTEGER,
  p_advance_days INTEGER,
  p_enabled BOOLEAN,
  p_created_at BIGINT,
  p_updated_at BIGINT,
  p_deleted_at BIGINT
)
RETURNS public.reminder_rules
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_cat public.cats;
  v_existing public.reminder_rules;
  v_result public.reminder_rules;
  v_now TIMESTAMPTZ := clock_timestamp();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;
  IF NOT private.is_cat_member(p_cat_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_NOT_MEMBER' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_cat FROM public.cats WHERE id = p_cat_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'CAT_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  IF v_cat.deleted_at IS NOT NULL AND p_deleted_at IS NULL THEN
    RAISE EXCEPTION 'CAT_DELETED' USING ERRCODE = 'P0002';
  END IF;

  -- 先按主键查，未命中且为存活写入时再按自然键 (cat_id, record_type) 查，避免离线双端产生双 UUID 冲突
  SELECT * INTO v_existing
  FROM public.reminder_rules
  WHERE id = p_id
  FOR UPDATE;

  IF NOT FOUND AND p_deleted_at IS NULL THEN
    SELECT * INTO v_existing
    FROM public.reminder_rules
    WHERE cat_id = p_cat_id
      AND record_type = p_record_type
      AND deleted_at IS NULL
    FOR UPDATE;
  END IF;

  IF NOT FOUND THEN
    INSERT INTO public.reminder_rules (
      id, cat_id, record_type, interval_days, advance_days, enabled,
      updated_by, created_at, updated_at, deleted_at,
      server_updated_at, sync_seq
    )
    VALUES (
      p_id, p_cat_id, p_record_type, p_interval_days, p_advance_days, p_enabled,
      v_uid, p_created_at, p_updated_at, p_deleted_at,
      v_now, nextval('public.sync_seq_global')
    )
    RETURNING * INTO v_result;
    RETURN v_result;
  END IF;

  IF v_existing.cat_id <> p_cat_id THEN
    RAISE EXCEPTION 'REMINDER_CAT_MISMATCH' USING ERRCODE = '42501';
  END IF;

  IF v_existing.deleted_at IS NOT NULL AND p_deleted_at IS NULL THEN
    RETURN v_existing;
  END IF;

  IF p_updated_at >= v_existing.updated_at THEN
    UPDATE public.reminder_rules
    SET interval_days = p_interval_days,
        advance_days = p_advance_days,
        enabled = p_enabled,
        updated_by = v_uid,
        updated_at = p_updated_at,
        deleted_at = coalesce(v_existing.deleted_at, p_deleted_at),
        server_updated_at = v_now,
        sync_seq = nextval('public.sync_seq_global')
    WHERE id = v_existing.id
    RETURNING * INTO v_result;
    RETURN v_result;
  END IF;

  RETURN v_existing;
END;
$$;

-- 3.5 生成邀请码（Owner 与 Admin 均可创建）
CREATE OR REPLACE FUNCTION public.create_cat_invite_code(
  p_cat_id UUID,
  p_expires_hours INTEGER DEFAULT 24,
  p_max_uses INTEGER DEFAULT 1
)
RETURNS public.cat_invite_codes
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_cat public.cats;
  v_code TEXT;
  v_result public.cat_invite_codes;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;
  IF NOT private.is_cat_member(p_cat_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_NOT_MEMBER' USING ERRCODE = '42501';
  END IF;
  IF p_expires_hours < 1 OR p_expires_hours > 720 THEN
    RAISE EXCEPTION 'INVALID_EXPIRES_HOURS' USING ERRCODE = '22023';
  END IF;
  IF p_max_uses < 1 OR p_max_uses > 100 THEN
    RAISE EXCEPTION 'INVALID_MAX_USES' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_cat FROM public.cats WHERE id = p_cat_id AND deleted_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'CAT_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  v_code := private.next_unique_invite_code();

  INSERT INTO public.cat_invite_codes (
    cat_id, code, created_by, max_uses, expires_at
  )
  VALUES (
    p_cat_id, v_code, v_uid, p_max_uses,
    now() + make_interval(hours => p_expires_hours)
  )
  RETURNING * INTO v_result;

  RETURN v_result;
END;
$$;

-- 3.6 撤销邀请码（Owner 可撤销全部，Admin 仅可撤销本人创建的）
CREATE OR REPLACE FUNCTION public.revoke_cat_invite_code(p_invite_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_invite public.cat_invite_codes;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_invite
  FROM public.cat_invite_codes
  WHERE id = p_invite_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVITE_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  IF NOT (private.is_cat_owner(v_invite.cat_id) OR v_invite.created_by = v_uid) THEN
    RAISE EXCEPTION 'FORBIDDEN_CANNOT_REVOKE' USING ERRCODE = '42501';
  END IF;

  UPDATE public.cat_invite_codes
  SET revoked_at = coalesce(revoked_at, now())
  WHERE id = p_invite_id;
END;
$$;

-- 3.7 使用邀请码加入共同管理
CREATE OR REPLACE FUNCTION public.redeem_cat_invite_code(p_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_clean TEXT := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  v_invite public.cat_invite_codes;
  v_cat public.cats;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;
  IF char_length(v_clean) <> 8 THEN
    RAISE EXCEPTION 'INVALID_INVITE_CODE' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_invite
  FROM public.cat_invite_codes
  WHERE code = v_clean
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVITE_CODE_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  IF v_invite.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'INVITE_CODE_REVOKED' USING ERRCODE = 'P0001';
  END IF;
  IF v_invite.expires_at <= now() THEN
    RAISE EXCEPTION 'INVITE_CODE_EXPIRED' USING ERRCODE = 'P0001';
  END IF;
  IF v_invite.used_count >= v_invite.max_uses THEN
    RAISE EXCEPTION 'INVITE_CODE_EXHAUSTED' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_cat
  FROM public.cats
  WHERE id = v_invite.cat_id AND deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'CAT_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.cat_members
    WHERE cat_id = v_cat.id AND user_id = v_uid
  ) THEN
    RETURN jsonb_build_object(
      'cat_id', v_cat.id,
      'cat_name', v_cat.name,
      'share_code', v_cat.share_code,
      'already_member', true
    );
  END IF;

  INSERT INTO public.cat_members (cat_id, user_id, role)
  VALUES (v_cat.id, v_uid, 'admin');

  UPDATE public.cat_invite_codes
  SET used_count = used_count + 1
  WHERE id = v_invite.id;

  -- 若之前存在同猫同人的待处理定向邀请，一并标记为 accepted
  UPDATE public.cat_direct_invites
  SET status = 'accepted', responded_at = now()
  WHERE cat_id = v_cat.id AND invitee_id = v_uid AND status = 'pending';

  RETURN jsonb_build_object(
    'cat_id', v_cat.id,
    'cat_name', v_cat.name,
    'share_code', v_cat.share_code,
    'already_member', false
  );
END;
$$;

-- 3.8 按账号（邮箱或用户名）发起定向邀请（Owner 与 Admin 均可）
CREATE OR REPLACE FUNCTION public.create_cat_direct_invite(
  p_cat_id UUID,
  p_identifier TEXT
)
RETURNS public.cat_direct_invites
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_ident TEXT := btrim(coalesce(p_identifier, ''));
  v_cat public.cats;
  v_target_id UUID;
  v_result public.cat_direct_invites;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;
  IF NOT private.is_cat_member(p_cat_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_NOT_MEMBER' USING ERRCODE = '42501';
  END IF;
  IF v_ident = '' THEN
    RAISE EXCEPTION 'INVALID_IDENTIFIER' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_cat FROM public.cats WHERE id = p_cat_id AND deleted_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'CAT_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  IF position('@' IN v_ident) > 0 THEN
    SELECT u.id INTO v_target_id
    FROM auth.users u
    JOIN public.profiles p ON p.id = u.id
    WHERE lower(u.email) = lower(v_ident)
    LIMIT 1;
  ELSE
    SELECT p.id INTO v_target_id
    FROM public.profiles p
    WHERE p.username_lower = lower(v_ident)
    LIMIT 1;
  END IF;

  IF v_target_id IS NULL THEN
    RAISE EXCEPTION 'TARGET_USER_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  IF v_target_id = v_uid THEN
    RAISE EXCEPTION 'CANNOT_INVITE_SELF' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.cat_members
    WHERE cat_id = p_cat_id AND user_id = v_target_id
  ) THEN
    RAISE EXCEPTION 'USER_ALREADY_MEMBER' USING ERRCODE = '23505';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.cat_direct_invites
    WHERE cat_id = p_cat_id AND invitee_id = v_target_id AND status = 'pending'
  ) THEN
    RAISE EXCEPTION 'INVITE_ALREADY_PENDING' USING ERRCODE = '23505';
  END IF;

  INSERT INTO public.cat_direct_invites (cat_id, inviter_id, invitee_id, status)
  VALUES (p_cat_id, v_uid, v_target_id, 'pending')
  RETURNING * INTO v_result;

  RETURN v_result;
END;
$$;

-- 3.9 响应收到的定向邀请（接受或拒绝）
CREATE OR REPLACE FUNCTION public.respond_cat_direct_invite(
  p_invite_id UUID,
  p_accept BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_invite public.cat_direct_invites;
  v_cat public.cats;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_invite
  FROM public.cat_direct_invites
  WHERE id = p_invite_id
  FOR UPDATE;

  IF NOT FOUND OR v_invite.invitee_id <> v_uid THEN
    RAISE EXCEPTION 'INVITE_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  IF v_invite.status <> 'pending' THEN
    RAISE EXCEPTION 'INVITE_NOT_PENDING' USING ERRCODE = 'P0001';
  END IF;

  IF NOT p_accept THEN
    UPDATE public.cat_direct_invites
    SET status = 'declined', responded_at = now()
    WHERE id = p_invite_id;

    RETURN jsonb_build_object('accepted', false, 'cat_id', v_invite.cat_id);
  END IF;

  SELECT * INTO v_cat
  FROM public.cats
  WHERE id = v_invite.cat_id AND deleted_at IS NULL;

  IF NOT FOUND THEN
    UPDATE public.cat_direct_invites
    SET status = 'revoked', responded_at = now()
    WHERE id = p_invite_id;
    RAISE EXCEPTION 'CAT_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  INSERT INTO public.cat_members (cat_id, user_id, role)
  VALUES (v_cat.id, v_uid, 'admin')
  ON CONFLICT (cat_id, user_id) DO NOTHING;

  UPDATE public.cat_direct_invites
  SET status = 'accepted', responded_at = now()
  WHERE id = p_invite_id;

  RETURN jsonb_build_object(
    'accepted', true,
    'cat_id', v_cat.id,
    'cat_name', v_cat.name,
    'share_code', v_cat.share_code
  );
END;
$$;

-- 3.10 撤销定向邀请（Owner 可撤销全部，Admin 可撤销本人发出的）
CREATE OR REPLACE FUNCTION public.revoke_cat_direct_invite(p_invite_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_invite public.cat_direct_invites;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_invite
  FROM public.cat_direct_invites
  WHERE id = p_invite_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVITE_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  IF NOT (private.is_cat_owner(v_invite.cat_id) OR v_invite.inviter_id = v_uid) THEN
    RAISE EXCEPTION 'FORBIDDEN_CANNOT_REVOKE' USING ERRCODE = '42501';
  END IF;

  UPDATE public.cat_direct_invites
  SET status = 'revoked', responded_at = coalesce(responded_at, now())
  WHERE id = p_invite_id AND status = 'pending';
END;
$$;

-- 3.11 共同管理员退出管理（创建者需先转让创建者或删除猫咪）
CREATE OR REPLACE FUNCTION public.leave_cat(p_cat_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_role TEXT;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;

  SELECT role INTO v_role
  FROM public.cat_members
  WHERE cat_id = p_cat_id AND user_id = v_uid
  FOR UPDATE;

  IF v_role IS NULL THEN
    RAISE EXCEPTION 'FORBIDDEN_NOT_MEMBER' USING ERRCODE = '42501';
  END IF;
  IF v_role = 'owner' THEN
    RAISE EXCEPTION 'OWNER_MUST_TRANSFER_OR_DELETE' USING ERRCODE = 'P0001';
  END IF;

  DELETE FROM public.cat_members
  WHERE cat_id = p_cat_id AND user_id = v_uid;
END;
$$;

-- 3.12 创建者移除共同管理员
CREATE OR REPLACE FUNCTION public.remove_cat_member(
  p_cat_id UUID,
  p_target_user_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_target_role TEXT;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;
  IF NOT private.is_cat_owner(p_cat_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_ONLY_OWNER' USING ERRCODE = '42501';
  END IF;

  SELECT role INTO v_target_role
  FROM public.cat_members
  WHERE cat_id = p_cat_id AND user_id = p_target_user_id
  FOR UPDATE;

  IF v_target_role IS NULL THEN
    RAISE EXCEPTION 'MEMBER_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  IF v_target_role = 'owner' THEN
    RAISE EXCEPTION 'CANNOT_REMOVE_OWNER' USING ERRCODE = 'P0001';
  END IF;

  DELETE FROM public.cat_members
  WHERE cat_id = p_cat_id AND user_id = p_target_user_id;
END;
$$;

-- 3.13 创建者转让猫咪创建者身份给已有共同管理员
CREATE OR REPLACE FUNCTION public.transfer_cat_ownership(
  p_cat_id UUID,
  p_new_owner_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;
  IF p_new_owner_id = v_uid THEN
    RAISE EXCEPTION 'ALREADY_OWNER' USING ERRCODE = '22023';
  END IF;
  IF NOT private.is_cat_owner(p_cat_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_ONLY_OWNER' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.cat_members
    WHERE cat_id = p_cat_id AND user_id = p_new_owner_id AND role = 'admin'
  ) THEN
    RAISE EXCEPTION 'TARGET_NOT_ADMIN' USING ERRCODE = 'P0002';
  END IF;

  -- 先将原 owner 降为 admin，再将目标升为 owner，满足单 owner 唯一索引
  UPDATE public.cat_members
  SET role = 'admin', updated_at = now()
  WHERE cat_id = p_cat_id AND user_id = v_uid;

  UPDATE public.cat_members
  SET role = 'owner', updated_at = now()
  WHERE cat_id = p_cat_id AND user_id = p_new_owner_id;

  UPDATE public.cats
  SET owner_id = p_new_owner_id,
      updated_by = v_uid,
      server_updated_at = clock_timestamp(),
      sync_seq = nextval('public.sync_seq_global')
  WHERE id = p_cat_id;
END;
$$;

-- 3.14 查询本人收到的待处理定向邀请列表
CREATE OR REPLACE FUNCTION public.get_my_incoming_invites()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_items JSONB;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;

  SELECT coalesce(jsonb_agg(row_obj ORDER BY created_at DESC), '[]'::JSONB)
  INTO v_items
  FROM (
    SELECT
      di.created_at,
      jsonb_build_object(
        'id', di.id,
        'cat_id', di.cat_id,
        'cat_name', c.name,
        'share_code', c.share_code,
        'theme_color_index', c.theme_color_index,
        'inviter_id', di.inviter_id,
        'inviter_username', inv.username,
        'inviter_display_name', inv.display_name,
        'inviter_avatar_key', inv.avatar_key,
        'created_at', di.created_at
      ) AS row_obj
    FROM public.cat_direct_invites di
    JOIN public.cats c ON c.id = di.cat_id AND c.deleted_at IS NULL
    JOIN public.profiles inv ON inv.id = di.inviter_id
    WHERE di.invitee_id = v_uid
      AND di.status = 'pending'
  ) sub;

  RETURN v_items;
END;
$$;

-- 3.15 查询单只猫的共享成员、有效邀请码与待处理定向邀请总览
CREATE OR REPLACE FUNCTION public.get_cat_sharing_overview(p_cat_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_cat public.cats;
  v_my_role TEXT;
  v_members JSONB;
  v_codes JSONB;
  v_directs JSONB;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501';
  END IF;

  SELECT role INTO v_my_role
  FROM public.cat_members
  WHERE cat_id = p_cat_id AND user_id = v_uid;

  IF v_my_role IS NULL THEN
    RAISE EXCEPTION 'FORBIDDEN_NOT_MEMBER' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_cat FROM public.cats WHERE id = p_cat_id;

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'user_id', cm.user_id,
      'role', cm.role,
      'joined_at', cm.joined_at,
      'username', p.username,
      'display_name', p.display_name,
      'avatar_key', p.avatar_key
    )
    ORDER BY CASE WHEN cm.role = 'owner' THEN 0 ELSE 1 END, cm.joined_at ASC
  ), '[]'::JSONB)
  INTO v_members
  FROM public.cat_members cm
  JOIN public.profiles p ON p.id = cm.user_id
  WHERE cm.cat_id = p_cat_id;

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'id', ic.id,
      'code', ic.code,
      'created_by', ic.created_by,
      'creator_display_name', p.display_name,
      'max_uses', ic.max_uses,
      'used_count', ic.used_count,
      'expires_at', ic.expires_at,
      'created_at', ic.created_at
    )
    ORDER BY ic.created_at DESC
  ), '[]'::JSONB)
  INTO v_codes
  FROM public.cat_invite_codes ic
  JOIN public.profiles p ON p.id = ic.created_by
  WHERE ic.cat_id = p_cat_id
    AND ic.revoked_at IS NULL
    AND ic.expires_at > now()
    AND ic.used_count < ic.max_uses;

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'id', di.id,
      'inviter_id', di.inviter_id,
      'inviter_display_name', inv.display_name,
      'invitee_id', di.invitee_id,
      'invitee_username', ee.username,
      'invitee_display_name', ee.display_name,
      'invitee_avatar_key', ee.avatar_key,
      'created_at', di.created_at
    )
    ORDER BY di.created_at DESC
  ), '[]'::JSONB)
  INTO v_directs
  FROM public.cat_direct_invites di
  JOIN public.profiles inv ON inv.id = di.inviter_id
  JOIN public.profiles ee ON ee.id = di.invitee_id
  WHERE di.cat_id = p_cat_id
    AND di.status = 'pending';

  RETURN jsonb_build_object(
    'cat_id', v_cat.id,
    'share_code', v_cat.share_code,
    'owner_id', v_cat.owner_id,
    'my_role', v_my_role,
    'members', v_members,
    'active_invite_codes', v_codes,
    'pending_direct_invites', v_directs
  );
END;
$$;

-- 3.16 单次增量同步拉取包（按每只猫独立游标 + 10 秒重叠安全窗口，极大节省免费版请求数）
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

  -- 所有同猫协作成员以及记录录入人的基础档案快照（用于展示记录录入人昵称与头像）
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

  -- 增量拉取 records（新猫无游标则全量，有游标则带 10 秒并发重叠安全窗口）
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

  -- 增量拉取 reminder_rules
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

-- 收紧所有公开 RPC 函数执行权限：仅允许 authenticated 调用
REVOKE ALL ON FUNCTION public.update_my_profile(TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.upsert_cat(UUID, TEXT, BIGINT, TEXT, TEXT, BOOLEAN, BIGINT, INTEGER, BIGINT, BIGINT, BIGINT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.upsert_record(UUID, UUID, TEXT, BIGINT, DOUBLE PRECISION, TEXT, TEXT, BIGINT, BIGINT, BIGINT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.upsert_reminder_rule(UUID, UUID, TEXT, INTEGER, INTEGER, BOOLEAN, BIGINT, BIGINT, BIGINT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_cat_invite_code(UUID, INTEGER, INTEGER) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.revoke_cat_invite_code(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.redeem_cat_invite_code(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_cat_direct_invite(UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.respond_cat_direct_invite(UUID, BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.revoke_cat_direct_invite(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.leave_cat(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.remove_cat_member(UUID, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.transfer_cat_ownership(UUID, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_my_incoming_invites() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_cat_sharing_overview(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.pull_sync_bundle(JSONB) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.update_my_profile(TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.upsert_cat(UUID, TEXT, BIGINT, TEXT, TEXT, BOOLEAN, BIGINT, INTEGER, BIGINT, BIGINT, BIGINT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.upsert_record(UUID, UUID, TEXT, BIGINT, DOUBLE PRECISION, TEXT, TEXT, BIGINT, BIGINT, BIGINT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.upsert_reminder_rule(UUID, UUID, TEXT, INTEGER, INTEGER, BOOLEAN, BIGINT, BIGINT, BIGINT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_cat_invite_code(UUID, INTEGER, INTEGER) TO authenticated;
GRANT EXECUTE ON FUNCTION public.revoke_cat_invite_code(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.redeem_cat_invite_code(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_cat_direct_invite(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.respond_cat_direct_invite(UUID, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.revoke_cat_direct_invite(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.leave_cat(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.remove_cat_member(UUID, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.transfer_cat_ownership(UUID, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_my_incoming_invites() TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_cat_sharing_overview(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.pull_sync_bundle(JSONB) TO authenticated;
