import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../app/di/service_locator.dart';
import '../../../../core/transfer/nas_transfer_service.dart';

/// 有 live 上下传时显示的主题绿底白箭头提示；完成后消失。
class TransferLiveHint extends StatefulWidget {
  const TransferLiveHint({
    super.key,
    this.size = 22,
    this.iconSize = 14,
  });

  final double size;
  final double iconSize;

  @override
  State<TransferLiveHint> createState() => _TransferLiveHintState();
}

class _TransferLiveHintState extends State<TransferLiveHint> {
  NasTransferService? _xfer;
  var _live = false;

  @override
  void initState() {
    super.initState();
    _xfer = serviceLocator.nasTransferService()..addListener(_onChanged);
    unawaited(_refresh());
  }

  void _onChanged() => unawaited(_refresh());

  Future<void> _refresh() async {
    final xfer = _xfer;
    if (xfer == null) return;
    await xfer.ensureColdStartCleanup();
    final live = xfer.liveTaskIds.isNotEmpty;
    if (!mounted || live == _live) return;
    setState(() => _live = live);
  }

  @override
  void dispose() {
    _xfer?.removeListener(_onChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_live) return const SizedBox.shrink();
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: primary,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.swap_vert,
        color: Colors.white,
        size: widget.iconSize,
      ),
    );
  }
}
