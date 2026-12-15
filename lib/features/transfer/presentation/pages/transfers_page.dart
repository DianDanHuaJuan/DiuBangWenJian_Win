import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/task/transfer_task.dart';
import '../cubits/transfers_cubit.dart';

/// 传输任务列表：进行中 / 排队中 / 最近记录。
class TransfersPage extends StatelessWidget {
  const TransfersPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => TransfersCubit()..start(),
      child: const _TransfersView(),
    );
  }
}

class _TransfersView extends StatelessWidget {
  const _TransfersView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('传输列表'),
        actions: [
          IconButton(
            tooltip: '清理已完成',
            onPressed: () => context.read<TransfersCubit>().clearDone(),
            icon: const Icon(Icons.cleaning_services_outlined),
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: () => context.read<TransfersCubit>().refresh(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: BlocBuilder<TransfersCubit, TransfersState>(
        builder: (context, state) {
          if (state.loading &&
              state.active.isEmpty &&
              state.queued.isEmpty &&
              state.recent.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state.error != null &&
              state.active.isEmpty &&
              state.queued.isEmpty &&
              state.recent.isEmpty) {
            return Center(child: Text(state.error!));
          }
          if (state.active.isEmpty &&
              state.queued.isEmpty &&
              state.recent.isEmpty) {
            return const Center(child: Text('暂无传输任务'));
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            children: [
              if (state.liveCount > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
                  child: Text(
                    '进行中 ${state.active.length} · 排队 ${state.queued.length}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              if (state.active.isNotEmpty) ...[
                const _SectionHeader(title: '正在处理'),
                for (final task in state.active)
                  _TaskTile(
                    task: task,
                    onCancel: () => context.read<TransfersCubit>().cancelTask(
                          task.id,
                        ),
                  ),
              ],
              if (state.queued.isNotEmpty) ...[
                const _SectionHeader(title: '等待处理'),
                for (final task in state.queued)
                  _TaskTile(
                    task: task,
                    onCancel: () => context.read<TransfersCubit>().cancelTask(
                          task.id,
                        ),
                  ),
              ],
              if (state.recent.isNotEmpty) ...[
                const _SectionHeader(title: '最近记录'),
                for (final task in state.recent)
                  _TaskTile(task: task, showHistoryMeta: true),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({
    required this.task,
    this.showHistoryMeta = false,
    this.onCancel,
  });

  final TransferTask task;
  final bool showHistoryMeta;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final progress = task.sizeBytes > 0
        ? (task.bytesTransferred / task.sizeBytes).clamp(0.0, 1.0)
        : null;
    final showProgress = task.state == TransferTaskState.transferring ||
        (task.state == TransferTaskState.accepted && task.bytesTransferred > 0);
    final whenMs = task.updatedAtMs ?? task.createdAtMs;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: const Color(0xFFFCFBF9),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE7E3DA)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 8, top: 2),
              child: Icon(_iconFor(task.type), color: scheme.primary, size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    showHistoryMeta
                        ? '${_typeLabel(task.type)} · ${_stateLabel(task.state)} · ${_sizeLabel(task.sizeBytes)} · ${_timeLabel(whenMs)}'
                        : '${_typeLabel(task.type)} · ${_stateLabel(task.state)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (showProgress) ...[
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: progress,
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(2),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      progress == null
                          ? _sizeLabel(task.bytesTransferred)
                          : '${_sizeLabel(task.bytesTransferred)} / ${_sizeLabel(task.sizeBytes)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (task.state == TransferTaskState.failed &&
                      (task.errorMessage?.isNotEmpty ?? false)) ...[
                    const SizedBox(height: 4),
                    Text(
                      task.errorMessage!,
                      maxLines: 2,
                      style: TextStyle(fontSize: 12, color: scheme.error),
                    ),
                  ],
                ],
              ),
            ),
            if (onCancel != null)
              IconButton(
                tooltip: '取消',
                onPressed: onCancel,
                icon: Icon(Icons.close, color: scheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }

  IconData _iconFor(TransferTaskType t) => switch (t) {
        TransferTaskType.nasDownload => Icons.download_outlined,
        TransferTaskType.nasUpload => Icons.upload_outlined,
        TransferTaskType.p2pOffer => Icons.send_outlined,
        TransferTaskType.p2pDownload => Icons.call_received_outlined,
      };

  String _typeLabel(TransferTaskType t) => switch (t) {
        TransferTaskType.nasDownload => '下载',
        TransferTaskType.nasUpload => '上传',
        TransferTaskType.p2pOffer => '互传发送',
        TransferTaskType.p2pDownload => '互传接收',
      };

  String _stateLabel(TransferTaskState s) => switch (s) {
        TransferTaskState.offered => '待确认',
        TransferTaskState.accepted => '排队中',
        TransferTaskState.transferring => '传输中',
        TransferTaskState.done => '完成',
        TransferTaskState.failed => '失败',
        TransferTaskState.cancelled => '已取消',
        TransferTaskState.expired => '已过期',
      };

  String _sizeLabel(int n) {
    if (n <= 0) return '—';
    if (n < 1024) return '$n B';
    if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
    if (n < 1024 * 1024 * 1024) {
      return '${(n / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(n / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _timeLabel(int ms) {
    if (ms <= 0) return '—';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final y = dt.year.toString().padLeft(4, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$y-$mo-$dd $hh:$mm:$ss';
  }
}
