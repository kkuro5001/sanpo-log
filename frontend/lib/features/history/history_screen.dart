/// 振り返り画面。歩いた軌跡を、日付と時間の範囲を選んで地図で見返す(features.md 2-4・2-8)。
///
/// 上から、日付の切り替え(前の日・次の日・カレンダー)、時間の範囲のスライダー、軌跡の地図、
/// 範囲内のまとめ(距離・時間・点の数)、その日の散歩の一覧を並べる。一覧の散歩をタップすると、
/// 時間の範囲がその散歩の開始〜終了に合わせて切り替わる。
///
/// 軌跡は散歩 1 回(軌跡の ID)ではなく時刻の範囲で引く(ADR 0017)。将来、一日単位で
/// 自動で記録するようになっても、この画面はそのまま使える。
/// 線はノイズを除いた点でつなぎ(2-2、track_cleaner.dart)、測位した時刻で色を変える
/// (青 → 紫 → 橙、time_gradient.dart)。線は測位した時刻の順に伸びていくように再生する
/// (replay.dart)。電車などに乗っていた区間は、歩いた線と分けて灰色の破線で描く(ADR 0024)。
/// 点の数は保存した点のまま数える。
/// 滞在(一定の範囲に一定の時間とどまった場所、2-3、stay_detector.dart)を地図に番号で出す。
/// 一覧の散歩は、右のメニューから確認のうえ削除できる(4-3)。記録中の散歩は削除できない。
///
/// 画面下のタブ(AppShell)から開く。データは history_providers.dart。
library;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../location/location_providers.dart';
import '../tracks/track.dart';
import '../tracks/track_cleaner.dart';
import 'history_providers.dart';
import 'replay.dart';
import 'time_gradient.dart';

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summaries = ref.watch(trackSummariesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('振り返り')),
      body: switch (summaries) {
        AsyncValue(:final value?) when value.isEmpty => const _Empty(),
        AsyncValue(hasValue: true) => const Column(
          children: [
            _DayBar(),
            _RangeBar(),
            Expanded(flex: 3, child: _TrackMap()),
            _RangeSummary(),
            Divider(height: 1),
            Expanded(flex: 2, child: _DayTrackList()),
          ],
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

/// 日付の切り替え。「‹ 11月9日(月) ›」。日付をタップするとカレンダーで選べる。
class _DayBar extends ConsumerWidget {
  const _DayBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(displayedDayProvider);
    final today = dayOf(DateTime.now());
    final notifier = ref.read(selectedDayProvider.notifier);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          IconButton(
            tooltip: '前の日',
            icon: const Icon(Icons.chevron_left),
            onPressed: () =>
                notifier.select(DateTime(day.year, day.month, day.day - 1)),
          ),
          Expanded(
            child: TextButton.icon(
              icon: const Icon(Icons.calendar_today, size: 18),
              label: Text(
                formatDate(day),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: day,
                  firstDate: DateTime(2020),
                  lastDate: today,
                );
                if (picked != null) notifier.select(picked);
              },
            ),
          ),
          IconButton(
            tooltip: '次の日',
            icon: const Icon(Icons.chevron_right),
            onPressed: day.isBefore(today)
                ? () => notifier.select(
                    DateTime(day.year, day.month, day.day + 1),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

/// 時間の範囲。ドラッグ中は表示だけを変え、指を離したときに軌跡を読み直す
/// (動かすたびに DB を読むと重いため)。
class _RangeBar extends ConsumerStatefulWidget {
  const _RangeBar();

  @override
  ConsumerState<_RangeBar> createState() => _RangeBarState();
}

class _RangeBarState extends ConsumerState<_RangeBar> {
  /// ドラッグ中の値。ドラッグしていないときは null。
  RangeValues? _dragging;

  @override
  Widget build(BuildContext context) {
    final range = ref.watch(selectedTimeRangeProvider);
    final values =
        _dragging ??
        RangeValues(range.startMinute.toDouble(), range.endMinute.toDouble());
    final isWholeDay = range == wholeDay && _dragging == null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                '${formatMinute(values.start.round())}〜'
                '${formatMinute(values.end.round())}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const Spacer(),
              if (!isWholeDay)
                TextButton(
                  onPressed: () => ref
                      .read(selectedTimeRangeProvider.notifier)
                      .select(wholeDay),
                  child: const Text('一日全体'),
                ),
            ],
          ),
          RangeSlider(
            values: values,
            min: 0,
            max: minutesPerDay.toDouble(),
            // 15 分刻み
            divisions: minutesPerDay ~/ 15,
            onChanged: (v) {
              if (v.end - v.start >= 15) setState(() => _dragging = v);
            },
            onChangeEnd: (v) {
              setState(() => _dragging = null);
              ref.read(selectedTimeRangeProvider.notifier).select((
                startMinute: v.start.round(),
                endMinute: v.end.round(),
              ));
            },
          ),
        ],
      ),
    );
  }
}

/// 選んだ範囲の軌跡の地図。ノイズを除いた線を、散歩ごと・記録が途切れたところで分けて描き、
/// 範囲の最初の点に「始」、最後の点に「終」、滞在した場所に古い順の番号を出す。
/// その下に、記録したすべての点(精度の悪い点も含む)を時刻の順につないだ線を、細く薄く描く。
/// ノイズを除いた線が途切れたところや、精度が悪くて線にならなかったところも、歩いた順が分かる。
/// 線は時刻で色を変え、左下に色の凡例を出す。
/// 選び直すたびに、軌跡が収まるように地図を動かす。
///
/// 線は測位した時刻の順に伸びていくように描く(replay.dart)。再生の時間はすべての点で決め、
/// 長く点が来なかった間は飛ばす。読み込むたびに最初から自動で
/// 再生し、地図の下の操作バーで一時停止・好きな時刻への移動・速さの切り替えができる。
/// 「終」の印は最後まで描いたときに、滞在の番号はその滞在が始まった時刻を過ぎたときに出す。
/// 乗り物の区間は灰色の破線で描く。再生の時間には含めないので、再生がその時刻を過ぎると一度に出る。
class _TrackMap extends ConsumerStatefulWidget {
  const _TrackMap();

  @override
  ConsumerState<_TrackMap> createState() => _TrackMapState();

  /// 滞在した場所の印。線の色と紛れないよう、白地に黒い縁と番号にする。
  static Marker _stay(LatLng point, int number) => Marker(
    point: point,
    width: 26,
    height: 26,
    child: Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black87, width: 2),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)],
      ),
      child: Text(
        '$number',
        style: const TextStyle(
          color: Colors.black87,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    ),
  );

  static Marker _endpoint(LatLng point, String label, Color color) => Marker(
    point: point,
    width: 28,
    height: 28,
    child: Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)],
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    ),
  );
}

class _TrackMapState extends ConsumerState<_TrackMap>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);

  /// 再生を始めた線。読み直して別の値になったら、最初から再生し直す。
  List<List<TrackPoint>>? _replayed;
  ReplayTimeline _timeline = ReplayTimeline(const []);

  /// 再生の経過時間(倍率をかける前の、実際の時間)。
  Duration _elapsed = Duration.zero;

  /// 前の tick の時点(Ticker の経過時間)。
  Duration _lastTick = Duration.zero;

  /// [replaySpeeds] のどれを使っているか。
  int _speedIndex = 0;

  bool get _finished => _elapsed >= _timeline.total;

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _onTick(Duration now) {
    final delta = now - _lastTick;
    _lastTick = now;
    setState(() {
      _elapsed += delta * (replayBaseRate * replaySpeeds[_speedIndex]);
      if (_finished) {
        _elapsed = _timeline.total;
        _ticker.stop();
      }
    });
  }

  void _play() {
    if (_finished) _elapsed = Duration.zero;
    _lastTick = Duration.zero;
    _ticker.start();
  }

  void _togglePlay() =>
      setState(() => _ticker.isActive ? _ticker.stop() : _play());

  void _seek(Duration elapsed) {
    _ticker.stop();
    setState(() => _elapsed = elapsed);
  }

  void _changeSpeed() =>
      setState(() => _speedIndex = (_speedIndex + 1) % replaySpeeds.length);

  /// 読み直した点を受け取ったら、最初から再生し直す。
  void _restartIfChanged(List<List<TrackPoint>> points) {
    if (identical(points, _replayed)) return;
    _replayed = points;
    _timeline = ReplayTimeline(points, maxPause: replayMaxPause);
    _elapsed = Duration.zero;
    _ticker.stop();
    if (_timeline.total > Duration.zero) _play();
  }

  @override
  Widget build(BuildContext context) {
    // 記録したすべての点(軌跡ごと、時刻順)。再生の時間・始と終・地図を合わせる範囲に使う
    final raw = ref.watch(rangePointsProvider).value ?? const [];
    _restartIfChanged(raw);
    final segments = ref.watch(rangeLinesProvider).value ?? const [];
    final day = ref.watch(displayedDayProvider);
    final range = ref.watch(selectedTimeRangeProvider);
    final vehicles = ref.watch(rangeVehicleLinesProvider).value ?? const [];
    final all = [
      for (final s in raw) ...[for (final p in s) p.position],
    ];
    // 地図を合わせる範囲は、乗り物の区間も含める
    final fit = [
      ...all,
      for (final s in vehicles) ...[for (final p in s) p.position],
    ];
    final span = timeSpanOf(raw);
    final stays = ref.watch(rangeStaysProvider).value ?? const [];

    // 再生で描き終えている時刻までの線と滞在
    final now = _timeline.timeAt(_elapsed);
    final shown = now == null || _finished
        ? segments
        : linesUntil(segments, now);
    final shownRaw = now == null || _finished ? raw : linesUntil(raw, now);
    final lines = [
      for (final s in shown) [for (final p in s) p.position],
    ];
    final shownVehicles = [
      for (final s
          in now == null || _finished ? vehicles : linesUntil(vehicles, now))
        [for (final p in s) p.position],
    ];
    final shownStays = [
      for (final (i, s) in stays.indexed)
        if (now == null || _finished || !s.startedAt.isAfter(now))
          (number: i + 1, stay: s),
    ];

    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              FlutterMap(
                // 選び直したら地図を作り直し、initialCameraFit で軌跡に合わせる。
                // 再生中に線が伸びても作り直さないよう、全体の点の数で決める
                key: ValueKey((day, range, fit.length)),
                options: MapOptions(
                  initialCenter: fallbackMapCenter,
                  initialZoom: 14,
                  initialCameraFit: fit.isEmpty
                      ? null
                      : CameraFit.coordinates(
                          coordinates: fit,
                          padding: const EdgeInsets.all(40),
                          maxZoom: 17,
                        ),
                  minZoom: 5,
                  maxZoom: 18,
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    // OSM のタイル利用規約で識別可能な UA が必須
                    userAgentPackageName: 'dev.sanpoplus.app',
                  ),
                  // 記録したすべての点の線。精度の悪い点も含めて時刻の順につなぎ、
                  // ノイズを除いた線の下に細く薄く描く
                  PolylineLayer(
                    polylines: [
                      for (final l in timeGradientLines(shownRaw, span: span))
                        Polyline(
                          points: l.points,
                          strokeWidth: 3,
                          color: l.color.withValues(alpha: 0.45),
                        ),
                    ],
                  ),
                  // 乗り物の区間。歩いた線の下に、色分けしない破線で描く
                  if (shownVehicles.isNotEmpty)
                    PolylineLayer(
                      polylines: [
                        for (final l in shownVehicles)
                          if (l.length >= 2)
                            Polyline(
                              points: l,
                              strokeWidth: 4,
                              color: Colors.blueGrey,
                              pattern: StrokePattern.dashed(segments: [10, 8]),
                            ),
                      ],
                    ),
                  // 白い縁取り。色ごとの線に縁を付けると、つなぎ目で次の線の縁が前の線に
                  // 重なるので、散歩ごとの線を 1 本ずつ下に敷く
                  PolylineLayer(
                    polylines: [
                      for (final l in lines)
                        if (l.length >= 2)
                          Polyline(
                            points: l,
                            strokeWidth: 9,
                            color: Colors.white,
                          ),
                    ],
                  ),
                  // 色は再生の途中でも全体の時刻の範囲で決める
                  PolylineLayer(
                    polylines: [
                      for (final l in timeGradientLines(shown, span: span))
                        Polyline(
                          points: l.points,
                          strokeWidth: 5,
                          color: l.color,
                        ),
                    ],
                  ),
                  MarkerLayer(
                    markers: [
                      for (final s in shownStays)
                        _TrackMap._stay(s.stay.center, s.number),
                      if (all.isNotEmpty)
                        _TrackMap._endpoint(all.first, '始', Colors.green),
                      if (all.length >= 2 && _finished)
                        _TrackMap._endpoint(all.last, '終', Colors.red),
                    ],
                  ),
                  const RichAttributionWidget(
                    attributions: [
                      TextSourceAttribution('OpenStreetMap contributors'),
                    ],
                  ),
                ],
              ),
              if (span != null && all.length >= 2)
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: _TimeLegend(
                    start: formatMinute(minuteOfDay(span.start, day)),
                    end: formatMinute(minuteOfDay(span.end, day)),
                  ),
                ),
              if (fit.isEmpty)
                Center(
                  child: Material(
                    elevation: 2,
                    borderRadius: BorderRadius.circular(8),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Text('この時間の記録はありません'),
                    ),
                  ),
                ),
            ],
          ),
        ),
        // 再生する長さがないとき(点が 1 つだけなど)は操作バーを出さない
        if (_timeline.total > Duration.zero && now != null)
          _ReplayBar(
            playing: _ticker.isActive,
            finished: _finished,
            elapsed: _elapsed,
            total: _timeline.total,
            time: formatTime(now),
            speed: replaySpeeds[_speedIndex],
            onTogglePlay: _togglePlay,
            onSeek: _seek,
            onChangeSpeed: _changeSpeed,
          ),
      ],
    );
  }
}

/// 再生の操作バー。再生・一時停止、経過のスライダー、描き終えている時刻、速さの切り替え。
class _ReplayBar extends StatelessWidget {
  const _ReplayBar({
    required this.playing,
    required this.finished,
    required this.elapsed,
    required this.total,
    required this.time,
    required this.speed,
    required this.onTogglePlay,
    required this.onSeek,
    required this.onChangeSpeed,
  });

  final bool playing;
  final bool finished;
  final Duration elapsed;
  final Duration total;

  /// 描き終えている時刻(「18:35」の形)。
  final String time;

  /// 等速に対する倍率。
  final int speed;
  final VoidCallback onTogglePlay;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onChangeSpeed;

  @override
  Widget build(BuildContext context) {
    final max = total.inMilliseconds.toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          IconButton(
            tooltip: playing
                ? '一時停止'
                : finished
                ? 'もう一度再生'
                : '再生',
            icon: Icon(
              playing
                  ? Icons.pause
                  : finished
                  ? Icons.replay
                  : Icons.play_arrow,
            ),
            onPressed: onTogglePlay,
          ),
          Expanded(
            child: Slider(
              value: elapsed.inMilliseconds.toDouble().clamp(0, max),
              max: max,
              onChanged: (v) => onSeek(Duration(milliseconds: v.round())),
            ),
          ),
          Text(time, style: Theme.of(context).textTheme.labelLarge),
          Tooltip(
            message: '再生の速さ',
            child: TextButton(onPressed: onChangeSpeed, child: Text('×$speed')),
          ),
        ],
      ),
    );
  }
}

/// 線の色の凡例。範囲の最初と最後の点の時刻と、その間の色を並べる。
class _TimeLegend extends StatelessWidget {
  const _TimeLegend({required this.start, required this.end});

  final String start;
  final String end;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall;
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(start, style: style),
            const SizedBox(width: 6),
            Container(
              width: 64,
              height: 6,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                gradient: const LinearGradient(colors: timeGradientColors),
              ),
            ),
            const SizedBox(width: 6),
            Text(end, style: style),
          ],
        ),
      ),
    );
  }
}

/// 選んだ範囲のまとめ。距離はノイズを除いた線の長さの合計(途切れた区間は含めない)、
/// 時間は散歩ごとの最初の点から最後の点までの合計(散歩と散歩の間の時間は含めない)、
/// 点の数は保存した点の数。滞在があれば、その数も出す。
/// 電車などに乗っていた区間があれば、その距離を歩いた距離とは別に出す。
class _RangeSummary extends ConsumerWidget {
  const _RangeSummary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final segments = ref.watch(rangePointsProvider).value ?? const [];
    final points = segments.fold(0, (n, s) => n + s.length);
    final distance = cleanedLengthMeters(
      ref.watch(rangeLinesProvider).value ?? const [],
    );
    final stays = ref.watch(rangeStaysProvider).value?.length ?? 0;
    final vehicleDistance = cleanedLengthMeters(
      ref.watch(rangeVehicleLinesProvider).value ?? const [],
    );
    final duration = segments.fold(
      Duration.zero,
      (d, s) =>
          s.isEmpty ? d : d + s.last.recordedAt.difference(s.first.recordedAt),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          const Icon(Icons.directions_walk, size: 20),
          const SizedBox(width: 8),
          // 滞在の数まで入るとスマホの幅に収まらないことがあるので、折り返す
          Expanded(
            child: Text(
              points == 0
                  ? 'この範囲 0 点'
                  : 'この範囲 ${formatDistance(distance)} ・ '
                        '${formatDuration(duration)} ・ $points 点'
                        '${stays == 0 ? '' : ' ・ 滞在 $stays か所'}'
                        '${vehicleDistance == 0 ? '' : ' ・ 乗り物 ${formatDistance(vehicleDistance)}'}',
            ),
          ),
        ],
      ),
    );
  }
}

/// 表示する日の散歩の一覧。タップすると時間の範囲をその散歩に合わせる。
class _DayTrackList extends ConsumerWidget {
  const _DayTrackList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(dayTracksProvider);
    final day = ref.watch(displayedDayProvider);

    if (tracks.isEmpty) {
      return const Center(child: Text('この日の記録はありません'));
    }
    return RefreshIndicator(
      onRefresh: () => ref.refresh(trackSummariesProvider.future),
      child: ListView.separated(
        itemCount: tracks.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) => _TrackTile(
          summary: tracks[i],
          onTap: () => ref
              .read(selectedTimeRangeProvider.notifier)
              .selectTrack(tracks[i].track, day),
          onDelete: tracks[i].track.isFinished
              ? () => _confirmDelete(context, ref, tracks[i])
              : null,
        ),
      ),
    );
  }

  /// 確かめてから散歩を消す。端末にしかない記録なので、元に戻せないことを伝える。
  static Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    TrackSummary summary,
  ) async {
    final track = summary.track;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('この散歩を削除しますか?'),
        content: Text(
          '${formatTime(track.startedAt)}〜${formatTime(track.endedAt!)} の記録'
          '(${summary.pointCount} 点)をこの端末から消します。元に戻せません。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final deleted = await ref.read(trackDeletionProvider)(track.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(deleted ? '散歩を削除しました' : '記録中の散歩は削除できません')),
    );
  }
}

/// 散歩 1 回分の行。
class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.summary,
    required this.onTap,
    required this.onDelete,
  });

  final TrackSummary summary;
  final VoidCallback onTap;

  /// 削除を選んだとき。記録中など削除できないときは null で、メニューを出さない。
  final VoidCallback? onDelete;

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
      onTap: onTap,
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
      title: Text(time),
      subtitle: Text(
        [
          if (recording) '記録中' else formatDuration(duration),
          formatDistance(summary.distanceMeters),
          '${summary.pointCount} 点',
        ].join(' ・ '),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.map_outlined),
          if (onDelete case final onDelete?)
            PopupMenuButton<void>(
              tooltip: 'メニュー',
              itemBuilder: (_) => [
                PopupMenuItem(
                  onTap: onDelete,
                  child: const ListTile(
                    leading: Icon(Icons.delete_outline),
                    title: Text('この散歩を削除'),
                  ),
                ),
              ],
            ),
        ],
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
              '歩いた道は自動で記録します。\n歩いたあとに、ここで日付と時間を選んで見返せます。',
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

/// 0 時からの分を「9:05」の形にする。1440 は「24:00」。
String formatMinute(int minute) =>
    '${minute ~/ 60}:${(minute % 60).toString().padLeft(2, '0')}';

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
