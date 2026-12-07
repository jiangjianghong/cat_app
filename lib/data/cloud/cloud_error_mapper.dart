import 'package:supabase_flutter/supabase_flutter.dart';

class CloudActionException implements Exception {
  const CloudActionException(this.message, {this.code, this.permanent = false});

  final String message;
  final String? code;

  /// 为 true 表示属于业务/权限永久拒绝，不应在离线队列中无限重试。
  final bool permanent;

  @override
  String toString() => message;
}

String mapCloudErrorMessage(Object error) {
  if (error is CloudActionException) return error.message;

  final String raw = switch (error) {
    final AuthException e => '${e.code ?? ''} ${e.message}',
    final PostgrestException e =>
      '${e.code ?? ''} ${e.message} ${e.details ?? ''}',
    final FunctionException e =>
      '${e.status} ${e.details ?? ''} ${e.reasonPhrase ?? ''}',
    _ => error.toString(),
  };

  if (raw.contains('USERNAME_ALREADY_TAKEN')) return '该用户名已被占用，请换一个';
  if (raw.contains('INVALID_USERNAME_FORMAT')) {
    return '用户名需为 3–24 位字母、数字或下划线';
  }
  if (raw.contains('User already registered') ||
      raw.contains('user_already_exists')) {
    return '该邮箱已注册，请直接登录或找回密码';
  }
  if (raw.contains('Invalid login credentials') ||
      raw.contains('INVALID_CREDENTIALS')) {
    return '账号或密码错误';
  }
  if (raw.contains('email_not_confirmed') ||
      raw.contains('EMAIL_NOT_CONFIRMED')) {
    return '邮箱尚未验证，请先查收验证邮件';
  }
  if (raw.contains('email_address_not_authorized')) {
    return '当前免费版内置邮件仅支持项目成员邮箱，请在 Supabase 后台配置自定义 SMTP 后使用';
  }
  if (raw.contains('over_email_send_rate_limit') ||
      raw.contains('email rate limit exceeded')) {
    return '发送邮件过于频繁，请稍后再试';
  }
  if (raw.contains('Token has expired') || raw.contains('otp_expired')) {
    return '验证码无效或已过期，请重新获取';
  }
  if (raw.contains('Password should be at least')) {
    return '密码长度至少需要 6 位';
  }
  if (raw.contains('same_password') ||
      raw.contains('New password should be different')) {
    return '新密码不能与旧密码相同';
  }
  if (raw.contains('FORBIDDEN_ONLY_OWNER_CAN_DELETE_CAT')) {
    return '仅猫咪创建者可彻底删除小猫，共同管理员可选择退出管理';
  }
  if (raw.contains('FORBIDDEN_ONLY_OWNER')) {
    return '仅猫咪创建者可执行此操作';
  }
  if (raw.contains('FORBIDDEN_NOT_MEMBER')) {
    return '你已不在该猫咪的共同管理名单中';
  }
  if (raw.contains('FORBIDDEN_CANNOT_REVOKE')) {
    return '仅创建者或邀请发起人可撤销该邀请';
  }
  if (raw.contains('OWNER_MUST_TRANSFER_OR_DELETE')) {
    return '创建者需先将身份转让给其他管理员，或彻底删除小猫';
  }
  if (raw.contains('INVITE_CODE_NOT_FOUND') ||
      raw.contains('INVALID_INVITE_CODE')) {
    return '邀请码无效，请核对后重试';
  }
  if (raw.contains('INVITE_CODE_REVOKED')) return '该邀请码已被撤销';
  if (raw.contains('INVITE_CODE_EXPIRED')) return '该邀请码已过期';
  if (raw.contains('INVITE_CODE_EXHAUSTED')) return '该邀请码已达到使用次数上限';
  if (raw.contains('TARGET_USER_NOT_FOUND')) {
    return '未找到该邮箱或用户名对应的已注册账号';
  }
  if (raw.contains('CANNOT_INVITE_SELF')) return '不能邀请自己';
  if (raw.contains('USER_ALREADY_MEMBER')) return '对方已经是这只猫咪的共同管理员了';
  if (raw.contains('INVITE_ALREADY_PENDING')) return '已向对方发送过待处理的邀请';
  if (raw.contains('INVITE_NOT_FOUND') || raw.contains('INVITE_NOT_PENDING')) {
    return '该邀请已失效或已处理';
  }
  if (raw.contains('CAT_NOT_FOUND') || raw.contains('CAT_DELETED')) {
    return '这只猫咪已不存在或已被创建者删除';
  }
  if (raw.contains('SocketException') ||
      raw.contains('ClientException') ||
      raw.contains('Failed host lookup') ||
      raw.contains('Connection refused') ||
      raw.contains('XMLHttpRequest')) {
    return '网络连接失败，请检查网络后重试';
  }
  return '操作失败，请稍后重试';
}

bool isPermanentSyncError(Object error) {
  final String raw = switch (error) {
    final PostgrestException e => '${e.code ?? ''} ${e.message}',
    final CloudActionException e => e.permanent ? 'PERMANENT' : (e.code ?? ''),
    _ => error.toString(),
  };
  return raw.contains('PERMANENT') ||
      raw.contains('CAT_DELETED') ||
      raw.contains('CAT_NOT_FOUND') ||
      raw.contains('CAT_ALREADY_DELETED') ||
      raw.contains('FORBIDDEN_NOT_MEMBER') ||
      raw.contains('FORBIDDEN_ONLY_OWNER_CAN_DELETE_CAT') ||
      raw.contains('RECORD_CAT_MISMATCH') ||
      raw.contains('REMINDER_CAT_MISMATCH');
}
