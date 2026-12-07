import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "@supabase/supabase-js";

const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json; charset=utf-8",
    },
  });
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse(
      { error: "METHOD_NOT_ALLOWED", message: "仅支持 POST 请求" },
      405,
    );
  }

  try {
    const payload = await req.json().catch(() => null);
    const identifier =
      typeof payload?.identifier === "string" ? payload.identifier.trim() : "";
    const password =
      typeof payload?.password === "string" ? payload.password : "";

    if (!identifier || !password || identifier.length > 256 || password.length > 256) {
      return jsonResponse(
        { error: "INVALID_INPUT", message: "请输入账号和密码" },
        400,
      );
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");

    if (!supabaseUrl || !serviceRoleKey || !anonKey) {
      return jsonResponse(
        { error: "SERVER_MISCONFIGURED", message: "服务端配置异常" },
        500,
      );
    }

    let email: string | null = null;
    if (identifier.includes("@")) {
      email = identifier.toLowerCase();
    } else if (/^[A-Za-z0-9_]{3,24}$/.test(identifier)) {
      const adminClient = createClient(supabaseUrl, serviceRoleKey, {
        auth: { persistSession: false, autoRefreshToken: false },
      });

      const { data: profile, error: profileError } = await adminClient
        .from("profiles")
        .select("id")
        .eq("username_lower", identifier.toLowerCase())
        .maybeSingle();

      if (!profileError && profile?.id) {
        const { data: userData, error: userError } =
          await adminClient.auth.admin.getUserById(profile.id);
        if (!userError && userData?.user?.email) {
          email = userData.user.email.toLowerCase();
        }
      }
    }

    // 无论用户名不存在还是密码错误，均返回统一错误，避免枚举账号或泄露邮箱
    if (!email) {
      return jsonResponse(
        { error: "INVALID_CREDENTIALS", message: "账号或密码错误" },
        401,
      );
    }

    const tokenRes = await fetch(
      `${supabaseUrl}/auth/v1/token?grant_type=password`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          apikey: anonKey,
        },
        body: JSON.stringify({ email, password }),
      },
    );

    const tokenBody = await tokenRes.json().catch(() => null);
    if (!tokenRes.ok || !tokenBody?.refresh_token || !tokenBody?.access_token) {
      const errorCode =
        typeof tokenBody?.error_code === "string" ? tokenBody.error_code : "";
      if (errorCode === "email_not_confirmed") {
        return jsonResponse(
          { error: "EMAIL_NOT_CONFIRMED", message: "邮箱尚未验证，请先查收验证邮件" },
          401,
        );
      }
      return jsonResponse(
        { error: "INVALID_CREDENTIALS", message: "账号或密码错误" },
        401,
      );
    }

    return jsonResponse({
      access_token: tokenBody.access_token,
      refresh_token: tokenBody.refresh_token,
      expires_in: tokenBody.expires_in,
      token_type: tokenBody.token_type,
      user: tokenBody.user,
    });
  } catch (_) {
    return jsonResponse(
      { error: "INTERNAL_ERROR", message: "登录服务暂时不可用，请稍后重试" },
      500,
    );
  }
});
