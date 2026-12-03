/// 振り返りの画面で使うデータ。
///
/// 振り返りは「日付」と「その日の時間の範囲」で軌跡を選ぶ(ADR 0017)。散歩 1 回(軌跡の ID)
/// ではなく時刻で点を引くので、記録の始め方がボタンから一日単位の自動に変わっても使える。
///
/// - [trackSummariesProvider]: 端末内 DB に保存した散歩のまとめ(新しい順)
/// - [displayedDayProvider]: 表示する日。選んでいなければ最後に記録した日(なければ今日)
/// - [selectedTimeRangeProvider]: その日の時間の範囲。日を変えると一日全体に戻る
/// - [dayTracksProvider]: 表示する日に始めた散歩(古い順)
/// - [rangePointsProvider]: 選んだ日と時間の範囲の点(軌跡ごと)。測位したままの値
/// - [rangeLinesProvider]: その点からノイズを除いた線(track_cleaner.dart)。歩いた区間だけ。地図に色の線で描く
/// - [rangeVehicleLinesProvider]: その点のうち、電車などに乗っていた区間の線。地図に破線で描く
/// - [rangeStaysProvider]: その点から見つけた滞在(stay_detector.dart)。地図に番号で出す
/// - [trackDeletionProvider]: 散歩を消し、上の値を読み直す(履歴の削除、features.md 4-3)
///
/// どれも、記録を始めたとき・終えたとき・日が変わって軌跡が切り替わったときと、「振り返り」タブを
/// 開いたとき(app_shell.dart)に読み直す。記録中に点が増えるたびには読み直さない
/// (点ごとに読み直すと重いため。記録中の点の数は地図の画面に出ている)。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../tracks/track.dart';
import '../tracks/track_cleaner.dart';
import '../tracks/stay_detector.dart';
import '../tracks/track_recorder.dart';

/// 記録を始めた・終えたときだけ変わる値を watch して、読み直しのきっかけにする。
void _watchRecordingChanges(Ref ref) => ref.watch(
  trackRecorderProvider.select(
    (s) => s is TrackRecordingActive ? s.trackId : null,
  ),
);

final trackSummariesProvider = FutureProvider<List<TrackSummary>>((ref) {
  _watchRecordingChanges(ref);
  return ref.watch(trackRepositoryProvider).fetchSummaries();
});

/// 日付だけにした日時(現地時刻のその日の 0 時)。
DateTime dayOf(DateTime t) {
  final l = t.toLocal();
  return DateTime(l.year, l.month, l.day);
}

/// その日の 0 時から数えた分。[day] より前なら 0、次の日以降なら 1440(24:00)に丸める。
int minuteOfDay(DateTime t, DateTime day) =>
    t.toLocal().difference(day).inMinutes.clamp(0, minutesPerDay);

const minutesPerDay = 24 * 60;

/// 1 日の中の時間の範囲。0 時からの分で表す(終わりは含まない)。
typedef TimeRange = ({int startMinute, int endMinute});

const TimeRange wholeDay = (startMinute: 0, endMinute: minutesPerDay);

/// 利用者が選んだ日。選んでいなければ null(最後に記録した日を出す)。
class SelectedDay extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  void select(DateTime day) => state = dayOf(day);
}

final selectedDayProvider = NotifierProvider<SelectedDay, DateTime?>(
  SelectedDay.new,
);

/// 表示する日。選んでいなければ、最後に記録した日(記録がなければ今日)。
final displayedDayProvider = Provider<DateTime>((ref) {
  if (ref.watch(selectedDayProvider) case final day?) return day;
  final summaries = ref.watch(trackSummariesProvider).value;
  if (summaries != null && summaries.isNotEmpty) {
    return dayOf(summaries.first.track.startedAt);
  }
  return dayOf(ref.watch(clockProvider)());
});

/// 選んだ時間の範囲。表示する日が変わったら一日全体に戻す。
class SelectedTimeRange extends Notifier<TimeRange> {
  @override
  TimeRange build() {
    ref.watch(displayedDayProvider);
    return wholeDay;
  }

  void select(TimeRange range) => state = range;

  /// 散歩 [track] の開始〜終了に合わせる。記録中・日をまたぐものは、その日の終わりまで。
  void selectTrack(Track track, DateTime day) {
    final start = minuteOfDay(track.startedAt, day);
    final endedAt = track.endedAt;
    // 終了の分は切り上げる(9:41:30 に終えたら 9:42 まで)
    final end = endedAt == null
        ? minutesPerDay
        : minuteOfDay(endedAt.add(const Duration(seconds: 59)), day);
    state = (
      startMinute: start,
      endMinute: end > start ? end : (start + 1).clamp(1, minutesPerDay),
    );
  }
}

final selectedTimeRangeProvider =
    NotifierProvider<SelectedTimeRange, TimeRange>(SelectedTimeRange.new);

/// 表示する日に始めた散歩。古い順(その日の流れの順)。
final dayTracksProvider = Provider<List<TrackSummary>>((ref) {
  final day = ref.watch(displayedDayProvider);
  final summaries = ref.watch(trackSummariesProvider).value ?? const [];
  return [
    for (final s in summaries.reversed)
      if (dayOf(s.track.startedAt) == day) s,
  ];
});

/// 選んだ日と時間の範囲に測位した点。軌跡ごとに分け、古い順に並べる。
/// 軌跡ごとに分けるのは、別の散歩の終わりと始まりを線でつながないため。
final rangePointsProvider = FutureProvider<List<List<TrackPoint>>>((ref) async {
  _watchRecordingChanges(ref);
  final day = ref.watch(displayedDayProvider);
  final range = ref.watch(selectedTimeRangeProvider);
  final byTrack = await ref
      .watch(trackRepositoryProvider)
      .fetchPointsBetween(
        day.add(Duration(minutes: range.startMinute)),
        day.add(Duration(minutes: range.endMinute)),
      );
  return byTrack.values.toList(growable: false);
});

/// [rangePointsProvider] の点からノイズを除いた線。軌跡ごとにノイズを除き、記録が途切れた
/// ところでも線を分ける。古い順。地図の線と、範囲の距離に使う。
final rangeLinesProvider = FutureProvider<List<List<TrackPoint>>>((ref) async {
  final byTrack = await ref.watch(rangePointsProvider.future);
  return [for (final points in byTrack) ...cleanTrack(points)];
});

/// [rangePointsProvider] の点のうち、電車・新幹線などに乗っていた区間の線(ノイズを除いて間引いたもの)。
/// 古い順。地図に破線で描くだけで、距離・滞在・再生の時間には含めない(ADR 0024)。
final rangeVehicleLinesProvider = FutureProvider<List<List<TrackPoint>>>((
  ref,
) async {
  final byTrack = await ref.watch(rangePointsProvider.future);
  return [
    for (final points in byTrack)
      for (final s in cleanSections(points))
        if (s.kind == MovementKind.vehicle) s.points,
  ];
});

/// [rangePointsProvider] の点から見つけた滞在。軌跡ごとに見つけ、古い順に並べる。
/// 範囲の端で切れた滞在は、範囲の中の分だけで判定する。
final rangeStaysProvider = FutureProvider<List<Stay>>((ref) async {
  final byTrack = await ref.watch(rangePointsProvider.future);
  return [for (final points in byTrack) ...detectStays(points)];
});

/// 散歩 [String] を端末から消し、振り返りのデータを読み直す関数。消したら true。
///
/// 記録中の散歩は消さずに false を返す(TrackRepository.deleteTrack)。
/// サーバーへの同期はまだないので、端末から消すだけ。同期を作るときに、消したことを
/// サーバーに伝える仕組みを足す(ADR 0012・0022)。
final trackDeletionProvider = Provider<Future<bool> Function(String trackId)>(
  (ref) => (trackId) async {
    final recorder = ref.read(trackRecorderProvider);
    if (recorder is TrackRecordingActive && recorder.trackId == trackId) {
      return false;
    }
    final deleted = await ref
        .read(trackRepositoryProvider)
        .deleteTrack(trackId);
    ref
      ..invalidate(trackSummariesProvider)
      ..invalidate(rangePointsProvider);
    return deleted;
  },
);
