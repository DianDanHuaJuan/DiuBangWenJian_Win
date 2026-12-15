import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/di/service_locator.dart';
import '../../../../core/task/transfer_task.dart';

class TransfersState {
  const TransfersState({
    this.loading = true,
    this.active = const [],
    this.queued = const [],
    this.recent = const [],
    this.error,
  });

  final bool loading;

  /// 正在传输（含字节进度）。
  final List<TransferTask> active;

  /// 已入队、尚未开始。
  final List<TransferTask> queued;

  /// 近期历史（不含仍在 live 队列中的）。
  final List<TransferTask> recent;

  final String? error;

  int get liveCount => active.length + queued.length;

  TransfersState copyWith({
    bool? loading,
    List<TransferTask>? active,
    List<TransferTask>? queued,
    List<TransferTask>? recent,
    String? error,
    bool clearError = false,
  }) =>
      TransfersState(
        loading: loading ?? this.loading,
        active: active ?? this.active,
        queued: queued ?? this.queued,
        recent: recent ?? this.recent,
        error: clearError ? null : (error ?? this.error),
      );
}

class TransfersCubit extends Cubit<TransfersState> {
  TransfersCubit() : super(const TransfersState());

  Timer? _poll;
  void Function()? _xferListener;

  Future<void> start() async {
    await refresh();
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(refresh(silent: true));
    });
    final xfer = serviceLocator.nasTransferService();
    _xferListener ??= () => unawaited(refresh(silent: true));
    xfer.addListener(_xferListener!);
  }

  Future<void> refresh({bool silent = false}) async {
    if (!silent) emit(state.copyWith(loading: true, clearError: true));
    try {
      final xfer = serviceLocator.nasTransferService();
      final live = await xfer.snapshotLiveTasks();
      final liveIds = {for (final t in live) t.id};

      final active = <TransferTask>[];
      final queued = <TransferTask>[];
      for (final t in live) {
        if (t.state == TransferTaskState.transferring) {
          active.add(t);
        } else {
          queued.add(t);
        }
      }

      final store = await serviceLocator.transferTaskStore();
      final allRecent = await store.listRecent(limit: 20);
      final recent = [
        for (final t in allRecent)
          if (!liveIds.contains(t.id)) t,
      ].take(20).toList();

      emit(
        state.copyWith(
          loading: false,
          active: active,
          queued: queued,
          recent: recent,
          clearError: true,
        ),
      );
    } catch (e) {
      emit(state.copyWith(loading: false, error: '$e'));
    }
  }

  Future<void> cancelTask(String id) async {
    await serviceLocator.nasTransferService().cancel(id);
    await refresh(silent: true);
  }

  Future<void> clearDone() async {
    final store = await serviceLocator.transferTaskStore();
    for (final t in state.recent) {
      if (t.state == TransferTaskState.done ||
          t.state == TransferTaskState.cancelled ||
          t.state == TransferTaskState.expired ||
          t.state == TransferTaskState.failed) {
        await store.delete(t.id);
      }
    }
    await refresh();
  }

  @override
  Future<void> close() {
    _poll?.cancel();
    final listener = _xferListener;
    if (listener != null) {
      serviceLocator.nasTransferService().removeListener(listener);
    }
    return super.close();
  }
}
