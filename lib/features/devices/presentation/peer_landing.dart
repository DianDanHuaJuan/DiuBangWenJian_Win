import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/di/service_locator.dart';
import '../../../app/router/route_paths.dart';
import '../../../app/ui/app_dialog.dart';
import '../../../core/discovery/peer_registry.dart';
import '../../../core/network/peer_api_client.dart';
import '../data/host_endpoints/ping_endpoint.dart';
import 'pages/device_pair_page.dart';

/// 点进已配对设备前的 HTTPS 探活超时。
const enterPeerPingTimeout = Duration(seconds: 3);

bool _openingPeer = false;

/// 已配对设备落地页：NAS 开 → 文件预览；否则气泡聊天。
///
/// 连通性由 [openPairedPeer] 的 ping 负责；此处只做 NAS / 聊天分流。
Future<String> peerLandingPath(String fingerprint) async {
  final online = _onlineOf(fingerprint);
  if (online?.nasService == true) {
    return RoutePaths.deviceFilesFor(fingerprint);
  }

  try {
    final PeerApiResponse? response = await serviceLocator
        .peerApiClient()
        .get(
          fingerprint,
          '/api/v1/info',
          connectTimeout: enterPeerPingTimeout,
          receiveTimeout: enterPeerPingTimeout,
        );
    if (response != null && response.statusCode == 200) {
      final data = response.data;
      if (data != null) {
        final Map<String, dynamic> map = data is Map
            ? Map<String, dynamic>.from(data)
            : jsonDecode(data.toString()) as Map<String, dynamic>;
        final caps = map['caps'];
        if (caps is List && caps.any((c) => c.toString() == 'nas')) {
          serviceLocator.peerRegistry().markNasService(fingerprint, true);
          return RoutePaths.deviceFilesFor(fingerprint);
        }
      }
    }
  } catch (_) {}

  return RoutePaths.deviceChatFor(fingerprint);
}

/// 列表点进：灰灯弹窗拦截；绿灯先 ping。
/// 200 进入落地页；401 提示重新配对；超时/不可达提示不在线。
///
/// [requireOnline] 为 false 时跳过 UDP 灯（刚配对、announce 可能尚未入表）。
Future<void> openPairedPeer(
  BuildContext context,
  String fingerprint, {
  bool requireOnline = true,
}) async {
  if (_openingPeer) return;
  if (requireOnline && _onlineOf(fingerprint) == null) {
    await _showOffline(context);
    return;
  }

  _openingPeer = true;
  var spinnerShown = false;
  var needRepair = false;
  try {
    if (!context.mounted) return;
    spinnerShown = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: Card(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: Color(0xFF3D8A5A)),
                SizedBox(height: 16),
                Text('正在连接…'),
              ],
            ),
          ),
        ),
      ),
    );

    final ping = await _pingReachable(fingerprint);
    if (!context.mounted) return;
    if (ping != _EnterPeerPing.ok) {
      _popSpinner(context, spinnerShown);
      spinnerShown = false;
      if (ping == _EnterPeerPing.unauthorized) {
        needRepair = true;
      } else {
        await _showOffline(context);
      }
    } else {
      final path = await peerLandingPath(fingerprint);
      if (!context.mounted) return;
      _popSpinner(context, spinnerShown);
      spinnerShown = false;
      // 点进该设备即清列表新消息红点（文字/图片统一走 ChatUnreadStore）。
      serviceLocator.chatUnreadStore().clear(fingerprint);
      // 聊天：进设备 Tab 右侧嵌入气泡（与设备页点选一致）；NAS 仍整页文件浏览。
      if (path == RoutePaths.deviceChatFor(fingerprint)) {
        serviceLocator.devicesChatPeerRequest.value = fingerprint;
        context.go(RoutePaths.devices);
      } else {
        context.go(path);
      }
    }
  } finally {
    if (spinnerShown && context.mounted) {
      _popSpinner(context, true);
    }
    _openingPeer = false;
  }
  // 配对成功后会再次 openPairedPeer；须先放开重入锁。
  if (needRepair && context.mounted) {
    await _showNeedRepair(context, fingerprint);
  }
}

enum _EnterPeerPing { ok, unauthorized, unreachable }

Future<_EnterPeerPing> _pingReachable(String fingerprint) async {
  try {
    final response = await serviceLocator.peerApiClient().get(
          fingerprint,
          PingEndpoint.path,
          connectTimeout: enterPeerPingTimeout,
          receiveTimeout: enterPeerPingTimeout,
        );
    if (response == null) return _EnterPeerPing.unreachable;
    if (response.statusCode == 200) return _EnterPeerPing.ok;
    if (response.statusCode == 401) return _EnterPeerPing.unauthorized;
    return _EnterPeerPing.unreachable;
  } catch (_) {
    return _EnterPeerPing.unreachable;
  }
}

Future<void> _showOffline(BuildContext context) {
  if (!context.mounted) return Future.value();
  return AppDialog.alert(
    context,
    title: '设备不在线',
    message: '对端设备当前不在线，无法进入。请确认对方 APP 在前台且已连上同一 Wi‑Fi。',
  );
}

const _repairGreen = Color(0xFF3D8A5A);
const _repairGray = Color(0xFF9E9E9E);

ButtonStyle _repairFilledStyle({
  required Color background,
  required Color foreground,
}) {
  return FilledButton.styleFrom(
    backgroundColor: background,
    foregroundColor: foreground,
    minimumSize: const Size(0, 44),
    padding: const EdgeInsets.symmetric(horizontal: 8),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  );
}

Future<void> _showNeedRepair(BuildContext context, String fingerprint) async {
  if (!context.mounted) return;
  final reconnect = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (dialogContext) => AlertDialog(
      title: const Text('无法连接对方'),
      content: SizedBox(
        width: 280,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('无法连接对方，请重新输入密码接入'),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: _repairFilledStyle(
                      background: _repairGreen,
                      foreground: Colors.white,
                    ),
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    child: const Text('重新连接'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: _repairFilledStyle(
                      background: Colors.white,
                      foreground: _repairGray,
                    ).copyWith(
                      side: const WidgetStatePropertyAll(
                        BorderSide(color: Color(0xFFE0E0E0)),
                      ),
                    ),
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: const Text('取消'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || reconnect != true) return;

  final device = _pairTargetOf(fingerprint);
  if (device == null) return;
  await Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => DevicePairPage(device: device)),
  );
}

OnlinePeer? _pairTargetOf(String fingerprint) {
  final online = _onlineOf(fingerprint);
  if (online != null) return online;
  for (final peer in serviceLocator.pairedPeers.value) {
    if (peer.fingerprint != fingerprint) continue;
    return OnlinePeer(
      fingerprint: peer.fingerprint,
      name: peer.name,
      brand: peer.brand,
      model: peer.model,
      emoji: peer.emoji,
      address: peer.lastSeenAddress ?? '',
      lastSeenMillis: 0,
    );
  }
  return null;
}

void _popSpinner(BuildContext context, bool shown) {
  if (!shown || !context.mounted) return;
  final nav = Navigator.of(context, rootNavigator: true);
  if (nav.canPop()) nav.pop();
}

OnlinePeer? _onlineOf(String fingerprint) {
  for (final o in serviceLocator.peerRegistry().onlinePaired) {
    if (o.fingerprint == fingerprint) return o;
  }
  return null;
}
