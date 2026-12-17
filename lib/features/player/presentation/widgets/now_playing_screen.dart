import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:palette_generator/palette_generator.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/settings/app_settings.dart';
import '../../../library/data/services/artwork_search_service.dart';
import '../../../library/domain/entities/song.dart';
import '../../../library/presentation/providers/library_provider.dart';
import '../providers/player_provider.dart';

const nowPlayingArtworkHeroTag = 'now-playing-artwork';

class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  Color _dominant = AppColors.primaryMuted;
  Color _vibrant = AppColors.primary;
  Color _darkVibrant = AppColors.background;
  String? _palettePath;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(playerProvider);
    final song = state.currentSong;
    if (song == null) return const SizedBox.shrink();
    if (_palettePath != song.artworkPath) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadPalette(song));
    }

    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;
    final artworkSize = isLandscape
        ? (size.height - 112).clamp(140.0, 250.0).toDouble()
        : (size.width - 48).clamp(220.0, 430.0).toDouble();
    final contentPadding = isLandscape
        ? const EdgeInsets.fromLTRB(24, 4, 24, 16)
        : const EdgeInsets.fromLTRB(24, 18, 24, 28);
    final max = state.duration.inMilliseconds > 0
        ? state.duration.inMilliseconds.toDouble()
        : 1.0;
    final value =
        state.position.inMilliseconds.clamp(0, max.toInt()).toDouble();
    final notifier = ref.read(playerProvider.notifier);
    final backgroundPath = ref.watch(
        appSettingsProvider.select((settings) => settings.backgroundImagePath));
    final backgroundFile = backgroundPath == null ? null : File(backgroundPath);
    final hasBackground = backgroundFile != null && backgroundFile.existsSync();

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (hasBackground)
            Image.file(backgroundFile,
                fit: BoxFit.cover, filterQuality: FilterQuality.low),
          if (hasBackground) const ColoredBox(color: Color(0x990B0B0F)),
          AnimatedContainer(
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeInOut,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  _darkVibrant.withValues(alpha: hasBackground ? .72 : 1),
                  Color.lerp(_darkVibrant, _dominant, .55)!
                      .withValues(alpha: hasBackground ? .72 : 1)
                ],
              ),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Minimizar',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                        const Expanded(
                          child: Text('REPRODUCIENDO AHORA',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.5)),
                        ),
                        IconButton(
                          tooltip: 'Ecualizador',
                          onPressed: () => _showEqualizer(context),
                          icon: const Icon(Icons.equalizer_rounded),
                        ),
                        IconButton(
                          tooltip: state.sleepTimerRemaining == null
                              ? 'Temporizador para dormir'
                              : 'Temporizador activo: ${_formatDuration(state.sleepTimerRemaining!)}',
                          onPressed: () => _showSleepTimer(context),
                          icon: Icon(Icons.bedtime_rounded,
                              color: state.sleepTimerRemaining == null
                                  ? null
                                  : _vibrant),
                        ),
                        IconButton(
                          tooltip: 'Editar canción',
                          onPressed: () => _showSongEditor(song),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      padding: contentPadding,
                      child: Column(
                        children: [
                          Hero(
                            tag: nowPlayingArtworkHeroTag,
                            child: ArtworkImage(
                                song: song, size: artworkSize, radius: 24),
                          ),
                          SizedBox(height: isLandscape ? 12 : 28),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(song.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    Theme.of(context).textTheme.headlineMedium),
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(song.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyLarge),
                          ),
                          SizedBox(height: isLandscape ? 8 : 22),
                          Slider(
                            value: value,
                            max: max,
                            activeColor: _vibrant,
                            onChanged: (milliseconds) => notifier.seek(
                                Duration(milliseconds: milliseconds.round())),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(_formatDuration(state.position)),
                              Text(_formatDuration(state.duration)),
                            ],
                          ),
                          SizedBox(height: isLandscape ? 4 : 18),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              IconButton(
                                tooltip: state.isShuffleEnabled
                                    ? 'Desactivar aleatorio'
                                    : 'Activar aleatorio',
                                onPressed: notifier.toggleShuffle,
                                icon: Icon(Icons.shuffle_rounded,
                                    color: state.isShuffleEnabled
                                        ? _vibrant
                                        : null),
                              ),
                              IconButton(
                                tooltip: 'Anterior',
                                onPressed: state.canGoPrevious
                                    ? notifier.previous
                                    : null,
                                icon: const Icon(Icons.skip_previous_rounded,
                                    size: 34),
                              ),
                              _LargePlayButton(
                                  isPlaying: state.isPlaying,
                                  onPressed: notifier.toggle,
                                  color: _vibrant),
                              IconButton(
                                tooltip: 'Siguiente',
                                onPressed:
                                    state.canGoNext ? notifier.next : null,
                                icon: const Icon(Icons.skip_next_rounded,
                                    size: 34),
                              ),
                              IconButton(
                                tooltip: 'Repetir',
                                onPressed: notifier.toggleRepeat,
                                icon: Icon(
                                  state.repeatMode == PlaybackRepeatMode.one
                                      ? Icons.repeat_one_rounded
                                      : Icons.repeat_rounded,
                                  color:
                                      state.repeatMode == PlaybackRepeatMode.off
                                          ? null
                                          : _vibrant,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: isLandscape ? 12 : 30),
                          const Divider(),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.queue_music_rounded, size: 20),
                                const SizedBox(width: 8),
                                Text('Cola de reproducción',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                              ],
                            ),
                          ),
                          if (state.queue.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(bottom: 20),
                              child: Text('La cola está vacía'),
                            )
                          else
                            ...state.queue.asMap().entries.map((entry) {
                              final index = entry.key;
                              final queueSong = entry.value;
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: ArtworkImage(
                                    song: queueSong, size: 48, radius: 8),
                                title: Text(queueSong.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                                subtitle: Text(queueSong.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                                selected: index == state.queueIndex,
                                onTap: () => notifier.playQueueItem(index),
                              );
                            }),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showEqualizer(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => _EqualizerSheet(
        bands: ref.read(playerProvider).equalizerBands,
        onChanged: (index, gain) =>
            ref.read(playerProvider.notifier).setEqualizerBand(index, gain),
        onReset: () => ref.read(playerProvider.notifier).resetEqualizer(),
        onPreset: (name) =>
            ref.read(playerProvider.notifier).applyEqualizerPreset(name),
      ),
    );
  }

  Future<void> _showSleepTimer(BuildContext context) async {
    final remaining = ref.read(playerProvider).sleepTimerRemaining;
    final minutes = await showModalBottomSheet<int?>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Icon(Icons.bedtime_rounded,
                  color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 10),
              Text('Temporizador para dormir',
                  style: Theme.of(context).textTheme.titleLarge),
            ]),
            const SizedBox(height: 8),
            Text(remaining == null
                ? 'La música se pausará al terminar el tiempo.'
                : 'Activo · faltan ${_formatDuration(remaining)}'),
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final value in [15, 30, 45, 60])
                ChoiceChip(
                    label: Text('$value min'),
                    selected: false,
                    onSelected: (_) => Navigator.pop(sheetContext, value)),
            ]),
            const SizedBox(height: 12),
            if (remaining != null)
              TextButton.icon(
                onPressed: () => Navigator.pop(sheetContext, 0),
                icon: const Icon(Icons.timer_off_outlined),
                label: const Text('Desactivar temporizador'),
              ),
          ]),
        ),
      ),
    );
    if (minutes != null) {
      ref.read(playerProvider.notifier).setSleepTimer(
          minutes == 0 ? null : Duration(minutes: minutes));
    }
  }

  Future<void> _showSongEditor(SongEntity song) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EditSongSheet(song: song),
    );
  }

  void _loadPalette(SongEntity song) {
    final path = song.artworkPath;
    if (path == null || path == _palettePath || !File(path).existsSync()) {
      return;
    }
    _palettePath = path;
    Future<void>(() async {
      try {
        final palette = await PaletteGenerator.fromImageProvider(
          ResizeImage(FileImage(File(path)), width: 96, height: 96),
          maximumColorCount: 16,
        );
        if (!mounted || _palettePath != path) return;
        setState(() {
          _dominant = palette.dominantColor?.color ?? AppColors.primaryMuted;
          _vibrant = palette.vibrantColor?.color ?? AppColors.primary;
          _darkVibrant =
              palette.darkVibrantColor?.color ?? AppColors.background;
        });
      } catch (_) {
        // Una portada dañada nunca debe cerrar el reproductor.
      }
    });
  }
}

class _EditSongSheet extends ConsumerStatefulWidget {
  const _EditSongSheet({required this.song});

  final SongEntity song;

  @override
  ConsumerState<_EditSongSheet> createState() => _EditSongSheetState();
}

class _EditSongSheetState extends ConsumerState<_EditSongSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;
  String? _artworkPath;
  bool _saving = false;
  bool _searchingArtwork = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.song.title);
    _artistController = TextEditingController(text: widget.song.artist);
    _artworkPath = widget.song.artworkPath;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _artistController.dispose();
    super.dispose();
  }

  Future<void> _pickArtwork() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      dialogTitle: 'Selecciona una portada',
    );
    final sourcePath = result?.files.single.path;
    if (sourcePath == null || !mounted) return;
    try {
      final folder = Directory(
          p.join((await getApplicationDocumentsDirectory()).path, 'artwork'));
      await folder.create(recursive: true);
      final extension = p.extension(sourcePath).isEmpty
          ? '.jpg'
          : p.extension(sourcePath).toLowerCase();
      final destination = File(p.join(folder.path,
          '${widget.song.id ?? widget.song.filePath.hashCode}_${DateTime.now().millisecondsSinceEpoch}$extension'));
      await File(sourcePath).copy(destination.path);
      if (mounted) setState(() => _artworkPath = destination.path);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No se pudo guardar la portada')));
      }
    }
  }

  Future<void> _chooseArtwork() async {
    final choice = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.auto_awesome_rounded),
            title: const Text('Búsqueda inteligente'),
            subtitle: const Text('Busca portadas según el nombre de la canción'),
            onTap: () => Navigator.pop(sheetContext, true),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Elegir desde el dispositivo'),
            onTap: () => Navigator.pop(sheetContext, false),
          ),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice) {
      await _searchArtwork();
    } else {
      await _pickArtwork();
    }
  }

  Future<void> _searchArtwork() async {
    if (_searchingArtwork) return;
    setState(() => _searchingArtwork = true);
    try {
      final querySong = widget.song.copyWith(title: _titleController.text.trim());
      final results = await const ArtworkSearchService().search(querySong);
      if (!mounted) return;
      if (results.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No se encontraron portadas')));
        return;
      }
      final selected = await showModalBottomSheet<ArtworkSuggestion>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: SizedBox(
            height: 440,
            child: Column(children: [
              const ListTile(
                leading: Icon(Icons.auto_awesome_rounded),
                title: Text('Elige una portada'),
                subtitle: Text('Revisa antes de aplicarla'),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  itemCount: results.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, index) {
                    final item = results[index];
                    return ListTile(
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                      tileColor: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(item.imageUrl.toString(),
                            width: 52, height: 52, fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const SizedBox(
                                width: 52,
                                height: 52,
                                child: Icon(Icons.broken_image_outlined))),
                      ),
                      title: Text(item.album, maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      subtitle: Text('${item.artist} · ${item.source}',
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () => Navigator.pop(sheetContext, item),
                    );
                  },
                ),
              ),
            ]),
          ),
        ),
      );
      if (selected == null || !mounted) return;
      final response = await http.get(selected.imageUrl)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw Exception('Imagen no disponible');
      final folder = Directory(
          p.join((await getApplicationDocumentsDirectory()).path, 'artwork'));
      await folder.create(recursive: true);
      final destination = File(p.join(folder.path,
          '${widget.song.id ?? widget.song.filePath.hashCode}_${DateTime.now().millisecondsSinceEpoch}.jpg'));
      await destination.writeAsBytes(response.bodyBytes);
      if (mounted) setState(() => _artworkPath = destination.path);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No se pudo obtener la portada')));
      }
    } finally {
      if (mounted) setState(() => _searchingArtwork = false);
    }
  }

  Future<void> _save() async {
    final title = _titleController.text.trim();
    final artist = _artistController.text.trim();
    if (title.isEmpty || artist.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      final id = widget.song.id;
      if (id != null) {
        final repository = ref.read(libraryRepositoryProvider);
        await repository.updateSongMetadata(id, title, artist);
        if (_artworkPath != null && _artworkPath != widget.song.artworkPath) {
          await repository.updateSongArtwork(id, _artworkPath!);
        }
      }
      final updated = widget.song.copyWith(
        title: title,
        artist: artist,
        artworkPath: _artworkPath,
      );
      ref.read(playerProvider.notifier).updateCurrentSongMetadata(updated);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No se pudo guardar la canción')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final artwork = _artworkPath;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            20, 4, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(
                  child: Text('Editar canción',
                      style: Theme.of(context).textTheme.titleLarge)),
              IconButton(
                  tooltip: 'Cerrar',
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded)),
            ]),
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: _saving || _searchingArtwork ? null : _chooseArtwork,
              child: Row(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: artwork != null && File(artwork).existsSync()
                      ? Image.file(File(artwork), width: 72, height: 72,
                          fit: BoxFit.cover)
                      : Container(
                          width: 72,
                          height: 72,
                          color: scheme.primaryContainer,
                          child: Icon(Icons.add_photo_alternate_outlined,
                              color: scheme.primary)),
                ),
                const SizedBox(width: 14),
                const Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text('Cambiar portada'),
                      SizedBox(height: 3),
                      Text('Búscala en línea o elige una imagen local',
                          style: TextStyle(fontSize: 12)),
                    ])),
                const Icon(Icons.chevron_right_rounded),
              ]),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _titleController,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                  labelText: 'Nombre de la canción',
                  prefixIcon: Icon(Icons.music_note_rounded)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _artistController,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Autor o artista',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(width: 18, height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_outlined),
                label: const Text('Guardar cambios'),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _EqualizerSheet extends StatefulWidget {
  const _EqualizerSheet({
    required this.bands,
    required this.onChanged,
    required this.onReset,
    required this.onPreset,
  });

  final List<double> bands;
  final Future<void> Function(int index, double gain) onChanged;
  final Future<void> Function() onReset;
  final Future<void> Function(String name) onPreset;

  @override
  State<_EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends State<_EqualizerSheet> {
  late List<double> _bands;
  String _selectedPreset = 'Personalizado';

  @override
  void initState() {
    super.initState();
    _bands = List<double>.of(widget.bands);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.equalizer_rounded, color: colorScheme.primary),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('Ecualizador',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                ),
                TextButton.icon(
                  onPressed: () async {
                    await widget.onReset();
                    if (mounted) {
                      setState(() {
                        _selectedPreset = 'Plano';
                        _bands = List<double>.filled(
                            equalizerBandFrequencies.length, 0);
                      });
                    }
                  },
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('Plano'),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _presetChip('Personalizado', Icons.tune_rounded),
                  _presetChip('Pop', Icons.mic_external_on_rounded),
                  _presetChip('Rock', Icons.electric_bolt_rounded),
                  _presetChip('Jazz', Icons.piano_rounded),
                  _presetChip('Clásica', Icons.music_note_rounded),
                  _presetChip('Bass Boost', Icons.graphic_eq_rounded),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 190,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children:
                    List.generate(equalizerBandFrequencies.length, (index) {
                  final frequency = equalizerBandFrequencies[index];
                  final label = frequency >= 1000
                      ? '${(frequency / 1000).toStringAsFixed(frequency % 1000 == 0 ? 0 : 1)}k'
                      : '$frequency';
                  return Column(
                    children: [
                      Text('${_bands[index].toStringAsFixed(1)} dB',
                          style: Theme.of(context).textTheme.labelSmall),
                      Expanded(
                        child: RotatedBox(
                          quarterTurns: 3,
                          child: Slider(
                            min: -12,
                            max: 12,
                            divisions: 48,
                            value: _bands[index],
                            activeColor: colorScheme.primary,
                            onChanged: (value) {
                              setState(() {
                                _bands[index] = value;
                                _selectedPreset = 'Personalizado';
                              });
                              widget.onChanged(index, value);
                            },
                          ),
                        ),
                      ),
                      Text('$label Hz',
                          style: Theme.of(context).textTheme.labelSmall),
                    ],
                  );
                }),
              ),
            ),
            const SizedBox(height: 4),
            Text('Ajuste de -12 dB a +12 dB',
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _presetChip(String name, IconData icon) {
    final selected = _selectedPreset == name;
    return AnimatedScale(
      scale: selected ? 1 : .96,
      duration: const Duration(milliseconds: 180),
      child: ChoiceChip(
        selected: selected,
        avatar: Icon(icon, size: 17),
        label: Text(name),
        onSelected: (_) async {
          if (name == 'Personalizado') {
            setState(() => _selectedPreset = name);
            return;
          }
          final preset = equalizerPresets[name]!;
          setState(() {
            _selectedPreset = name;
            _bands = List<double>.of(preset);
          });
          await widget.onPreset(name);
        },
      ),
    );
  }
}

class ArtworkImage extends StatelessWidget {
  const ArtworkImage(
      {required this.song, required this.size, this.radius = 12, super.key});

  final SongEntity song;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final path = song.artworkPath;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: path != null && File(path).existsSync()
          ? Image.file(
              File(path),
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth:
                  (size * MediaQuery.devicePixelRatioOf(context)).round(),
              cacheHeight:
                  (size * MediaQuery.devicePixelRatioOf(context)).round(),
              filterQuality: FilterQuality.low,
            )
          : Container(
              width: size,
              height: size,
              decoration:
                  BoxDecoration(gradient: AppTheme.primaryGradient(context)),
              child: Icon(Icons.music_note_rounded,
                  size: size * .22, color: Colors.white),
            ),
    );
  }
}

class _LargePlayButton extends StatelessWidget {
  const _LargePlayButton({
    required this.isPlaying,
    required this.onPressed,
    this.color,
  });
  final bool isPlaying;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final background = color;
    final foreground = background == null
        ? null
        : ThemeData.estimateBrightnessForColor(background) == Brightness.dark
            ? Colors.white
            : Colors.black;
    return IconButton.filled(
      tooltip: isPlaying ? 'Pausar' : 'Reproducir',
      onPressed: onPressed,
      style: background == null
          ? null
          : IconButton.styleFrom(
              backgroundColor: background,
              foregroundColor: foreground,
            ),
      iconSize: 38,
      padding: const EdgeInsets.all(14),
      icon: Icon(isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
    );
  }
}

String _formatDuration(Duration duration) {
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

Future<void> showNowPlaying(BuildContext context) => Navigator.of(context).push(
      PageRouteBuilder<void>(
        pageBuilder: (_, __, ___) => const NowPlayingScreen(),
        transitionsBuilder: (_, animation, __, child) => FadeTransition(
          opacity: animation,
          child: child,
        ),
      ),
    );

Future<void> showPlayerQueue(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _NowPlayingQueueSheet(),
    );

class _NowPlayingQueueSheet extends ConsumerWidget {
  const _NowPlayingQueueSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerProvider);
    return SafeArea(
      child: SizedBox(
        height: 420,
        child: state.queue.isEmpty
            ? const Center(child: Text('No hay canciones en la cola.'))
            : ListView.builder(
                itemCount: state.queue.length,
                itemBuilder: (context, index) {
                  final song = state.queue[index];
                  return ListTile(
                    leading: ArtworkImage(song: song, size: 44, radius: 8),
                    title: Text(song.title,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(song.artist),
                    selected: index == state.queueIndex,
                    onTap: () {
                      ref.read(playerProvider.notifier).playQueueItem(index);
                      Navigator.pop(context);
                    },
                  );
                },
              ),
      ),
    );
  }
}

class NowPlayingSidebar extends StatelessWidget {
  const NowPlayingSidebar({
    required this.state,
    required this.onToggle,
    required this.onPrevious,
    required this.onNext,
    required this.onToggleShuffle,
    required this.onToggleRepeat,
    super.key,
  });

  final PlayerState state;
  final VoidCallback onToggle;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToggleShuffle;
  final VoidCallback onToggleRepeat;

  @override
  Widget build(BuildContext context) {
    final song = state.currentSong;
    if (song == null) return const SizedBox.shrink();
    final notifier =
        ProviderScope.containerOf(context).read(playerProvider.notifier);
    final durationMs = state.duration.inMilliseconds;
    final max = durationMs > 0 ? durationMs.toDouble() : 1.0;
    final value =
        state.position.inMilliseconds.clamp(0, max.toInt()).toDouble();

    return ColoredBox(
      color: AppColors.surface,
      child: SafeArea(
        left: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('REPRODUCIENDO AHORA',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2)),
              const SizedBox(height: 16),
              Center(
                  child: Hero(
                      tag: nowPlayingArtworkHeroTag,
                      child: ArtworkImage(song: song, size: 220, radius: 16))),
              const SizedBox(height: 16),
              Text(song.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium),
              Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 8),
              Slider(
                  value: value,
                  max: max,
                  onChanged: (value) =>
                      notifier.seek(Duration(milliseconds: value.round()))),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(_formatDuration(state.position)),
                Text(_formatDuration(state.duration)),
              ]),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(
                    onPressed: state.canGoPrevious ? onPrevious : null,
                    icon: const Icon(Icons.skip_previous_rounded, size: 30)),
                _LargePlayButton(
                    isPlaying: state.isPlaying, onPressed: onToggle),
                IconButton(
                    onPressed: state.canGoNext ? onNext : null,
                    icon: const Icon(Icons.skip_next_rounded, size: 30)),
              ]),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                IconButton(
                    onPressed: onToggleShuffle,
                    icon: Icon(Icons.shuffle_rounded,
                        color: state.isShuffleEnabled
                            ? Theme.of(context).colorScheme.primary
                            : null)),
                IconButton(
                    onPressed: onToggleRepeat,
                    icon: Icon(
                        state.repeatMode == PlaybackRepeatMode.one
                            ? Icons.repeat_one_rounded
                            : Icons.repeat_rounded,
                        color: state.repeatMode == PlaybackRepeatMode.off
                            ? null
                            : Theme.of(context).colorScheme.primary)),
                IconButton(
                    onPressed: () => showPlayerQueue(context),
                    icon: const Icon(Icons.queue_music_rounded)),
              ]),
              const Divider(height: 24),
              Row(children: [
                const Icon(Icons.queue_music_rounded, size: 18),
                const SizedBox(width: 8),
                Text('Siguiente',
                    style: Theme.of(context).textTheme.titleSmall),
              ]),
              const SizedBox(height: 8),
              Expanded(
                  child: state.queue.isEmpty
                      ? const Center(child: Text('La cola está vacía'))
                      : ListView.builder(
                          itemCount: state.queue.length,
                          itemBuilder: (context, index) {
                            final queueSong = state.queue[index];
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: ArtworkImage(
                                  song: queueSong, size: 42, radius: 6),
                              title: Text(queueSong.title,
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(queueSong.artist,
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                              selected: index == state.queueIndex,
                              onTap: () => notifier.playQueueItem(index),
                            );
                          },
                        )),
            ],
          ),
        ),
      ),
    );
  }
}
