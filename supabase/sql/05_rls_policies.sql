-- ============================================================================
-- 05_rls_policies.sql
-- 最小权限授权 + 全表行级安全（RLS）策略
-- ============================================================================

-- 显式收紧默认表权限：匿名用户完全不可读写业务表，登录用户通过最小权限 + RPC 操作
REVOKE ALL ON public.profiles FROM PUBLIC, anon;
REVOKE ALL ON public.cats FROM PUBLIC, anon;
REVOKE ALL ON public.cat_members FROM PUBLIC, anon;
REVOKE ALL ON public.cat_invite_codes FROM PUBLIC, anon;
REVOKE ALL ON public.cat_direct_invites FROM PUBLIC, anon;
REVOKE ALL ON public.records FROM PUBLIC, anon;
REVOKE ALL ON public.reminder_rules FROM PUBLIC, anon;

-- authenticated 仅需只读直查权限（写操作统一经原子 RPC 完成，也可被 RLS 兜底）
GRANT SELECT ON public.profiles TO authenticated;
GRANT SELECT ON public.cats TO authenticated;
GRANT SELECT ON public.cat_members TO authenticated;
GRANT SELECT ON public.cat_invite_codes TO authenticated;
GRANT SELECT ON public.cat_direct_invites TO authenticated;
GRANT SELECT ON public.records TO authenticated;
GRANT SELECT ON public.reminder_rules TO authenticated;

-- 开启全表 RLS
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cats ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cat_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cat_invite_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cat_direct_invites ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reminder_rules ENABLE ROW LEVEL SECURITY;

-- profiles：仅允许查看本人、共同管理成员或定向邀请对方的资料（写入统一经 update_my_profile RPC）
DROP POLICY IF EXISTS "profiles_select_visible" ON public.profiles;
CREATE POLICY "profiles_select_visible"
  ON public.profiles
  FOR SELECT
  TO authenticated
  USING ((SELECT private.can_view_profile(id)));

-- cats：仅所属成员可读
DROP POLICY IF EXISTS "cats_select_member" ON public.cats;
CREATE POLICY "cats_select_member"
  ON public.cats
  FOR SELECT
  TO authenticated
  USING ((SELECT private.is_cat_member(id)));

-- cat_members：仅同猫成员可读
DROP POLICY IF EXISTS "cat_members_select_member" ON public.cat_members;
CREATE POLICY "cat_members_select_member"
  ON public.cat_members
  FOR SELECT
  TO authenticated
  USING ((SELECT private.is_cat_member(cat_id)));

-- cat_invite_codes：仅同猫成员可读
DROP POLICY IF EXISTS "cat_invite_codes_select_member" ON public.cat_invite_codes;
CREATE POLICY "cat_invite_codes_select_member"
  ON public.cat_invite_codes
  FOR SELECT
  TO authenticated
  USING ((SELECT private.is_cat_member(cat_id)));

-- cat_direct_invites：同猫成员或被邀请人本人可读
DROP POLICY IF EXISTS "cat_direct_invites_select_member_or_invitee" ON public.cat_direct_invites;
CREATE POLICY "cat_direct_invites_select_member_or_invitee"
  ON public.cat_direct_invites
  FOR SELECT
  TO authenticated
  USING (
    invitee_id = (SELECT auth.uid())
    OR (SELECT private.is_cat_member(cat_id))
  );

-- records：仅同猫成员可读
DROP POLICY IF EXISTS "records_select_member" ON public.records;
CREATE POLICY "records_select_member"
  ON public.records
  FOR SELECT
  TO authenticated
  USING ((SELECT private.is_cat_member(cat_id)));

-- reminder_rules：仅同猫成员可读
DROP POLICY IF EXISTS "reminder_rules_select_member" ON public.reminder_rules;
CREATE POLICY "reminder_rules_select_member"
  ON public.reminder_rules
  FOR SELECT
  TO authenticated
  USING ((SELECT private.is_cat_member(cat_id)));
