import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../location/location_providers.dart';
import '../spots/spot.dart';
import '../spots/spot_providers.dart';
import '../spots/survey_area.dart';
import '../tracks/background_location.dart';
import '../tracks/track_recorder.dart';

/// ホーム画面。現在地の地図と、周辺スポットの提案を出す。
class HomeMapScreen extends ConsumerStatefulWidget {
  const HomeMapScreen({super.key});

  @override
  ConsumerState<HomeMapScreen> createState() => _HomeMapScreenState();
}

class _HomeMapScreenState extends ConsumerState<HomeMapScreen> {
  final _mapController = MapController();

  /// 地図は選択中エリアの中心で即座に描き、現在地が確定したら移動する。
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
    _mapController.dispose();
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
  /// move() をビルド中に呼ぶとタイルレイヤーの更新が走らず地図が白いままになるため、
  /// フレーム描画後に実行する。
  void _moveTo(LatLng position) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _mapController.move(position, _initialZoom);
    });
  }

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
    // 現在地が取れたら、その場所に地図を動かす(調査エリアの外でも実際の現在地を出す)。
    ref.listen(currentLocationProvider, (_, next) {
      if (next.value case LocationAvailable(:final position)) _moveTo(position);
    });
    // エリアを切り替えたら、スポットを探す中心(エリアの中心か、範囲内なら現在地)に動かす。
    ref.listen(
      selectedAreaProvider,
      (_, _) => _moveTo(ref.read(mapCenterProvider)),
    );

    final center = ref.watch(mapCenterProvider);
    final locationState = ref.watch(currentLocationProvider);
    final livePosition = ref.watch(livePositionProvider).value;
    final nearby = ref.watch(nearbySpotsProvider);
    final radius = ref.watch(searchRadiusProvider);
    final spotsAsync = ref.watch(spotsInRadiusProvider);

    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              // 初回描画用。現在地の確定後は上の ref.listen が動かす。
              initialCenter: center,
              initialZoom: _initialZoom,
              minZoom: 10,
              maxZoom: 18,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                // OSM のタイル利用規約で識別可能な UA が必須
                userAgentPackageName: 'dev.sanpoplus.app',
              ),
              // 提案範囲の可視化
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: center,
                    radius: radius,
                    useRadiusInMeter: true,
                    color: Colors.blue.withValues(alpha: 0.06),
                    borderColor: Colors.blue.withValues(alpha: 0.4),
                    borderStrokeWidth: 1,
                  ),
                ],
              ),
              MarkerLayer(
                markers: [
                  for (final n in nearby)
                    Marker(
                      point: n.spot.position,
                      width: 40,
                      height: 40,
                      child: _SpotPin(
                        spot: n.spot,
                        onTap: () => _showSpotDetail(n),
                      ),
                    ),
                  if (livePosition != null)
                    _currentLocationMarker(livePosition),
                ],
              ),
              RichAttributionWidget(
                attributions: [
                  TextSourceAttribution('OpenStreetMap contributors'),
                ],
              ),
            ],
          ),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _AreaSelector(),
                if (locationState.value case final LocationUnavailable u)
                  _LocationBanner(state: u),
                if (ref.watch(isOutsideSurveyAreaProvider))
                  const _TopBanner(
                    message: '現在地はこのエリアの調査範囲外です。スポットはエリアの中心の周りから探しています。',
                  ),
                if (spotsAsync case AsyncError(:final error))
                  _TopBanner(message: 'スポットを読み込めませんでした: $error'),
              ],
            ),
          ),
          _SuggestionSheet(nearby: nearby, onTapSpot: _showSpotDetail),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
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
    );
  }

  /// 現在地のマーカー。歩くと livePositionProvider に合わせて動く。
  /// 現在地がわからないときは出さない(使えない理由は上部の案内に出す)。
  Marker _currentLocationMarker(LatLng position) {
    return Marker(
      point: position,
      width: 24,
      height: 24,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.blue,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
        ),
      ),
    );
  }

  void _showSpotDetail(NearbySpot n) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) => _SpotDetail(nearby: n),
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

/// 位置情報が「常に許可」でないときに、記録の表示の上に出す案内(features.md 2-1、ADR 0026)。
///
/// 「常に許可」にすると、端末の再起動・アプリの更新のあとも、アプリを開かずに記録が始まる。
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
        title: const Text('位置情報を「常に許可」にしますか'),
        content: const Text(
          '端末を再起動したあとや、アプリを更新したあとも、アプリを開かずに記録を始められるようになります。\n\n'
          '次の画面で「常に許可」を選んでください。許可しなくても、アプリを開いたあとは記録できます。',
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

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ActionChip(
        avatar: const Icon(Icons.restart_alt, size: 18),
        label: const Text('再起動後も記録する'),
        onPressed: _ask,
      ),
    );
  }
}

/// 調査エリアの切り替え。この段階かぎりの開発用 UI。
class _AreaSelector extends ConsumerWidget {
  const _AreaSelector();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedAreaProvider);

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Material(
        elevation: 2,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<SurveyArea>(
              value: selected,
              icon: const Icon(Icons.expand_more),
              borderRadius: BorderRadius.circular(12),
              items: [
                for (final area in SurveyArea.values)
                  DropdownMenuItem(value: area, child: Text(area.label)),
              ],
              onChanged: (area) {
                if (area != null) {
                  ref.read(selectedAreaProvider.notifier).select(area);
                }
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// カテゴリの表示フィルタ。件数つきで、構成が一目でわかるようにしている。
class _CategoryFilter extends ConsumerWidget {
  const _CategoryFilter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = ref.watch(visibleCategoriesProvider);
    final counts = ref.watch(categoryCountsProvider);

    // 半径内に 1 件もないカテゴリはチップごと出さない
    final shown = SpotCategory.values.where((c) => (counts[c] ?? 0) > 0);

    return SizedBox(
      // Chip の既定の高さ + 余白。低くするとラベルが省略されてしまう。
      height: 56,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final c in shown)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _CategoryChip(
                category: c,
                count: counts[c] ?? 0,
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

/// カテゴリ 1 件分のチップ。
///
/// FilterChip は日本語ラベルのときに幅の計算が合わず文字が欠けたため、
/// 内部寸法に頼らない作りにしている。
class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.category,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final SpotCategory category;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = category.color;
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
              category.icon,
              size: 18,
              color: selected ? color : Theme.of(context).disabledColor,
            ),
            const SizedBox(width: 6),
            Text(
              '${category.label} $count',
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

/// 地図上のピン。カテゴリごとに色とアイコンを変える。
class _SpotPin extends StatelessWidget {
  const _SpotPin({required this.spot, required this.onTap});

  final Spot spot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: spot.category.color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)],
        ),
        child: Icon(spot.category.icon, color: Colors.white, size: 18),
      ),
    );
  }
}

/// 画面下部の提案一覧。地図を見ながら引き出せるようにシートにしている。
class _SuggestionSheet extends ConsumerWidget {
  const _SuggestionSheet({required this.nearby, required this.onTapSpot});

  final List<NearbySpot> nearby;
  final void Function(NearbySpot) onTapSpot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final radius = ref.watch(searchRadiusProvider);
    // 初回の検索が終わるまでは「0 件」と区別して出す。
    // 半径を動かしたときは直前の結果が残るので、ここには入らない。
    final searching = ref.watch(
      spotsInRadiusProvider.select((s) => s.isLoading && !s.hasValue),
    );

    return DraggableScrollableSheet(
      initialChildSize: 0.25,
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
                            : '近くの寄り道 ${nearby.length} 件',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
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
                child: searching
                    ? ListView(
                        controller: scrollController,
                        children: const [
                          Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: CircularProgressIndicator()),
                          ),
                        ],
                      )
                    : nearby.isEmpty
                    ? ListView(
                        controller: scrollController,
                        children: const [
                          Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'この範囲に提案できるスポットがありません。\n'
                              '半径を広げるか、カテゴリの絞り込みを見直してください。',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      )
                    : ListView.builder(
                        controller: scrollController,
                        itemCount: nearby.length,
                        itemBuilder: (context, i) {
                          final n = nearby[i];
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
                            subtitle: Text(n.spot.category.label),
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
class _SpotDetail extends StatelessWidget {
  const _SpotDetail({required this.nearby});

  final NearbySpot nearby;

  @override
  Widget build(BuildContext context) {
    final spot = nearby.spot;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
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
            '${spot.isChain ? " ・ チェーン" : ""}',
            style: Theme.of(context).textTheme.bodyMedium,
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
