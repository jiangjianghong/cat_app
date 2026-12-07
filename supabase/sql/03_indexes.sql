-- ============================================================================
-- 03_indexes.sql
-- 唯一约束索引、外键索引、RLS 查询索引与增量同步游标索引
-- ============================================================================

-- profiles
CREATE UNIQUE INDEX IF NOT EXISTS profiles_username_lower_uidx
  ON public.profiles (username_lower);

-- cats
CREATE INDEX IF NOT EXISTS cats_owner_id_idx
  ON public.cats (owner_id);
CREATE INDEX IF NOT EXISTS cats_updated_by_idx
  ON public.cats (updated_by)
  WHERE updated_by IS NOT NULL;
CREATE INDEX IF NOT EXISTS cats_server_updated_at_idx
  ON public.cats (server_updated_at);

-- cat_members
CREATE INDEX IF NOT EXISTS cat_members_user_id_cat_id_idx
  ON public.cat_members (user_id, cat_id);
CREATE UNIQUE INDEX IF NOT EXISTS cat_members_single_owner_uidx
  ON public.cat_members (cat_id)
  WHERE role = 'owner';

-- cat_invite_codes
CREATE INDEX IF NOT EXISTS cat_invite_codes_cat_id_idx
  ON public.cat_invite_codes (cat_id);
CREATE INDEX IF NOT EXISTS cat_invite_codes_created_by_idx
  ON public.cat_invite_codes (created_by);

-- cat_direct_invites
CREATE INDEX IF NOT EXISTS cat_direct_invites_cat_id_idx
  ON public.cat_direct_invites (cat_id);
CREATE INDEX IF NOT EXISTS cat_direct_invites_inviter_id_idx
  ON public.cat_direct_invites (inviter_id);
CREATE INDEX IF NOT EXISTS cat_direct_invites_invitee_status_idx
  ON public.cat_direct_invites (invitee_id, status);
CREATE UNIQUE INDEX IF NOT EXISTS cat_direct_invites_pending_uidx
  ON public.cat_direct_invites (cat_id, invitee_id)
  WHERE status = 'pending';

-- records
CREATE INDEX IF NOT EXISTS records_cat_server_updated_idx
  ON public.records (cat_id, server_updated_at);
CREATE INDEX IF NOT EXISTS records_cat_type_occurred_idx
  ON public.records (cat_id, type, occurred_at DESC);
CREATE INDEX IF NOT EXISTS records_created_by_idx
  ON public.records (created_by)
  WHERE created_by IS NOT NULL;
CREATE INDEX IF NOT EXISTS records_updated_by_idx
  ON public.records (updated_by)
  WHERE updated_by IS NOT NULL;

-- reminder_rules
CREATE INDEX IF NOT EXISTS reminder_rules_cat_server_updated_idx
  ON public.reminder_rules (cat_id, server_updated_at);
CREATE INDEX IF NOT EXISTS reminder_rules_updated_by_idx
  ON public.reminder_rules (updated_by)
  WHERE updated_by IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS reminder_rules_cat_type_alive_uidx
  ON public.reminder_rules (cat_id, record_type)
  WHERE deleted_at IS NULL;
