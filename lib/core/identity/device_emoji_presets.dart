import 'dart:math';

/// 本机 / 对端展示用 emoji 预置（设置页与首次安装共用）。
abstract final class DeviceEmojiPresets {
  /// 以小动物为主（无面部表情类）。
  static const list = <String>[
    '🐱', '🐶', '🐭', '🐹', '🐰', '🦊', '🐻', '🐼',
    '🐨', '🐯', '🦁', '🐮', '🐷', '🐸', '🐵', '🦌',
    '🐔', '🐧', '🐦', '🐤', '🐣', '🦆', '🦅', '🦉',
    // 避免 Unicode 13+（🪱🪲🦭 等）在 Win10 Segoe UI Emoji 上显示为叉号/方框。
    '🦇', '🐺', '🐗', '🐴', '🦄', '🐝', '🐛', '🦋',
    '🐌', '🐞', '🐜', '🦗', '🐢', '🐍', '🦎', '🐙',
    '🦑', '🦐', '🦀', '🐡', '🐠', '🐟', '🐬', '🐳',
    '🦈', '🦘', '🦒', '🐘', '🐪', '🐑', '🐐', '🐓',
  ];

  /// 未设置头像时的占位（动物，不用表情脸）。
  static const fallback = '🐱';

  static String random([Random? random]) {
    final r = random ?? Random();
    return list[r.nextInt(list.length)];
  }
}
