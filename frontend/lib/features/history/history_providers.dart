/// 振り返りの画面で使うデータ。
///
/// [trackSummariesProvider] が、端末内 DB に保存した散歩の一覧(まとめ)を新しい順に返す。
/// 記録を始めたとき・終えたときに読み直す。記録中に点が増えるたびには読み直さない
/// (点ごとに全部の軌跡を読み直すと重いため。記録中の点の数は地図の画面のボタンに出ている)。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../tracks/track.dart';
import '../tracks/track_recorder.dart';

final trackSummariesProvider = FutureProvider<List<TrackSummary>>((ref) {
  // 記録中の軌跡の ID が変わったとき(始めた・終えた)だけ読み直す
  ref.watch(
    trackRecorderProvider.select(
      (s) => s is TrackRecordingActive ? s.trackId : null,
    ),
  );
  return ref.watch(trackRepositoryProvider).fetchSummaries();
});
