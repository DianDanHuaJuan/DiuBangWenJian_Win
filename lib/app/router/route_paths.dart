/// 三导航路由路径常量（doc/04 §7.2，决策 #16）。
class RoutePaths {
  // 三 Tab 分支
  static const overview = '/overview'; // Tab0 初始路由
  static const devices = '/devices'; // Tab1 列表级
  static const devicesSelfFiles =
      '/devices/self/files'; // Tab1 子路由（本机卡；self 为保留字）
  /// 本机文件页并直接进入目录树共享根（设置页打开当前存储位置）。
  static const devicesSelfFilesDirectoryTree =
      '/devices/self/files?dirTree=1';
  static const deviceChat = '/devices/:peerId/chat'; // chat 子页
  static const deviceFiles = '/devices/:peerId/files'; // files 子页
  static const settings = '/settings'; // Tab2

  // 顶层 push 弹出页
  static const transfers = '/transfers';
  static const previewVideo = '/preview/video';
  static const backupPlans = '/backup/plans';
  static const settingsIdentity = '/settings/identity';
  // 参数化路径拼接（页面跳转用）
  static String deviceChatFor(String peerId) => '/devices/$peerId/chat';
  static String deviceFilesFor(String peerId) => '/devices/$peerId/files';
}
