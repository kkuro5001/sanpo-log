import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/map/sanpo_map.dart';
import '../location/location_providers.dart';
import '../spots/facing.dart';
import '../spots/spot.dart';
import '../spots/spot_providers.dart';
import '../tracks/background_location.dart';
import '../tracks/track_recorder.dart';

/// ホーム画面。現在地の地図と、周辺スポットの提案を出す。
class HomeMapScreen extends ConsumerStatefulWidget {
  const HomeMapScreen({super.key});

  @override
  ConsumerState<HomeMapScreen> createState() => _HomeMapScreenState();
}

class _HomeMapScreenState extends ConsumerState<HomeMapScreen> {
  final _mapController = SanpoMapController();

  /// 提案シートの今の高さ(画面に対する割合)。地図のボタンをシートのすぐ上に置くために追う。
  double _sheetExtent = _SuggestionSheet.initialSize;

  /// シートをこれより高く引き出したら、地図のボタンを隠す(画面の上の方に浮いて邪魔になるため)。
  static const _hideButtonsAbove = 0.5;

  /// 地図は [fallbackMapCenter] で即座に描き、現在地が確定したら移動する。
  /// 測位を待ってから描画すると、室内では十数秒間なにも出ない画面になるため。
  static const _initialZoom = 15.0;

  /// 設定画面から戻ってきたときに、権限・位置情報サービスを確かめ直す。
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _recheckAfterSettings);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// 設定で直すしかない状態(設定で拒否・位置情報サービスがオフ)のときだけ確かめ直す。
  /// 許可ダイアログで拒否されたときは対象にしない。Android では許可ダイアログを閉じたときにも
  /// onResume が呼ばれるため、確かめ直すとダイアログが出続けてしまう。
  void _recheckAfterSettings() {
    final state = ref.read(currentLocationProvider).value;
    if (state case LocationUnavailable(
      problem: LocationProblem.deniedForever || LocationProblem.serviceDisabled,
    )) {
      ref.invalidate(currentLocationProvider);
    }
  }

  /// 地図を [position] に動かす。
  void _moveTo(LatLng position) =>
      _mapController.moveTo(position, _initialZoom);

  /// 「現在地へ」ボタン。現在地がわかっていればそこへ動かし、わからなければ
  /// 権限の確認からやり直す(拒否されていれば、もう一度許可ダイアログが出る)。
  void _goToCurrentLocation() {
    final live = ref.read(livePositionProvider).value;
    if (live != null) {
      _moveTo(live);
    } else {
      ref.invalidate(currentLocationProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 現在地が取れたら、その場所に地図を動かす。
    ref.listen(currentLocationProvider, (_, next) {
      if (next.value case LocationAvailable(:final position)) _moveTo(position);
    });

    final center = ref.watch(mapCenterProvider);
    final locationState = ref.watch(currentLocationProvider);
    final livePosition = ref.watch(livePositionProvider).value;
    // 「おすすめ 1 つ」がオンならその 1 つだけ、オフなら提案のすべて
    final shown = ref.watch(shownSpotsProvider);
    final recommending = ref.watch(recommendationProvider) != null;
    final facingOnly = ref.watch(facingOnlyProvider);
    final radius = ref.watch(searchRadiusProvider);
    final spotsAsync = ref.watch(spotsInRadiusProvider);
    final visited = ref.watch(visitedSpotIdsProvider).value ?? const {};
    final heading = ref.watch(activeHeadingProvider);
    final facingOrigin = ref.watch(facingOriginProvider);
    final facing = heading == null
        ? null
        : facingEdges(facingOrigin, heading, radius);

    return Scaffold(
      body: Stack(
        children: [
          // 下の提案のシートに隠れる分を空け、Google マップのロゴが隠れないようにする
          LayoutBuilder(
            builder: (context, constraints) => SanpoMap(
              controller: _mapController,
              // 初回描画用。現在地の確定後は上の ref.listen が動かす。
              initialCenter: center,
              initialZoom: _initialZoom,
              minZoom: 10,
              maxZoom: 18,
              padding: EdgeInsets.only(
                bottom: constraints.maxHeight * _SuggestionSheet.initialSize,
              ),
              // 「向いている方向だけ」で絞っているときは、扇の両端を破線で描く
              lineLayers: [
                if (facing case (final left, final right))
                  [
                    for (final edge in [left, right])
                      MapLine(
                        points: [facingOrigin, edge],
                        color: Colors.blue.withValues(alpha: 0.6),
                        width: 2,
                        dashed: true,
                      ),
                  ],
              ],
              // 提案範囲の可視化
              circles: [
                MapCircle(
                  center: center,
                  radiusMeters: radius,
                  color: Colors.blue.withValues(alpha: 0.06),
                  borderColor: Colors.blue.withValues(alpha: 0.4),
                ),
              ],
              badges: [
                for (final n in shown)
                  MapBadge(
                    point: n.spot.position,
                    size: 40,
                    // 「行った」スポットは薄くして、まだ行っていない所を目立たせる
                    color: visited.contains(n.spot.id)
                        ? n.spot.category.color.withValues(alpha: 0.4)
                        : n.spot.category.color,
                    icon: visited.contains(n.spot.id)
                        ? Icons.check
                        : n.spot.category.icon,
                    onTap: () => _showSpotDetail(n, recommended: recommending),
                  ),
              ],
              // 現在地がわからないときは出さない(使えない理由は上部の案内に出す)
              myLocation: livePosition,
            ),
          ),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (locationState.value case final LocationUnavailable u)
                  _LocationBanner(state: u),
                if (spotsAsync case AsyncError(:final error))
                  _TopBanner(message: 'スポットを読み込めませんでした: $error'),
              ],
            ),
          ),
          NotificationListener<DraggableScrollableNotification>(
            onNotification: (n) {
              setState(() => _sheetExtent = n.extent);
              return false;
            },
            child: _SuggestionSheet(
              spots: shown,
              recommending: recommending,
              onTapSpot: (n) => _showSpotDetail(n, recommended: recommending),
              onPickAnother: _pickAnother,
            ),
          ),
          // 地図のボタンは、シートに重ならないようシートの上端のすぐ上に置き、シートを
          // 引き出したら一緒に上がる。Scaffold の floatingActionButton だと画面の下に
          // 固定され、シートの見出しや半径の表示に重なっていた
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final hidden = _sheetExtent > _hideButtonsAbove;
                return Stack(
                  children: [
                    Positioned(
                      right: 16,
                      bottom: constraints.maxHeight * _sheetExtent + 12,
                      child: IgnorePointer(
                        ignoring: hidden,
                        child: AnimatedOpacity(
                          opacity: hidden ? 0 : 1,
                          duration: const Duration(milliseconds: 150),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              _ToggleFab(
                                heroTag: 'facing_only',
                                icon: Icons.navigation,
                                selected: facingOnly,
                                tooltip: facingOnly
                                    ? '向いている方向だけ出すのをやめる'
                                    : '向いている方向だけ出す',
                                onPressed: _toggleFacing,
                              ),
                              const SizedBox(height: 8),
                              _ToggleFab(
                                heroTag: 'recommend_one',
                                icon: Icons.casino,
                                selected: recommending,
                                tooltip: recommending
                                    ? 'すべてのスポットに戻す'
                                    : 'おすすめを 1 つだけ出す',
                                onPressed: _toggleRecommendation,
                              ),
                              const SizedBox(height: 8),
                              FloatingActionButton.small(
                                heroTag: 'my_location',
                                onPressed: _goToCurrentLocation,
                                tooltip: '現在地へ',
                                child: const Icon(Icons.my_location),
                              ),
                              const SizedBox(height: 12),
                              const _BackgroundLocationPrompt(),
                              const _RecordButton(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// 「向いている方向だけ」ボタン(features.md 1-10、ADR 0041)。
  /// オンにしても向きがわからなければ(コンパスがない・Web)、絞り込めないことを知らせる。
  Future<void> _toggleFacing() async {
    final notifier = ref.read(facingOnlyProvider.notifier)..toggle();
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    if (!ref.read(facingOnlyProvider)) return;
    final heading = await ref
        .read(headingProvider.future)
        .timeout(const Duration(seconds: 3), onTimeout: () => null)
        .catchError((Object _) => null);
    if (!mounted || !ref.read(facingOnlyProvider)) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          heading == null
              ? 'この端末では向きがわからないため、すべての方向のスポットを出しています'
              : '${compassPointName(heading)}の方向のスポットだけを出しています',
        ),
      ),
    );
    // 向きがわからないまま「オン」の見た目で残さない
    if (heading == null) notifier.toggle();
  }

  /// 「おすすめ 1 つ」ボタン(features.md 1-11、ADR 0042)。オンにすると、いま出している
  /// スポットから 1 つ選んで地図と一覧をその 1 つにし、詳細を開く。オフで全部に戻す。
  void _toggleRecommendation() {
    final recommendation = ref.read(recommendationProvider.notifier);
    if (ref.read(recommendationProvider) != null) {
      recommendation.stop();
      return;
    }
    if (!recommendation.start()) {
      _showNothingToPick();
      return;
    }
    _showRecommended();
  }

  /// 「別の場所にする」。選び直して、地図をそこへ動かす。
  void _pickAnother() {
    if (!ref.read(recommendationProvider.notifier).pickAnother()) {
      _showNothingToPick();
      return;
    }
    _showRecommended();
  }

  void _showRecommended() {
    final picked = ref.read(recommendationProvider);
    if (picked == null) return;
    _mapController.moveTo(picked.spot.position, _initialZoom);
    _showSpotDetail(picked, recommended: true);
  }

  void _showNothingToPick() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('選べるスポットがありません。半径を広げるか、絞り込みを見直してください')),
      );
  }

  /// [recommended] なら、詳細に「おすすめの寄り道」と「別の場所にする」を出す。
  void _showSpotDetail(NearbySpot n, {bool recommended = false}) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      // 一覧から開くと、本文の高さが画面の半分を超えることがある
      isScrollControlled: true,
      builder: (sheetContext) => _SpotDetail(
        nearby: n,
        onPickAnother: recommended
            ? () {
                Navigator.pop(sheetContext);
                _pickAnother();
              }
            : null,
      ),
    );
  }
}

/// 記録の状態(features.md 2-1)。常に記録するので(ADR 0026)、記録中は止めるボタンではなく
/// 「記録中」と保存した点の数だけを小さく出す。
///
/// 記録を始められなかったとき(権限がない・位置情報がオフなど)は「記録を始める」ボタンを出し、
/// 理由を SnackBar で知らせる。自動ではやり直さないので、このボタンでやり直す。
class _RecordButton extends ConsumerWidget {
  const _RecordButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(trackRecorderProvider, (_, next) {
      if (next case TrackRecordingIdle(:final error?)) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(error)));
      }
    });

    final state = ref.watch(trackRecorderProvider);
    final recorder = ref.read(trackRecorderProvider.notifier);
    final colors = Theme.of(context).colorScheme;

    return switch (state) {
      TrackRecordingActive(:final pointCount) => Material(
        elevation: 2,
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.fiber_manual_record, size: 12, color: colors.error),
              const SizedBox(width: 6),
              Text('記録中($pointCount 点)'),
            ],
          ),
        ),
      ),
      TrackRecordingStarting() => const FloatingActionButton.extended(
        heroTag: 'record',
        onPressed: null,
        icon: SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        label: Text('準備しています'),
      ),
      TrackRecordingIdle() => FloatingActionButton.extended(
        heroTag: 'record',
        onPressed: recorder.start,
        icon: const Icon(Icons.fiber_manual_record),
        label: const Text('記録を始める'),
      ),
    };
  }
}

/// 位置情報が「常に許可」でないときに、記録の表示の上に出す警告(features.md 2-1、ADR 0026・0037)。
///
/// 「アプリの使用中のみ」では、画面を消している間は位置が 3 分に 1 回ほど、100m ほどの粗さでしか
/// 届かず、歩いた道が線にならない(実機で確かめた。experiments/android-track-data.md)。
/// 端末の再起動・アプリの更新のあとも、アプリを開くまで記録が止まる。
/// 押すと理由を説明するダイアログを出し、「設定する」で申請する(Android 11 以降は設定画面が開く)。
/// 記録中で、許可されていないときだけ出す。設定画面から戻ってきたら確かめ直す。
class _BackgroundLocationPrompt extends ConsumerStatefulWidget {
  const _BackgroundLocationPrompt();

  @override
  ConsumerState<_BackgroundLocationPrompt> createState() =>
      _BackgroundLocationPromptState();
}

class _BackgroundLocationPromptState
    extends ConsumerState<_BackgroundLocationPrompt> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.invalidate(backgroundLocationGrantedProvider),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('位置情報を「常に許可」にしてください'),
        content: const Text(
          '「アプリの使用中のみ」では、画面を消している間は位置が 3 分に 1 回ほど、'
          '100m ほどの粗さでしか届かず、歩いた道が線になりません。'
          '端末を再起動したあとや、アプリを更新したあとも、アプリを開くまで記録が止まります。\n\n'
          '次の画面で「常に許可」を選んでください。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('あとで'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('設定する'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final granted = await ref.read(backgroundLocationRequestProvider)();
    if (granted || !mounted) return;
    // 前に断ったときなどは、申請しても設定画面が開かないことがある。自分で開けるようにする
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('設定の「位置情報」で「常に許可」を選べます'),
          action: SnackBarAction(
            label: '設定を開く',
            onPressed: () => ref.read(openAppSettingsProvider)(),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final recording = ref.watch(trackRecorderProvider) is TrackRecordingActive;
    final granted = ref.watch(backgroundLocationGrantedProvider).value ?? true;
    if (!recording || granted) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ActionChip(
        avatar: Icon(
          Icons.warning_amber_rounded,
          size: 18,
          color: colors.onErrorContainer,
        ),
        label: Text(
          '画面を消すと記録が粗くなります',
          style: TextStyle(color: colors.onErrorContainer),
        ),
        backgroundColor: colors.errorContainer,
        onPressed: _ask,
      ),
    );
  }
}

/// 表示の絞り込み。先頭に「行ったことがない所だけ」、続けてカテゴリを件数つきで並べ、
/// 構成が一目でわかるようにしている。
class _CategoryFilter extends ConsumerWidget {
  const _CategoryFilter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = ref.watch(visibleCategoriesProvider);
    final counts = ref.watch(categoryCountsProvider);
    final hideVisited = ref.watch(hideVisitedProvider);

    // 半径内に 1 件もないカテゴリはチップごと出さない
    final shown = SpotCategory.values.where((c) => (counts[c] ?? 0) > 0);

    return SizedBox(
      // Chip の既定の高さ + 余白。低くするとラベルが省略されてしまう。
      height: 56,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          // 件数が 0 になっても消さない(オンのまま戻せなくなるため)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _FilterChip(
              icon: Icons.flag,
              label: '行ったことがない所だけ',
              color: Theme.of(context).colorScheme.primary,
              selected: hideVisited,
              onTap: () => ref.read(hideVisitedProvider.notifier).toggle(),
            ),
          ),
          for (final c in shown)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _FilterChip(
                icon: c.icon,
                label: '${c.label} ${counts[c] ?? 0}',
                color: c.color,
                selected: visible.contains(c),
                onTap: () =>
                    ref.read(visibleCategoriesProvider.notifier).toggle(c),
              ),
            ),
        ],
      ),
    );
  }
}

/// 絞り込み 1 件分のチップ。
///
/// FilterChip は日本語ラベルのときに幅の計算が合わず文字が欠けたため、
/// 内部寸法に頼らない作りにしている。
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.15) : Colors.transparent,
          border: Border.all(
            color: selected ? color : Theme.of(context).dividerColor,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? color : Theme.of(context).disabledColor,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              softWrap: false,
              style: TextStyle(
                color: selected ? null : Theme.of(context).disabledColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 画面下部の提案一覧。地図を見ながら引き出せるようにシートにしている。
///
/// 「おすすめ 1 つ」がオンのときは、見出しを「おすすめの寄り道」にし、「別の場所にする」を出す。
class _SuggestionSheet extends ConsumerWidget {
  const _SuggestionSheet({
    required this.spots,
    required this.recommending,
    required this.onTapSpot,
    required this.onPickAnother,
  });

  /// 一覧に出すスポット(おすすめがオンならその 1 つ)。
  final List<NearbySpot> spots;
  final bool recommending;
  final void Function(NearbySpot) onTapSpot;
  final VoidCallback onPickAnother;

  /// 最初に開いている高さ(画面に対する割合)。
  static const initialSize = 0.25;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final radius = ref.watch(searchRadiusProvider);
    // 初回の検索が終わるまでは「0 件」と区別して出す。
    // 半径を動かしたときは直前の結果が残るので、ここには入らない。
    final searching = ref.watch(
      spotsInRadiusProvider.select((s) => s.isLoading && !s.hasValue),
    );
    final visited = ref.watch(visitedSpotIdsProvider).value ?? const {};

    return DraggableScrollableSheet(
      initialChildSize: initialSize,
      minChildSize: 0.12,
      maxChildSize: 0.8,
      builder: (context, scrollController) {
        return Material(
          elevation: 8,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        searching
                            ? '近くの寄り道を探しています…'
                            : recommending
                            ? 'おすすめの寄り道'
                            : '近くの寄り道 ${spots.length} 件',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    if (recommending)
                      TextButton.icon(
                        onPressed: onPickAnother,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('別の場所にする'),
                      ),
                    Text('${radius.round()}m'),
                  ],
                ),
              ),
              // 半径を変えると提案件数がどう変わるかを体感するためのスライダー
              Slider(
                value: radius,
                min: 100,
                max: 2000,
                divisions: 19,
                label: '${radius.round()}m',
                onChanged: (v) =>
                    ref.read(searchRadiusProvider.notifier).update(v),
              ),
              const _CategoryFilter(),
              const SizedBox(height: 8),
              Expanded(
                // ListView は、何も指定しないと画面上端の余白(ステータスバーの高さ)を
                // 自分の上にも空ける。シートは画面の下にあるので要らず、絞り込みの下が
                // 空白になっていた(Pixel 9a で約 58dp)。3 つとも余白なしにする
                child: searching
                    ? ListView(
                        padding: EdgeInsets.zero,
                        controller: scrollController,
                        children: const [
                          Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: CircularProgressIndicator()),
                          ),
                        ],
                      )
                    : spots.isEmpty
                    ? ListView(
                        padding: EdgeInsets.zero,
                        controller: scrollController,
                        children: const [
                          Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'この範囲に提案できるスポットがありません。\n'
                              '半径を広げるか、絞り込みを見直してください。',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      )
                    : ListView.builder(
                        padding: EdgeInsets.zero,
                        controller: scrollController,
                        itemCount: spots.length,
                        itemBuilder: (context, i) {
                          final n = spots[i];
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor: n.spot.category.color,
                              child: Icon(
                                n.spot.category.icon,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            title: Text(n.spot.name),
                            subtitle: Text(
                              visited.contains(n.spot.id)
                                  ? '${n.spot.category.label} ・ 行った'
                                  : n.spot.category.label,
                            ),
                            trailing: Text('${n.distanceMeters.round()}m'),
                            onTap: () => onTapSpot(n),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// ピンをタップしたときの詳細。OSM の補助タグをそのまま並べている。
///
/// 「行った」ボタンで、行ったことのある場所として記録する(もう一度押すと取り消す)。
///
/// 「おすすめ 1 つ」で開いたときは、上に「おすすめの寄り道」と「別の場所にする」を出す。
class _SpotDetail extends ConsumerWidget {
  const _SpotDetail({required this.nearby, this.onPickAnother});

  final NearbySpot nearby;

  /// 「別の場所にする」を押したとき。null なら(ふつうに開いたとき)ボタンを出さない。
  final VoidCallback? onPickAnother;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spot = nearby.spot;
    final visited =
        ref.watch(visitedSpotIdsProvider).value?.contains(spot.id) ?? false;
    final repository = ref.read(visitedSpotRepositoryProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onPickAnother case final pickAnother?)
            Row(
              children: [
                const Icon(Icons.casino, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'おすすめの寄り道',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                TextButton.icon(
                  onPressed: pickAnother,
                  icon: const Icon(Icons.refresh),
                  label: const Text('別の場所にする'),
                ),
              ],
            ),
          Row(
            children: [
              Icon(spot.category.icon, color: spot.category.color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  spot.name,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${spot.category.label} ・ ${nearby.distanceMeters.round()}m'
            '${spot.isChain ? " ・ チェーン" : ""}'
            '${visited ? " ・ 行った" : ""}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: visited
                ? OutlinedButton.icon(
                    onPressed: () => repository.unmark(spot.id),
                    icon: const Icon(Icons.undo),
                    label: const Text('「行った」を取り消す'),
                  )
                : FilledButton.icon(
                    onPressed: () => repository.markVisited(spot.id),
                    icon: const Icon(Icons.check),
                    label: const Text('行った'),
                  ),
          ),
          if (spot.tags.isNotEmpty) ...[
            const Divider(height: 24),
            for (final e in spot.tags.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('${e.key}: ${e.value}'),
              ),
          ],
          const SizedBox(height: 8),
          Text(
            'OSM ID: ${spot.id}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// 現在地を使えないときの案内。原因に合わせて、直すためのボタンを付ける。
class _LocationBanner extends ConsumerWidget {
  const _LocationBanner({required this.state});

  final LocationUnavailable state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void retry() => ref.invalidate(currentLocationProvider);

    final (label, onPressed) = switch (state.problem) {
      // もう一度、OS の許可ダイアログを出す
      LocationProblem.denied => ('許可する', retry),
      LocationProblem.failed => ('もう一度', retry),
      // 許可ダイアログは出せないので、設定画面を開く(戻ってきたら確かめ直す)。
      // ブラウザでは設定画面を開けないので、アドレスバーから許可してもらう。
      LocationProblem.deniedForever || LocationProblem.serviceDisabled =>
        kIsWeb
            ? (null, null)
            : ('設定を開く', () => openLocationSettingsFor(state.problem)),
    };

    final message = kIsWeb && state.problem == LocationProblem.deniedForever
        ? '${state.reason}。アドレスバーの左のアイコンから位置情報を許可してください'
        : state.reason;

    return _TopBanner(
      message: message,
      actionLabel: label,
      onAction: onPressed,
    );
  }
}

class _TopBanner extends StatelessWidget {
  const _TopBanner({required this.message, this.actionLabel, this.onAction});

  final String message;

  /// 案内の右に出すボタン。null なら出さない。
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Material(
          color: Theme.of(context).colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
                if (actionLabel case final label?)
                  TextButton(onPressed: onAction, child: Text(label)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 地図の右下に置く、オン/オフを切り替える小さい丸ボタン。オンのときは塗りつぶす。
class _ToggleFab extends StatelessWidget {
  const _ToggleFab({
    required this.heroTag,
    required this.icon,
    required this.selected,
    required this.tooltip,
    required this.onPressed,
  });

  final String heroTag;
  final IconData icon;
  final bool selected;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FloatingActionButton.small(
      heroTag: heroTag,
      onPressed: onPressed,
      tooltip: tooltip,
      backgroundColor: selected ? colors.primary : null,
      foregroundColor: selected ? colors.onPrimary : null,
      child: Icon(icon),
    );
  }
}
