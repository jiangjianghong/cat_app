# Cat App · Supabase 后端维护与迁移指南

本目录统一维护 `cat_app` 账号、共同管理、实时云同步所需的全部数据库表结构、索引、RPC 函数、RLS 安全策略、Realtime 广播触发器与 Edge Function，确保后续可随时迁移到新的 Supabase 项目或自建 Postgres 实例。

---

## 目录结构

```text
supabase/
├── README.md                                        # 本说明文档
├── config.toml                                      # Supabase 项目配置参考
├── migrations/
│   ├── 20261207000001_tables_and_indexes.sql        # 扩展、private schema、7 张业务表与索引
│   ├── 20261207000002_functions_and_triggers.sql    # 注册触发器与全部原子 RPC 函数
│   └── 20261207000003_rls_and_realtime.sql          # 最小权限、全表 RLS 与 Realtime 私有广播
├── sql/                                             # 按职责拆分的模块化参考脚本（与 migrations 一致）
│   ├── 01_extensions_and_types.sql                  # pgcrypto、private schema、全局 sync_seq
│   ├── 02_tables.sql                                # 7 张核心业务表
│   ├── 03_indexes.sql                               # 唯一约束、外键索引、RLS 与增量拉取索引
│   ├── 04_functions_and_triggers.sql                # 注册触发器与全部原子 RPC 函数
│   ├── 05_rls_policies.sql                          # 最小权限授权与全表 RLS 策略
│   └── 06_realtime_broadcast.sql                    # 私有 Realtime Broadcast 触发器与频道鉴权
└── functions/
    └── login-with-identifier/                       # 支持「用户名或邮箱 + 密码」登录（零邮箱泄露）
        ├── deno.json
        └── index.ts
```

---

## 核心设计原则（针对免费版额度优化）

1. **零 Storage 占用**：猫咪头像、记录照片完全保存在各自本机（`PhotoStore`），云端表不包含任何照片路径字段；账号头像采用内置预设 `avatar_key`（纯短字符串）。
2. **布局不共享**：首页磁贴布局表 `tiles` 仅存本地 Drift；新设备或新成员首次拉取到云端猫咪时自动在本地铺设默认 4 块磁贴。
3. **单次打包增量拉取**：同步周期调用一次 `public.pull_sync_bundle(p_cat_cursors)` 即可按每只猫独立游标（含 10 秒并发重叠安全窗口）拉回所有增量数据、成员快照与待处理邀请计数。
4. **私有 Broadcast 实时推送**：数据表变更通过触发器调用 `realtime.send(...)` 发送约 100 字节的轻量同步信号到私有频道 `cat:<cat_id>` / `user:<user_id>`，客户端仅在前台建立连接、切后台自动断开，大幅节省 200 并发连接与 200 万条月消息额度。

---

## 角色与权限矩阵（方案 A）

| 操作 | 创建者 (`owner`) | 共同管理员 (`admin`) |
|---|---|---|
| 查看/编辑猫咪资料 | ✅ | ✅ |
| 增删改 16 类记录（含录入人追踪） | ✅ | ✅ |
| 修改周期提醒规则 | ✅ | ✅ |
| 生成邀请码 / 按账号发起定向邀请 | ✅ | ✅ |
| 撤销自己发出的邀请码 / 定向邀请 | ✅ | ✅ |
| 撤销其他成员发出的邀请 | ✅ | ❌ |
| 移除其他共同管理员 | ✅ | ❌ |
| 转让创建者身份给已有管理员 | ✅ | ❌ |
| 彻底删除小猫（级联同步至全体成员） | ✅ | ❌ |
| 退出共同管理（仅移除本人本地数据） | 需先转让或删除 | ✅ |

---

## Dashboard 必查配置（邮箱验证码找回密码）

1. **关闭注册邮件强制验证**（如当前无自定义 SMTP）：
   - Dashboard → **Authentication → Providers → Email** → 关闭 **Confirm email**。
2. **开启 6 位邮箱验证码重置密码模板**：
   - Dashboard → **Authentication → Email Templates → Reset Password**，在模板正文中加入 `{{ .Token }}`，例如：
     ```html
     <h2>重置猫咪档案密码</h2>
     <p>您的 6 位重置验证码为：</p>
     <h1 style="letter-spacing: 6px;">{{ .Token }}</h1>
     <p>请在应用内输入该验证码完成密码重置。如非本人操作，请忽略此邮件。</p>
     ```
3. **生产环境配置自定义 SMTP（重要）**：
   - Supabase 免费版内置发信服务**仅允许发送给组织成员邮箱**，且全项目每小时限额 2 封。
   - 如需让所有普通用户都能收到找回密码验证码，请在 **Project Settings → Authentication → SMTP Settings** 配置免费的自定义 SMTP（例如 Resend 免费 3000 封/月，或 QQ/163 邮箱 SMTP 授权码）。

---

## 迁移到新 Supabase 项目步骤

### 方式 A：使用 Supabase CLI（推荐）

```powershell
# 1. 在 cat_app 目录登录并关联新项目
supabase login
supabase link --project-ref <NEW_PROJECT_REF>

# 2. 推送全部数据库迁移
supabase db push

# 3. 部署用户名/邮箱统一登录 Edge Function（注意 --no-verify-jwt）
supabase functions deploy login-with-identifier --no-verify-jwt
```

### 方式 B：手工在 SQL Editor 执行

1. 打开新项目的 **SQL Editor**；
2. 依次执行 `supabase/sql/01_extensions_and_types.sql` 到 `06_realtime_broadcast.sql`（或按序执行 `supabase/migrations/` 下 3 个迁移文件）；
3. 部署 `supabase/functions/login-with-identifier`（关闭 JWT 校验，函数内部自行完成密码鉴权）；
4. 在客户端构建参数或 `lib/data/cloud/supabase_config.dart` 中更新新项目的 `SUPABASE_URL` 与 `SUPABASE_PUBLISHABLE_KEY`：
   ```powershell
   flutter run --dart-define=SUPABASE_URL=https://<NEW_REF>.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_...
   ```

> **注意**：客户端仅使用 Publishable Key（可公开），绝不可将 `service_role` / Secret Key 写入前端代码。
