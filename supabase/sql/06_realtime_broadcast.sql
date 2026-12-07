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
