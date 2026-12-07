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


-- ============================================================================
-- 06_realtime_broadcast.sql
-- 免费版最优实时同步：数据库触发器 + 私有 Realtime Broadcast（非 Postgres Changes）
-- 若迁移至无 Supabase Realtime 的裸 Postgres 环境，异常处理会自动忽略广播不报错。
-- ============================================================================

-- 通用发送封装（吞掉非 Supabase 环境缺少 realtime.send 的异常，保证可迁移性）
CREATE OR REPLACE FUNCTION private.safe_realtime_broadcast(
  p_topic TEXT,
  p_event TEXT,
  p_payload JSONB
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM realtime.send(p_payload, p_event, p_topic, true);
EXCEPTION WHEN OTHERS THEN
  -- 广播失败绝不回滚主业务事务（客户端重连/回前台的增量拉取会兜底补齐）
  NULL;
END;
$$;

REVOKE ALL ON FUNCTION private.safe_realtime_broadcast(TEXT, TEXT, JSONB)
  FROM PUBLIC, anon, authenticated;

-- 猫咪、记录、提醒规则变更 → 向私有频道 cat:<cat_id> 发送极简同步通知（~100 字节）
CREATE OR REPLACE FUNCTION private.broadcast_cat_entity_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cat_id UUID;
  v_seq BIGINT;
BEGIN
  IF TG_TABLE_NAME = 'cats' THEN
    v_cat_id := NEW.id;
    v_seq := NEW.sync_seq;
  ELSE
    v_cat_id := NEW.cat_id;
    v_seq := NEW.sync_seq;
  END IF;

  PERFORM private.safe_realtime_broadcast(
    'cat:' || v_cat_id::TEXT,
    'cat_sync',
    jsonb_build_object(
      'table', TG_TABLE_NAME,
      'cat_id', v_cat_id,
      'op', TG_OP,
      'actor', auth.uid(),
      'sync_seq', v_seq
    )
  );
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.broadcast_cat_entity_change()
  FROM PUBLIC, anon, authenticated;

-- 成员关系变更 → 同时通知 cat:<cat_id> 与当事人 user:<user_id>
CREATE OR REPLACE FUNCTION private.broadcast_cat_member_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cat_id UUID := coalesce(NEW.cat_id, OLD.cat_id);
  v_user_id UUID := coalesce(NEW.user_id, OLD.user_id);
  v_payload JSONB := jsonb_build_object(
    'table', 'cat_members',
    'cat_id', v_cat_id,
    'user_id', v_user_id,
    'op', TG_OP,
    'actor', auth.uid()
  );
BEGIN
  PERFORM private.safe_realtime_broadcast('cat:' || v_cat_id::TEXT, 'member_sync', v_payload);
  PERFORM private.safe_realtime_broadcast('user:' || v_user_id::TEXT, 'membership_sync', v_payload);
  RETURN coalesce(NEW, OLD);
END;
$$;

REVOKE ALL ON FUNCTION private.broadcast_cat_member_change()
  FROM PUBLIC, anon, authenticated;

-- 定向邀请变更 → 通知被邀请人 user:<invitee_id> 与同猫成员 cat:<cat_id>
CREATE OR REPLACE FUNCTION private.broadcast_direct_invite_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_payload JSONB := jsonb_build_object(
    'table', 'cat_direct_invites',
    'invite_id', NEW.id,
    'cat_id', NEW.cat_id,
    'status', NEW.status,
    'op', TG_OP,
    'actor', auth.uid()
  );
BEGIN
  PERFORM private.safe_realtime_broadcast('user:' || NEW.invitee_id::TEXT, 'invite_sync', v_payload);
  PERFORM private.safe_realtime_broadcast('cat:' || NEW.cat_id::TEXT, 'invite_sync', v_payload);
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.broadcast_direct_invite_change()
  FROM PUBLIC, anon, authenticated;

-- 挂载触发器
DROP TRIGGER IF EXISTS trg_cats_broadcast ON public.cats;
CREATE TRIGGER trg_cats_broadcast
  AFTER INSERT OR UPDATE ON public.cats
  FOR EACH ROW
  EXECUTE FUNCTION private.broadcast_cat_entity_change();

DROP TRIGGER IF EXISTS trg_records_broadcast ON public.records;
CREATE TRIGGER trg_records_broadcast
  AFTER INSERT OR UPDATE ON public.records
  FOR EACH ROW
  EXECUTE FUNCTION private.broadcast_cat_entity_change();

DROP TRIGGER IF EXISTS trg_reminder_rules_broadcast ON public.reminder_rules;
CREATE TRIGGER trg_reminder_rules_broadcast
  AFTER INSERT OR UPDATE ON public.reminder_rules
  FOR EACH ROW
  EXECUTE FUNCTION private.broadcast_cat_entity_change();

DROP TRIGGER IF EXISTS trg_cat_members_broadcast ON public.cat_members;
CREATE TRIGGER trg_cat_members_broadcast
  AFTER INSERT OR UPDATE OR DELETE ON public.cat_members
  FOR EACH ROW
  EXECUTE FUNCTION private.broadcast_cat_member_change();

DROP TRIGGER IF EXISTS trg_cat_direct_invites_broadcast ON public.cat_direct_invites;
CREATE TRIGGER trg_cat_direct_invites_broadcast
  AFTER INSERT OR UPDATE ON public.cat_direct_invites
  FOR EACH ROW
  EXECUTE FUNCTION private.broadcast_direct_invite_change();

-- Realtime 私有频道授权策略（仅允许客户端订阅自己的 user:<uid> 与所属猫 cat:<cat_id>，不允许客户端伪造发送）
DROP POLICY IF EXISTS "cat_app_realtime_receive" ON realtime.messages;
CREATE POLICY "cat_app_realtime_receive"
  ON realtime.messages
  FOR SELECT
  TO authenticated
  USING (
    realtime.messages.extension = 'broadcast'
    AND (
      (SELECT realtime.topic()) = 'user:' || (SELECT auth.uid())::TEXT
      OR (
        (SELECT realtime.topic()) LIKE 'cat:%'
        AND (SELECT private.is_cat_member_topic((SELECT realtime.topic())))
      )
    )
  );
