import 'package:flutter/material.dart';

/// 账号内置预设头像（云端仅存短字符串 key，零 Storage 占用）。
@immutable
class AccountAvatarPreset {
  const AccountAvatarPreset({
    required this.key,
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
  });

  final String key;
  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;
}

const List<AccountAvatarPreset> accountAvatarPresets = <AccountAvatarPreset>[
  AccountAvatarPreset(
    key: 'cream_paw',
    label: '奶橘爪',
    icon: Icons.pets_rounded,
    background: Color(0xFFF6DFCA),
    foreground: Color(0xFFA66032),
  ),
  AccountAvatarPreset(
    key: 'ginger_cat',
    label: '橘猫',
    icon: Icons.cruelty_free_rounded,
    background: Color(0xFFFCE2C4),
    foreground: Color(0xFFB56625),
  ),
  AccountAvatarPreset(
    key: 'matcha_paw',
    label: '豆绿爪',
    icon: Icons.pets_rounded,
    background: Color(0xFFDCEAD7),
    foreground: Color(0xFF4F7A48),
  ),
  AccountAvatarPreset(
    key: 'mist_blue',
    label: '雾蓝猫',
    icon: Icons.mood_rounded,
    background: Color(0xFFD4E5EA),
    foreground: Color(0xFF3F6A78),
  ),
  AccountAvatarPreset(
    key: 'lotus_pink',
    label: '藕粉爪',
    icon: Icons.favorite_rounded,
    background: Color(0xFFF3DCDC),
    foreground: Color(0xFFA05B5B),
  ),
  AccountAvatarPreset(
    key: 'oat_milk',
    label: '燕麦卷',
    icon: Icons.bakery_dining_rounded,
    background: Color(0xFFECE2D0),
    foreground: Color(0xFF7D6646),
  ),
  AccountAvatarPreset(
    key: 'lavender_star',
    label: '薰衣草',
    icon: Icons.auto_awesome_rounded,
    background: Color(0xFFE5DFEE),
    foreground: Color(0xFF6B5B8A),
  ),
  AccountAvatarPreset(
    key: 'sunny_fish',
    label: '小鱼干',
    icon: Icons.set_meal_rounded,
    background: Color(0xFFFBE9C7),
    foreground: Color(0xFF9F6B1D),
  ),
  AccountAvatarPreset(
    key: 'mint_leaf',
    label: '猫薄荷',
    icon: Icons.eco_rounded,
    background: Color(0xFFD6ECE3),
    foreground: Color(0xFF3A7B64),
  ),
  AccountAvatarPreset(
    key: 'berry_heart',
    label: '莓果心',
    icon: Icons.volunteer_activism_rounded,
    background: Color(0xFFF5D8E3),
    foreground: Color(0xFF9C476B),
  ),
  AccountAvatarPreset(
    key: 'coffee_bean',
    label: '拿铁棕',
    icon: Icons.coffee_rounded,
    background: Color(0xFFE7DACF),
    foreground: Color(0xFF6E4E37),
  ),
  AccountAvatarPreset(
    key: 'night_moon',
    label: '晚安月',
    icon: Icons.nightlight_round,
    background: Color(0xFFDCDFF0),
    foreground: Color(0xFF4D5687),
  ),
];

AccountAvatarPreset resolveAccountAvatarPreset(String? key) {
  if (key != null) {
    for (final AccountAvatarPreset preset in accountAvatarPresets) {
      if (preset.key == key) return preset;
    }
  }
  return accountAvatarPresets.first;
}

class AccountAvatarBadge extends StatelessWidget {
  const AccountAvatarBadge({
    required this.avatarKey,
    this.size = 40,
    super.key,
  });

  final String? avatarKey;
  final double size;

  @override
  Widget build(BuildContext context) {
    final AccountAvatarPreset preset = resolveAccountAvatarPreset(avatarKey);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color bg = isDark
        ? Color.lerp(preset.background, const Color(0xFF26211C), 0.32)!
        : preset.background;
    final Color fg = isDark
        ? Color.lerp(preset.foreground, Colors.white, 0.35)!
        : preset.foreground;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: Border.all(
          color: fg.withValues(alpha: 0.22),
          width: 1.2,
        ),
      ),
      child: Center(
        child: Icon(
          preset.icon,
          size: size * 0.54,
          color: fg,
        ),
      ),
    );
  }
}
