import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/database/database_provider.dart';
import '../../../library/data/datasources/audio_scanner.dart';
import '../../../library/domain/entities/song.dart';
import '../../../../core/database/app_database.dart';
import '../../data/lyrics_service.dart';
import '../../domain/entities/lyrics.dart';
import '../services/system_media_service.dart';

enum PlaybackRepeatMode { off, one, all }

const equalizerBandFrequencies = [60, 230, 910, 3600, 14000];
const defaultEqualizerBands = [0.0, 0.0, 0.0, 0.0, 0.0];

const equalizerPresets = <String, List<double>>{
  'Plano': defaultEqualizerBands,
  'Pop': [-1.0, 2.0, 3.0, 2.0, -1.0],
  'Rock': [4.0, 2.0, -1.0, 2.5, 4.0],
  'Jazz': [3.0, 1.0, -1.0, 1.5, 3.0],
  'Clásica': [3.0, 1.0, -1.0, 2.0, 3.0],
  'Bass Boost': [6.0, 4.0, 1.0, 0.0, 0.0],
};

class PlayerState {
  const PlayerState(
      {this.currentSong,
      this.isPlaying = false,
      this.position = Duration.zero,
      this.duration = Duration.zero,
      this.canGoPrevious = false,
      this.canGoNext = false,
      this.isShuffleEnabled = false,
      this.repeatMode = PlaybackRepeatMode.off,
      this.lyrics,
      this.lyricsLoading = false,
      this.lyricsError,
      this.volume = 100,
      this.equalizerBands = defaultEqualizerBands,
      this.queue = const [],
      this.queueIndex = -1,
      this.sleepTimerRemaining,
      this.error});
  final SongEntity? currentSong;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final bool canGoPrevious;
  final bool canGoNext;
  final bool isShuffleEnabled;
  final PlaybackRepeatMode repeatMode;
  final Lyrics? lyrics;
  final bool lyricsLoading;
  final String? lyricsError;
  final double volume;
  final List<double> equalizerBands;
  final List<SongEntity> queue;
  final int queueIndex;
  final Duration? sleepTimerRemaining;
  final String? error;

  PlayerState copyWith(
          {SongEntity? currentSong,
          bool? isPlaying,
          Duration? position,
          Duration? duration,
          bool? canGoPrevious,
          bool? canGoNext,
          bool? isShuffleEnabled,
          PlaybackRepeatMode? repeatMode,
          Lyrics? lyrics,
          bool? lyricsLoading,
          String? lyricsError,
          double? volume,
          List<double>? equalizerBands,
          List<SongEntity>? queue,
          int? queueIndex,
          Duration? sleepTimerRemaining,
          String? error,
          bool clearError = false,
          bool clearSleepTimer = false}) =>
      PlayerState(
        currentSong: currentSong ?? this.currentSong,
        isPlaying: isPlaying ?? this.isPlaying,
        position: position ?? this.position,
        duration: duration ?? this.duration,
        canGoPrevious: canGoPrevious ?? this.canGoPrevious,
        canGoNext: canGoNext ?? this.canGoNext,
        isShuffleEnabled: isShuffleEnabled ?? this.isShuffleEnabled,
        repeatMode: repeatMode ?? this.repeatMode,
        lyrics: lyrics ?? this.lyrics,
        lyricsLoading: lyricsLoading ?? this.lyricsLoading,
        lyricsError: lyricsError ?? this.lyricsError,
        volume: volume ?? this.volume,
        equalizerBands: equalizerBands ?? this.equalizerBands,
        queue: queue ?? this.queue,
        queueIndex: queueIndex ?? this.queueIndex,
        sleepTimerRemaining: clearSleepTimer
            ? null
            : (sleepTimerRemaining ?? this.sleepTimerRemaining),
        error: clearError ? null : error ?? this.error,
      );
}

class PlayerNotifier extends StateNotifier<PlayerState> {
  PlayerNotifier(AppDatabase database)
      : _database = database,
        _lyricsService = LyricsService(database),
        super(const PlayerState()) {
    SystemMediaService.bind(
      onToggle: toggle,
      onNext: next,
      onPrevious: previous,
    );
    unawaited(_restoreLastSession());
  }

  Player? _player;
  final AppDatabase _database;
  final LyricsService _lyricsService;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  DateTime _lastSystemMediaSyncAt = DateTime.fromMillisecondsSinceEpoch(0);
  Player _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    MediaKit.ensureInitialized();
    final player = Player();
    _player = player;
    _subscriptions.addAll([
      player.stream.playing.listen((value) {
        state = state.copyWith(isPlaying: value);
        _syncSystemMedia();
        unawaited(_saveLastSession());
      }),
      player.stream.position.listen((value) {
        state = state.copyWith(position: value);
        _syncSystemMedia(throttlePosition: true);
        if (DateTime.now().difference(_lastSavedAt).inSeconds >= 2) {
          _lastSavedAt = DateTime.now();
          unawaited(_saveLastSession());
        }
      }),
      player.stream.duration
          .listen((value) => state = state.copyWith(duration: value)),
      player.stream.volume
          .listen((value) => state = state.copyWith(volume: value)),
      player.stream.error.listen(
        (error) => state = state.copyWith(error: error.toString()),
      ),
      player.stream.completed.listen((completed) {
        if (completed) unawaited(_playAutomaticNext());
      }),
    ]);
    return player;
  }

  /// Actualiza la canción visible sin cortar la reproducción actual.
  void updateCurrentSongMetadata(SongEntity song) {
    bool matches(SongEntity value) => value.filePath == song.filePath;
    _queue = _queue.map((value) => matches(value) ? song : value).toList();
    _sourceQueue =
        _sourceQueue.map((value) => matches(value) ? song : value).toList();
    for (var index = 0; index < _history.length; index++) {
      if (matches(_history[index])) _history[index] = song;
    }
    state = state.copyWith(
      currentSong: song,
      queue: _queue,
      queueIndex: _queueIndex,
    );
    _syncSystemMedia();
    unawaited(_saveLastSession());
  }

  void _syncSystemMedia({bool throttlePosition = false}) {
    final now = DateTime.now();
    if (throttlePosition &&
        now.difference(_lastSystemMediaSyncAt) <
            const Duration(milliseconds: 750)) {
      return;
    }
    _lastSystemMediaSyncAt = now;
    SystemMediaService.update(
      song: state.currentSong,
      isPlaying: state.isPlaying,
      position: state.position,
    );
  }

  Future<void> _saveLastSession() async {
    final song = state.currentSong;
    if (song == null) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('last_song_path', song.filePath);
    await preferences.setString('last_song_title', song.title);
    await preferences.setString('last_song_artist', song.artist);
    await preferences.setString('last_song_album', song.album);
    await preferences.setInt('last_song_duration', song.durationMs);
    await preferences.setInt(
        'last_song_position', state.position.inMilliseconds);
    await preferences.setBool('playback_shuffle', state.isShuffleEnabled);
    await preferences.setString(
      'equalizer_bands',
      jsonEncode(state.equalizerBands),
    );
    await preferences.setString(
      'playback_queue',
      jsonEncode(state.queue.map(_songToJson).toList()),
    );
    await preferences.setInt('playback_queue_index', state.queueIndex);
    if (song.artworkPath != null) {
      await preferences.setString('last_song_artwork', song.artworkPath!);
    } else {
      await preferences.remove('last_song_artwork');
    }
  }

  Future<void> _restoreLastSession() async {
    final preferences = await SharedPreferences.getInstance();
    final filePath = preferences.getString('last_song_path');
    if (filePath == null || !File(filePath).existsSync()) return;
    final durationMs = preferences.getInt('last_song_duration') ?? 0;
    final positionMs = preferences.getInt('last_song_position') ?? 0;
    final song = SongEntity(
      filePath: filePath,
      title: preferences.getString('last_song_title') ?? 'Canción',
      artist: preferences.getString('last_song_artist') ?? 'Desconocido',
      album: preferences.getString('last_song_album') ?? 'Desconocido',
      durationMs: durationMs,
      artworkPath: preferences.getString('last_song_artwork'),
    );
    final restoredQueue =
        _restoreQueue(preferences.getString('playback_queue'));
    final equalizerBands = _restoreEqualizerBands(
      preferences.getString('equalizer_bands'),
    );
    _sourceQueue = restoredQueue.isEmpty ? [song] : restoredQueue;
    _queue = _sourceQueue;
    final savedQueueIndex = preferences.getInt('playback_queue_index') ?? 0;
    _queueIndex = savedQueueIndex.clamp(0, _queue.length - 1);
    final queueSong = _queue[_queueIndex];
    _history
      ..clear()
      ..addAll(_queue.take(_queueIndex + 1));
    _historyIndex = _history.length - 1;
    state = state.copyWith(
      currentSong: queueSong,
      position: Duration(milliseconds: positionMs.clamp(0, durationMs).toInt()),
      duration: Duration(milliseconds: durationMs),
      isShuffleEnabled: preferences.getBool('playback_shuffle') ?? false,
      canGoPrevious: _canGoPrevious(),
      canGoNext: _canGoNext(),
      queue: _queue,
      queueIndex: _queueIndex,
      equalizerBands: equalizerBands,
    );
    unawaited(_loadLyrics(queueSong));
    _syncSystemMedia();
  }

  Map<String, dynamic> _songToJson(SongEntity song) => {
        'id': song.id,
        'filePath': song.filePath,
        'title': song.title,
        'artist': song.artist,
        'album': song.album,
        'durationMs': song.durationMs,
        'artworkPath': song.artworkPath,
        'fileSizeBytes': song.fileSizeBytes,
        'format': song.format,
        'dateAdded': song.dateAdded?.toIso8601String(),
        'playCount': song.playCount,
        'isHidden': song.isHidden,
      };

  List<SongEntity> _restoreQueue(String? encodedQueue) {
    if (encodedQueue == null) return const [];
    try {
      final decoded = jsonDecode(encodedQueue) as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map((json) => SongEntity(
                id: json['id'] as int?,
                filePath: json['filePath'] as String,
                title: json['title'] as String,
                artist: json['artist'] as String? ?? 'Desconocido',
                album: json['album'] as String? ?? 'Desconocido',
                durationMs: json['durationMs'] as int? ?? 0,
                artworkPath: json['artworkPath'] as String?,
                fileSizeBytes: json['fileSizeBytes'] as int?,
                format: json['format'] as String?,
                dateAdded: json['dateAdded'] == null
                    ? null
                    : DateTime.tryParse(json['dateAdded'] as String),
                playCount: json['playCount'] as int? ?? 0,
                isHidden: json['isHidden'] as bool? ?? false,
              ))
          .where((song) => File(song.filePath).existsSync())
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  List<SongEntity> _queue = const [];
  List<SongEntity> _sourceQueue = const [];
  int _queueIndex = -1;
  final List<SongEntity> _history = [];
  int _historyIndex = -1;
  final Random _random = Random();
  Timer? _sleepTimer;
  DateTime? _sleepDeadline;
  DateTime _lastSavedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _isTransitioning = false;
  int _equalizerRevision = 0;
  Timer? _equalizerApplyTimer;

  List<double> _restoreEqualizerBands(String? encoded) {
    if (encoded == null) return defaultEqualizerBands;
    try {
      final values = (jsonDecode(encoded) as List<dynamic>)
          .map((value) => (value as num).toDouble())
          .toList();
      if (values.length != equalizerBandFrequencies.length) {
        return defaultEqualizerBands;
      }
      return values.map((value) => value.clamp(-12.0, 12.0)).toList();
    } catch (_) {
      return defaultEqualizerBands;
    }
  }

  Future<void> setEqualizerBand(int index, double gain) async {
    if (index < 0 || index >= equalizerBandFrequencies.length) return;
    final bands = List<double>.of(state.equalizerBands);
    bands[index] = gain.clamp(-12.0, 12.0);
    await setEqualizerBands(bands);
  }

  Future<void> setEqualizerBands(List<double> bands) async {
    if (bands.length != equalizerBandFrequencies.length) return;
    final normalized = bands
        .map((gain) => gain.clamp(-12.0, 12.0).toDouble())
        .toList(growable: false);
    state = state.copyWith(equalizerBands: List.unmodifiable(normalized));
    final revision = ++_equalizerRevision;
    _equalizerApplyTimer?.cancel();
    _equalizerApplyTimer = Timer(const Duration(milliseconds: 45), () {
      unawaited(_applyEqualizer(revision));
    });
    unawaited(_saveLastSession());
  }

  Future<void> resetEqualizer() async {
    await applyEqualizerPreset('Plano');
  }

  Future<void> applyEqualizerPreset(String name) async {
    final preset = equalizerPresets[name];
    if (preset == null) return;
    await setEqualizerBands(preset);
  }

  Future<void> reloadLyrics() async {
    final song = state.currentSong;
    if (song == null) return;
    await _loadLyrics(song);
  }

  Future<void> _applyEqualizer([int? revision]) async {
    final platform = _player?.platform;
    if (platform == null) return;
    final bands = List<double>.of(state.equalizerBands);
    final filters = <String>[];
    for (var index = 0; index < equalizerBandFrequencies.length; index++) {
      final gain = bands[index];
      if (gain.abs() < 0.01) continue;
      filters.add(
        'equalizer=f=${equalizerBandFrequencies[index]}:width_type=o:width=1:g=${gain.toStringAsFixed(2)}',
      );
    }
    try {
      if (revision != null && revision != _equalizerRevision) return;
      await (platform as dynamic).setProperty('af', filters.join(','));
    } catch (_) {
      // Algunas plataformas no exponen los filtros de mpv.
    }
  }

  static const _crossfadeSteps = 16;
  static const _crossfadeStepDuration = Duration(milliseconds: 50);

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepDeadline = null;
    if (duration == null || duration <= Duration.zero) {
      state = state.copyWith(clearSleepTimer: true);
      return;
    }
    _sleepDeadline = DateTime.now().add(duration);
    state = state.copyWith(sleepTimerRemaining: duration);
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      final deadline = _sleepDeadline;
      if (deadline == null) return;
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        _sleepTimer?.cancel();
        _sleepTimer = null;
        _sleepDeadline = null;
        state = state.copyWith(clearSleepTimer: true);
        final player = _player;
        if (player != null) await player.pause();
      } else {
        state = state.copyWith(sleepTimerRemaining: remaining);
      }
    });
  }

  Future<void> playSong(SongEntity song, List<SongEntity> queue) async {
    _sourceQueue = queue.isEmpty ? [song] : List.unmodifiable(queue);
    _queue = state.isShuffleEnabled
        ? _shuffledQueueStartingWith(song, _sourceQueue)
        : _sourceQueue;
    _queueIndex = _queue.indexWhere((item) => item.filePath == song.filePath);
    if (_queueIndex < 0) {
      _queue = [song];
      _queueIndex = 0;
    }
    _recordInHistory(song);
    await _play(song);
  }

  void _recordInHistory(SongEntity song) {
    if (_historyIndex < _history.length - 1) {
      _history.removeRange(_historyIndex + 1, _history.length);
    }
    _history.add(song);
    _historyIndex = _history.length - 1;
  }

  Future<void> _play(SongEntity song) async {
    try {
      final playableSong = await _prepareSongForPlayback(song);
      if (playableSong == null) {
        state = state.copyWith(
            error: 'El archivo ya no está disponible en el dispositivo.');
        return;
      }
      state = PlayerState(
        currentSong: playableSong,
        canGoPrevious: _canGoPrevious(),
        canGoNext: _canGoNext(),
        isShuffleEnabled: state.isShuffleEnabled,
        repeatMode: state.repeatMode,
        volume: state.volume,
        queue: _queue,
        queueIndex: _queueIndex,
        sleepTimerRemaining: state.sleepTimerRemaining,
      );
      unawaited(_loadLyrics(playableSong));
      final player = _ensurePlayer();
      await player.open(Media(playableSong.filePath));
      await _applyEqualizer();
      await player.play();
      _syncSystemMedia();
    } catch (error) {
      state = state.copyWith(error: 'No se pudo abrir el archivo: $error');
    }
  }

  Future<SongEntity?> _prepareSongForPlayback(SongEntity song) async {
    final resolvedPath = await resolveAndroidMediaPath(song.filePath);
    final resolvedSong = resolvedPath == song.filePath
        ? song
        : song.copyWith(filePath: resolvedPath);
    final source = File(resolvedPath);
    if (!await source.exists()) return null;
    // Las entradas antiguas podían apuntar a Downloads u otra aplicación.
    // Al reproducirlas por primera vez las trasladamos a MuShare para que
    // sigan accesibles con el almacenamiento restringido de Android.
    if (!Platform.isAndroid ||
        song.filePath.contains(
            '${Platform.pathSeparator}imported_music${Platform.pathSeparator}')) {
      return resolvedSong;
    }
    try {
      final importFolder = Directory(p.join(
          (await getApplicationDocumentsDirectory()).path, 'imported_music'));
      await importFolder.create(recursive: true);
      final extension = p.extension(song.filePath).isEmpty
          ? '.mp3'
          : p.extension(song.filePath).toLowerCase();
      final safeTitle = song.title.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final destination = File(p.join(importFolder.path,
          '${DateTime.now().microsecondsSinceEpoch}_$safeTitle$extension'));
      await source.copy(destination.path);
      final migrated = resolvedSong.copyWith(filePath: destination.path);
      if (song.id != null) {
        await _database.updateSongFilePath(song.id!, destination.path);
      }
      _replaceSongPath(resolvedSong, migrated);
      return migrated;
    } catch (_) {
      // Si la ruta ya era propia o Android niega la copia, aún intentamos
      // reproducir el archivo original que el usuario seleccionó.
      return resolvedSong;
    }
  }

  void _replaceSongPath(SongEntity original, SongEntity migrated) {
    bool matches(SongEntity item) => item.filePath == original.filePath;
    _queue = _queue.map((item) => matches(item) ? migrated : item).toList();
    _sourceQueue =
        _sourceQueue.map((item) => matches(item) ? migrated : item).toList();
    for (var index = 0; index < _history.length; index++) {
      if (matches(_history[index])) _history[index] = migrated;
    }
    _queueIndex =
        _queue.indexWhere((item) => item.filePath == migrated.filePath);
  }

  Future<void> _loadLyrics(SongEntity song) async {
    try {
      state = PlayerState(
        currentSong: state.currentSong,
        isPlaying: state.isPlaying,
        position: state.position,
        duration: state.duration,
        canGoPrevious: state.canGoPrevious,
        canGoNext: state.canGoNext,
        isShuffleEnabled: state.isShuffleEnabled,
        repeatMode: state.repeatMode,
        lyricsLoading: true,
        volume: state.volume,
        equalizerBands: state.equalizerBands,
        queue: state.queue,
        queueIndex: state.queueIndex,
        sleepTimerRemaining: state.sleepTimerRemaining,
      );
      final lyrics = await _lyricsService.find(song);
      if (state.currentSong?.filePath != song.filePath) return;
      state = state.copyWith(
        lyrics: lyrics,
        lyricsLoading: false,
        lyricsError: lyrics == null ? 'Letra no disponible' : null,
      );
    } catch (_) {
      if (state.currentSong?.filePath == song.filePath) {
        state = state.copyWith(
          lyricsLoading: false,
          lyricsError: 'Letra no disponible',
        );
      }
    }
  }

  Future<void> toggle() async {
    if (state.currentSong == null) return;
    final player = _player;
    if (player == null) {
      final song = state.currentSong!;
      final resumeAt = state.position;
      final restoredPlayer = _ensurePlayer();
      await restoredPlayer.open(Media(song.filePath));
      await restoredPlayer.seek(resumeAt);
      await restoredPlayer.play();
      return;
    }
    if (state.isPlaying) {
      await player.pause();
    } else {
      await player.play();
    }
  }

  Future<void> seek(Duration position) async {
    final player = _player;
    if (player != null) await player.seek(position);
  }

  Future<void> setVolume(double volume) async {
    final player = _player;
    if (player != null) await player.setVolume(volume);
  }

  Future<void> previous() async {
    if (_historyIndex <= 0) return;
    _historyIndex--;
    final song = _history[_historyIndex];
    _queueIndex = _queue.indexWhere((item) => item.filePath == song.filePath);
    await _play(song);
  }

  Future<void> next() async {
    if (_historyIndex < _history.length - 1) {
      _historyIndex++;
      final song = _history[_historyIndex];
      _queueIndex = _queue.indexWhere((item) => item.filePath == song.filePath);
      await _playWithCrossfade(song);
      return;
    }
    await _playAutomaticNext();
  }

  Future<void> playQueueItem(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _queueIndex = index;
    final song = _queue[index];
    _recordInHistory(song);
    await _play(song);
  }

  void toggleShuffle() {
    final isShuffleEnabled = !state.isShuffleEnabled;
    final currentSong = state.currentSong;
    if (currentSong != null) {
      _queue = isShuffleEnabled
          ? _shuffledQueueStartingWith(currentSong, _sourceQueue)
          : _sourceQueue;
      _queueIndex =
          _queue.indexWhere((song) => song.filePath == currentSong.filePath);
    }
    state = state.copyWith(
      isShuffleEnabled: isShuffleEnabled,
      canGoPrevious: _canGoPrevious(),
      canGoNext: _canGoNext(),
      queue: _queue,
      queueIndex: _queueIndex,
    );
    unawaited(_saveLastSession());
  }

  void toggleRepeat() {
    final repeatMode = switch (state.repeatMode) {
      PlaybackRepeatMode.off => PlaybackRepeatMode.one,
      PlaybackRepeatMode.one => PlaybackRepeatMode.all,
      PlaybackRepeatMode.all => PlaybackRepeatMode.off,
    };
    state = state.copyWith(repeatMode: repeatMode);
  }

  Future<void> _playAutomaticNext() async {
    if (_isTransitioning) return;
    if (_queue.isEmpty) return;
    if (state.repeatMode == PlaybackRepeatMode.one) {
      final song = state.currentSong;
      if (song != null) await _playWithCrossfade(song);
      return;
    }
    if (_queueIndex >= _queue.length - 1) {
      _queueIndex = 0;
    } else {
      _queueIndex++;
    }
    final song = _queue[_queueIndex];
    _recordInHistory(song);
    await _playWithCrossfade(song);
  }

  Future<void> _playWithCrossfade(SongEntity song) async {
    // En Android abrir el siguiente archivo mientras se cambia el volumen
    // puede terminar el motor nativo en algunos dispositivos. El cambio
    // directo conserva la estabilidad al avanzar entre canciones.
    if (Platform.isAndroid) {
      if (_isTransitioning) return;
      _isTransitioning = true;
      try {
        await _play(song);
      } finally {
        _isTransitioning = false;
      }
      return;
    }
    final player = _player;
    if (player == null) {
      await _play(song);
      return;
    }

    _isTransitioning = true;
    final targetVolume = state.volume.clamp(0, 100).toDouble();
    try {
      for (var step = _crossfadeSteps; step >= 0; step--) {
        await player.setVolume(targetVolume * step / _crossfadeSteps);
        await Future<void>.delayed(_crossfadeStepDuration);
      }
      await _play(song);
      for (var step = 1; step <= _crossfadeSteps; step++) {
        await player.setVolume(targetVolume * step / _crossfadeSteps);
        await Future<void>.delayed(_crossfadeStepDuration);
      }
    } finally {
      _isTransitioning = false;
    }
  }

  bool _hasQueueNext() {
    return _queue.length > 1;
  }

  bool _canGoPrevious() =>
      _historyIndex > 0 || (_queueIndex > 0 && _queue.isNotEmpty);

  bool _canGoNext() => _historyIndex < _history.length - 1 || _hasQueueNext();

  List<SongEntity> _shuffledQueueStartingWith(
      SongEntity currentSong, List<SongEntity> sourceQueue) {
    final remaining = sourceQueue
        .where((song) => song.filePath != currentSong.filePath)
        .toList()
      ..shuffle(_random);
    return List.unmodifiable([currentSong, ...remaining]);
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _player?.dispose();
    _equalizerApplyTimer?.cancel();
    _sleepTimer?.cancel();
    unawaited(_saveLastSession());
    super.dispose();
  }
}

final playerProvider = StateNotifierProvider<PlayerNotifier, PlayerState>(
    (ref) => PlayerNotifier(ref.watch(databaseProvider)));
