-- ============================================================================
-- 01_extensions_and_types.sql
-- 基础扩展、私有 Schema 与全局同步序列
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

-- 私有 schema：仅存放内部 SECURITY DEFINER 辅助函数与触发器，不通过 Data API 暴露
CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC;
REVOKE ALL ON SCHEMA private FROM anon;
REVOKE ALL ON SCHEMA private FROM authenticated;

-- 全局单调递增同步序号（供增量同步与变更排序使用）
CREATE SEQUENCE IF NOT EXISTS public.sync_seq_global AS BIGINT START WITH 1;
