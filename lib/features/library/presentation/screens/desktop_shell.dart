import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/settings/app_settings.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../player/presentation/providers/player_provider.dart';
import '../../../sharing/presentation/screens/share_screen.dart';
import '../../domain/entities/playlist.dart';
import 'library_screen.dart';
import 'playlists_screen.dart';
import 'settings_screen.dart';

class DesktopShell extends ConsumerStatefulWidget {
  const DesktopShell({super.key});

  @override
  ConsumerState<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends ConsumerState<DesktopShell> {
  int _selectedIndex = 0;
  bool _requestedName = false;
  bool _requestedTour = false;
  bool _isTourVisible = false;
  int _tourStep = 0;
  bool _mobilePlayerHidden = false;
  PlaylistEntity? _openedPlaylist;

  Future<void> _askForName() async {
    if (_requestedName) return;
    _requestedName = true;
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('¿Cómo quieres que te llamemos?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Continuar'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) {
      Future<void>.delayed(
          const Duration(milliseconds: 300), controller.dispose);
      _requestedName = false;
      if (mounted) _askForName();
      return;
    }
    await ref.read(appSettingsProvider.notifier).setDisplayName(name);
    Future<void>.delayed(const Duration(milliseconds: 300), controller.dispose);
    if (mounted) _showProductTourIfNeeded();
  }

  Future<void> _showProductTourIfNeeded() async {
    if (_requestedTour || !mounted) return;
    _requestedTour = true;
    final preferences = await SharedPreferences.getInstance();
    if (preferences.getBool('product_tour_completed_v2') == true || !mounted) {
      return;
    }
    setState(() {
      _tourStep = 0;
      _selectedIndex = 0;
      _isTourVisible = true;
    });
  }

  void _advanceTour() {
    if (_tourStep == _TourStep.items.length - 1) {
      _finishTour();
      return;
    }
    final next = _tourStep + 1;
    setState(() {
      _tourStep = next;
      _selectedIndex = next;
      if (next == 1) _openedPlaylist = null;
    });
  }

  Future<void> _finishTour() async {
    if (!mounted) return;
    setState(() {
      _isTourVisible = false;
      _selectedIndex = 0;
      _openedPlaylist = null;
    });
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('product_tour_completed_v2', true);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      const LibraryScreen(),
      _openedPlaylist == null
          ? PlaylistsScreen(
              onOpenPlaylist: (playlist) =>
                  setState(() => _openedPlaylist = playlist),
            )
          : PlaylistDetailScreen(
              playlist: _openedPlaylist!,
              onClose: () => setState(() => _openedPlaylist = null),
            ),
      const ShareScreen(),
      const SettingsScreen(),
    ];
    final currentPage = pages[_selectedIndex];
    final settings = ref.watch(appSettingsProvider);
    final hasCurrentSong = ref.watch(
      playerProvider.select((state) => state.currentSong != null),
    );
    if (settings.isLoaded && settings.displayName == null && !_requestedName) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _askForName());
    } else if (settings.isLoaded &&
        settings.displayName != null &&
        !_requestedTour) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _showProductTourIfNeeded());
    }
    final colorScheme = Theme.of(context).colorScheme;
    final isMobile = MediaQuery.sizeOf(context).width < 720;
    final playerBar = !hasCurrentSong
        ? null
        : _PersistentPlayerBar(
            onHide: isMobile
                ? () => setState(() => _mobilePlayerHidden = true)
                : null,
          );

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          isMobile
              ? SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      _MobileTopNavigation(
                        selectedIndex: _selectedIndex,
                        onSelected: (index) =>
                            setState(() => _selectedIndex = index),
                      ),
                      Expanded(
                        child: currentPage,
                      ),
                      if (playerBar != null)
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 280),
                          reverseDuration: const Duration(milliseconds: 220),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, animation) {
                            final slide = Tween<Offset>(
                              begin: const Offset(0, .28),
                              end: Offset.zero,
                            ).animate(animation);
                            return SizeTransition(
                              sizeFactor: animation,
                              alignment: Alignment.bottomCenter,
                              child: FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                    position: slide, child: child),
                              ),
                            );
                          },
                          child: _mobilePlayerHidden
                              ? SafeArea(
                                  key: const ValueKey('show-player-button'),
                                  top: false,
                                  child: Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(12, 0, 12, 8),
                                    child: Semantics(
                                      button: true,
                                      label: 'Mostrar reproductor',
                                      child: Material(
                                        color: Colors.transparent,
                                        borderRadius: BorderRadius.circular(12),
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          onTap: () => setState(() =>
                                              _mobilePlayerHidden = false),
                                          child: Container(
                                            width: double.infinity,
                                            height: 38,
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                color: Colors.grey.shade600,
                                              ),
                                            ),
                                            alignment: Alignment.center,
                                            child: const Icon(
                                              Icons.keyboard_arrow_up_rounded,
                                              color: Colors.white,
                                              size: 28,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              : KeyedSubtree(
                                  key: const ValueKey('mini-player'),
                                  child: playerBar,
                                ),
                        ),
                    ],
                  ),
                )
              : Row(
                  children: [
                    NavigationRail(
                      backgroundColor: Colors.transparent,
                      selectedIndex: _selectedIndex,
                      onDestinationSelected: (index) =>
                          setState(() => _selectedIndex = index),
                      labelType: NavigationRailLabelType.all,
                      selectedIconTheme:
                          const IconThemeData(color: Colors.white, size: 28),
                      unselectedIconTheme: const IconThemeData(
                          color: AppColors.textSecondary, size: 24),
                      selectedLabelTextStyle:
                          TextStyle(color: colorScheme.primary),
                      unselectedLabelTextStyle:
                          const TextStyle(color: AppColors.textSecondary),
                      indicatorColor: colorScheme.primary,
                      leading: const Padding(
                        padding: EdgeInsets.only(top: 16, bottom: 24),
                        child: Icon(Icons.graphic_eq_rounded, size: 32),
                      ),
                      destinations: const [
                        NavigationRailDestination(
                          icon: Icon(Icons.home_outlined),
                          selectedIcon: Icon(Icons.home),
                          label: Text('Inicio'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.queue_music_outlined),
                          selectedIcon: Icon(Icons.queue_music),
                          label: Text('Playlists'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.share_outlined),
                          selectedIcon: Icon(Icons.share),
                          label: Text('Compartir'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.settings_outlined),
                          selectedIcon: Icon(Icons.settings),
                          label: Text('Configuración'),
                        ),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(child: currentPage),
                          if (playerBar != null) playerBar,
                        ],
                      ),
                    ),
                  ],
                ),
          if (_isTourVisible)
            Positioned.fill(
              child: _ProductTourOverlay(
                step: _tourStep,
                isMobile: isMobile,
                onAdvance: _advanceTour,
                onFinish: _finishTour,
              ),
            ),
        ],
      ),
    );
  }
}

class _TourStep {
  const _TourStep(this.title, this.message, this.icon);

  final String title;
  final String message;
  final IconData icon;

  static const items = [
    _TourStep(
        'Aquí vive tu música',
        'Añade archivos, busca canciones y toca una para reproducirla.',
        Icons.library_music_rounded),
    _TourStep(
        'Ordena lo que escuchas',
        'Crea playlists y usa el botón + de una canción para añadirla.',
        Icons.queue_music_rounded),
    _TourStep(
        'Comparte sin cables',
        'Envía música a equipos en tu Wi-Fi o conéctalos usando un código QR.',
        Icons.share_rounded),
    _TourStep(
        'Hazlo a tu manera',
        'Cambia el tema, tu perfil, el temporizador y la salida de audio.',
        Icons.settings_rounded),
  ];
}

class _ProductTourOverlay extends StatelessWidget {
  const _ProductTourOverlay({
    required this.step,
    required this.isMobile,
    required this.onAdvance,
    required this.onFinish,
  });

  final int step;
  final bool isMobile;
  final VoidCallback onAdvance;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final safeTop = MediaQuery.paddingOf(context).top;
    final data = _TourStep.items[step];
    final target = isMobile
        ? Rect.fromLTWH(12, safeTop + 45, size.width - 24, 54)
        : Rect.fromLTWH(8, 84 + step * 56, 72, 52);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final duration =
        reducedMotion ? Duration.zero : const Duration(milliseconds: 240);
    final isLast = step == _TourStep.items.length - 1;
    final bubbleTop = isMobile
        ? (target.bottom + 42).clamp(154.0, size.height - 255.0)
        : (target.center.dy - 92).clamp(28.0, size.height - 235.0);

    return Material(
      color: Colors.transparent,
      child: Stack(children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _TourScrimPainter(
                target: target,
                color:
                    Theme.of(context).colorScheme.scrim.withValues(alpha: .76),
              ),
            ),
          ),
        ),
        AnimatedPositioned(
          duration: duration,
          curve: Curves.easeOutCubic,
          left: isMobile ? target.center.dx - 14 : target.right + 8,
          top: isMobile ? target.bottom + 7 : target.center.dy - 14,
          child: Icon(
            isMobile ? Icons.arrow_upward_rounded : Icons.arrow_back_rounded,
            color: Theme.of(context).colorScheme.primary,
            size: 30,
            shadows: const [Shadow(blurRadius: 8)],
          ),
        ),
        AnimatedPositioned(
          duration: duration,
          curve: Curves.easeOutCubic,
          left: isMobile ? 20 : target.right + 42,
          right: isMobile ? 20 : 28,
          top: bubbleTop,
          child: Semantics(
            liveRegion: true,
            label:
                'Paso ${step + 1} de ${_TourStep.items.length}: ${data.title}',
            child: _TourMessageCard(
              step: step,
              data: data,
              isLast: isLast,
              onAdvance: onAdvance,
              onFinish: onFinish,
            ),
          ),
        ),
      ]),
    );
  }
}

class _TourMessageCard extends StatelessWidget {
  const _TourMessageCard({
    required this.step,
    required this.data,
    required this.isLast,
    required this.onAdvance,
    required this.onFinish,
  });

  final int step;
  final _TourStep data;
  final bool isLast;
  final VoidCallback onAdvance;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.primary.withValues(alpha: .5)),
        boxShadow: [
          BoxShadow(
            color: scheme.scrim.withValues(alpha: .32),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 14, 12),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                      color: scheme.primaryContainer, shape: BoxShape.circle),
                  child: Icon(data.icon, color: scheme.primary, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(data.title,
                        style: Theme.of(context).textTheme.titleMedium)),
                Text('${step + 1}/4',
                    style: Theme.of(context).textTheme.bodySmall),
              ]),
              const SizedBox(height: 12),
              Text(data.message, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 14),
              Row(children: [
                TextButton(onPressed: onFinish, child: const Text('Omitir')),
                const Spacer(),
                FilledButton(
                  onPressed: onAdvance,
                  child: Text(isLast ? 'Empezar' : 'Siguiente'),
                ),
              ]),
            ]),
      ),
    );
  }
}

class _TourScrimPainter extends CustomPainter {
  const _TourScrimPainter({required this.target, required this.color});

  final Rect target;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawRect(Offset.zero & size, paint);
    canvas.drawRRect(
        RRect.fromRectAndRadius(target.inflate(5), const Radius.circular(16)),
        Paint()..blendMode = BlendMode.clear);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TourScrimPainter oldDelegate) =>
      oldDelegate.target != target || oldDelegate.color != color;
}

/// Solo este widget escucha el avance de reproducción. Así la pantalla que
/// está abierta no se reconstruye varias veces por segundo.
class _PersistentPlayerBar extends ConsumerWidget {
  const _PersistentPlayerBar({this.onHide});

  final VoidCallback? onHide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerProvider);
    return NowPlayingBar(
      state: state,
      onToggle: () => ref.read(playerProvider.notifier).toggle(),
      onPrevious: () => ref.read(playerProvider.notifier).previous(),
      onNext: () => ref.read(playerProvider.notifier).next(),
      onToggleShuffle: () => ref.read(playerProvider.notifier).toggleShuffle(),
      onToggleRepeat: () => ref.read(playerProvider.notifier).toggleRepeat(),
      onShowLyrics: () => showLyricsSheet(context),
      onSeek: (position) => ref.read(playerProvider.notifier).seek(position),
      onSetVolume: (volume) =>
          ref.read(playerProvider.notifier).setVolume(volume),
      onShowQueue: () => showPlayerQueue(context),
      onHide: onHide,
    );
  }
}

class _MobileTopNavigation extends StatelessWidget {
  const _MobileTopNavigation({
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    const destinations = [
      (label: 'Inicio', icon: Icons.home_rounded),
      (label: 'Playlists', icon: Icons.queue_music_rounded),
      (label: 'Compartir', icon: Icons.share_rounded),
      (label: 'Ajustes', icon: Icons.settings_rounded),
    ];
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.graphic_eq_rounded,
                  color: colorScheme.primary, size: 30),
              const SizedBox(width: 8),
              Text('MuShare', style: Theme.of(context).textTheme.titleLarge),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: List.generate(destinations.length, (index) {
                final destination = destinations[index];
                final selected = index == selectedIndex;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    selected: selected,
                    showCheckmark: false,
                    avatar: Icon(
                      destination.icon,
                      size: 18,
                      color: selected ? Colors.white : AppColors.textSecondary,
                    ),
                    label: Text(destination.label),
                    selectedColor: colorScheme.primary,
                    labelStyle: TextStyle(
                      color: selected ? Colors.white : AppColors.textSecondary,
                    ),
                    onSelected: (_) => onSelected(index),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
}

class SharePlaceholderView extends StatelessWidget {
  const SharePlaceholderView({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.share_rounded, size: 72),
        SizedBox(height: 16),
        Text('Compartir música'),
        SizedBox(height: 8),
        Text('Próximamente podrás compartir canciones en tu red local.'),
      ]),
    );
  }
}
