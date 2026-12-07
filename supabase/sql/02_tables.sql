-- ============================================================================
-- 02_tables.sql
-- 核心云端业务表（不包含猫咪头像、记录照片与首页磁贴布局，以最大化节省免费额度）
-- ============================================================================

-- 1. 用户资料表（与 auth.users 1:1 绑定）
CREATE TABLE IF NOT EXISTS public.profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  username TEXT NOT NULL,
  username_lower TEXT GENERATED ALWAYS AS (lower(username)) STORED,
  display_name TEXT NOT NULL,
  avatar_key TEXT NOT NULL DEFAULT 'cream_paw',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT profiles_username_format_chk CHECK (
    username ~ '^[A-Za-z0-9_]{3,24}$'
  ),
  CONSTRAINT profiles_display_name_len_chk CHECK (
    char_length(btrim(display_name)) BETWEEN 1 AND 32
  ),
  CONSTRAINT profiles_avatar_key_len_chk CHECK (
    char_length(btrim(avatar_key)) BETWEEN 1 AND 32
  )
);

-- 2. 猫咪共享档案表（不存 avatar_path / sort_order）
CREATE TABLE IF NOT EXISTS public.cats (
  id UUID PRIMARY KEY,
  share_code TEXT NOT NULL UNIQUE,
  owner_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  name TEXT NOT NULL,
  birthday BIGINT NULL,
  gender TEXT NOT NULL DEFAULT 'unknown',
  breed TEXT NULL,
  is_neutered BOOLEAN NOT NULL DEFAULT false,
  adopted_at BIGINT NULL,
  theme_color_index INTEGER NOT NULL DEFAULT 0,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL,
  deleted_at BIGINT NULL,
  updated_by UUID NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  server_updated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
  sync_seq BIGINT NOT NULL DEFAULT nextval('public.sync_seq_global'),
  CONSTRAINT cats_share_code_format_chk CHECK (
    share_code ~ '^CAT-[A-Z2-9]{8}$'
  ),
  CONSTRAINT cats_name_len_chk CHECK (
    char_length(btrim(name)) BETWEEN 1 AND 256
  ),
  CONSTRAINT cats_gender_chk CHECK (
    gender IN ('male', 'female', 'unknown')
  ),
  CONSTRAINT cats_breed_len_chk CHECK (
    breed IS NULL OR char_length(breed) <= 256
  ),
  CONSTRAINT cats_theme_color_chk CHECK (
    theme_color_index BETWEEN 0 AND 5
  )
);

-- 3. 猫咪共同管理成员表（方案 A：owner 创建者 + admin 共同管理员）
CREATE TABLE IF NOT EXISTS public.cat_members (
  cat_id UUID NOT NULL REFERENCES public.cats(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  role TEXT NOT NULL,
  joined_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (cat_id, user_id),
  CONSTRAINT cat_members_role_chk CHECK (role IN ('owner', 'admin'))
);

-- 4. 邀请方式 1：猫咪邀请码表
CREATE TABLE IF NOT EXISTS public.cat_invite_codes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  cat_id UUID NOT NULL REFERENCES public.cats(id) ON DELETE CASCADE,
  code TEXT NOT NULL UNIQUE,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  max_uses INTEGER NOT NULL DEFAULT 1,
  used_count INTEGER NOT NULL DEFAULT 0,
  expires_at TIMESTAMPTZ NOT NULL,
  revoked_at TIMESTAMPTZ NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT cat_invite_codes_code_format_chk CHECK (
    code ~ '^[A-Z2-9]{8}$'
  ),
  CONSTRAINT cat_invite_codes_max_uses_chk CHECK (
    max_uses BETWEEN 1 AND 100
  ),
  CONSTRAINT cat_invite_codes_used_count_chk CHECK (
    used_count >= 0 AND used_count <= max_uses
  )
);

-- 5. 邀请方式 2：按账号（邮箱/用户名）定向邀请表
CREATE TABLE IF NOT EXISTS public.cat_direct_invites (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  cat_id UUID NOT NULL REFERENCES public.cats(id) ON DELETE CASCADE,
  inviter_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  invitee_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  status TEXT NOT NULL DEFAULT 'pending',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  responded_at TIMESTAMPTZ NULL,
  CONSTRAINT cat_direct_invites_not_self_chk CHECK (inviter_id <> invitee_id),
  CONSTRAINT cat_direct_invites_status_chk CHECK (
    status IN ('pending', 'accepted', 'declined', 'revoked')
  )
);

-- 6. 16 类健康与日常记录表（不存 photo_paths，含录入人与修改人）
CREATE TABLE IF NOT EXISTS public.records (
  id UUID PRIMARY KEY,
  cat_id UUID NOT NULL REFERENCES public.cats(id) ON DELETE CASCADE,
  type TEXT NOT NULL,
  occurred_at BIGINT NOT NULL,
  num_value DOUBLE PRECISION NULL,
  text_value TEXT NULL,
  extra_json TEXT NULL,
  created_by UUID NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  updated_by UUID NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL,
  deleted_at BIGINT NULL,
  server_updated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
  sync_seq BIGINT NOT NULL DEFAULT nextval('public.sync_seq_global'),
  CONSTRAINT records_type_len_chk CHECK (
    char_length(btrim(type)) BETWEEN 1 AND 64
  ),
  CONSTRAINT records_text_value_len_chk CHECK (
    text_value IS NULL OR char_length(text_value) <= 65536
  ),
  CONSTRAINT records_extra_json_len_chk CHECK (
    extra_json IS NULL OR char_length(extra_json) <= 65536
  )
);

-- 7. 周期提醒规则表（每只猫每种类型至多一条存活规则）
CREATE TABLE IF NOT EXISTS public.reminder_rules (
  id UUID PRIMARY KEY,
  cat_id UUID NOT NULL REFERENCES public.cats(id) ON DELETE CASCADE,
  record_type TEXT NOT NULL,
  interval_days INTEGER NOT NULL,
  advance_days INTEGER NOT NULL DEFAULT 3,
  enabled BOOLEAN NOT NULL DEFAULT true,
  updated_by UUID NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL,
  deleted_at BIGINT NULL,
  server_updated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
  sync_seq BIGINT NOT NULL DEFAULT nextval('public.sync_seq_global'),
  CONSTRAINT reminder_rules_type_len_chk CHECK (
    char_length(btrim(record_type)) BETWEEN 1 AND 64
  ),
  CONSTRAINT reminder_rules_interval_chk CHECK (
    interval_days BETWEEN 1 AND 3650
  ),
  CONSTRAINT reminder_rules_advance_chk CHECK (
    advance_days >= 0 AND advance_days <= interval_days
  )
);
