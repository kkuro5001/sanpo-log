/// 振り返り画面。歩いた軌跡を見返すための画面。
///
/// 端末内 DB に保存した散歩の記録(features.md 2-1)を、新しい順に一覧で出す(features.md 2-8)。
/// 1 件ごとに、日付・開始〜終了の時刻・歩いた時間・距離・点の数を出す。記録中のものは「記録中」と出す。
/// 一覧から選んで軌跡を地図に描く処理(2-4)はまだない。
///
/// 画面下のタブ(AppShell)から開く。データは history_providers.dart の trackSummariesProvider。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../tracks/track.dart';
import 'history_providers.dart';

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summaries = ref.watch(trackSummariesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('振り返り')),
      body: switch (summaries) {
        AsyncValue(:final value?) when value.isEmpty => const _Empty(),
        AsyncValue(:final value?) => RefreshIndicator(
          onRefresh: () => ref.refresh(trackSummariesProvider.future),
          child: ListView.separated(
            itemCount: value.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) => _TrackTile(summary: value[i]),
          ),
        ),
        AsyncError(:final error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text('記録を読み込めませんでした: $error'),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

/// 散歩 1 回分の行。
class _TrackTile extends StatelessWidget {
  const _TrackTile({required this.summary});

  final TrackSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final track = summary.track;
    final duration = summary.duration;
    final recording = duration == null;

    final time = recording
        ? '${formatTime(track.startedAt)}〜'
        : '${formatTime(track.startedAt)}〜${formatTime(track.endedAt!)}';

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: recording
            ? theme.colorScheme.errorContainer
            : theme.colorScheme.primaryContainer,
        child: Icon(
          recording ? Icons.fiber_manual_record : Icons.directions_walk,
          color: recording
              ? theme.colorScheme.onErrorContainer
              : theme.colorScheme.onPrimaryContainer,
        ),
      ),
      title: Text('${formatDate(track.startedAt)} $time'),
      subtitle: Text(
        [
          if (recording) '記録中' else formatDuration(duration),
          formatDistance(summary.distanceMeters),
          '${summary.pointCount} 点',
        ].join(' ・ '),
      ),
    );
  }
}

/// 記録がまだないときの表示。
class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.route_outlined,
              size: 64,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 16),
            Text('まだ記録がありません', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              '地図の画面の「記録を始める」で散歩を記録すると、\nここに一覧で出ます。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const _weekdays = ['月', '火', '水', '木', '金', '土', '日'];

/// 「11月9日(月)」の形。端末の現地時刻で出す。
String formatDate(DateTime t) {
  final l = t.toLocal();
  return '${l.month}月${l.day}日(${_weekdays[l.weekday - 1]})';
}

/// 「9:05」の形。
String formatTime(DateTime t) {
  final l = t.toLocal();
  return '${l.hour}:${l.minute.toString().padLeft(2, '0')}';
}

/// 「42分」「1時間5分」の形。1 分未満は「1分未満」。
String formatDuration(Duration d) {
  if (d.inMinutes < 1) return '1分未満';
  final h = d.inHours;
  final m = d.inMinutes % 60;
  return h > 0 ? '$h時間$m分' : '$m分';
}

/// 「850m」「1.2km」の形。
String formatDistance(double meters) => meters < 1000
    ? '${meters.round()}m'
    : '${(meters / 1000).toStringAsFixed(1)}km';
