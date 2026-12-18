import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../library/domain/entities/song.dart';

/// Puente entre MuShare y los controles del sistema: audífonos, notificación
/// y pantalla bloqueada en Android. En escritorio no realiza ninguna acción.
class SystemMediaService {
  static _MuShareAudioHandler? _handler;
  static bool _didTryInitializing = false;

  static Future<void> initialize() async {
    if (!Platform.isAndroid || _handler != null || _didTryInitializing) return;
    _didTryInitializing = true;
    try {
      // En Android 13 o posterior la notificación de reproducción no puede
      // aparecer sin este permiso, aunque la música sí llegue a sonar.
      final notificationStatus = await Permission.notification.status;
      if (!notificationStatus.isGranted) {
        await Permission.notification.request();
      }
      _handler = await AudioService.init(
        builder: _MuShareAudioHandler.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'mushare.playback',
          androidNotificationChannelName: 'Reproducción de MuShare',
          // Android exige que el icono pequeño sea monocromático y tenga
          // transparencia. Usar el PNG del lanzador aquí hace que se vea como
          // un cuadro; este drawable vectorial se adapta al color del sistema.
          androidNotificationIcon: 'drawable/ic_notification',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
        ),
      );
    } catch (_) {
      // La reproducción local debe seguir disponible aunque el sistema no
      // acepte crear su notificación multimedia.
    }
  }

  static void bind({
    required Future<void> Function() onToggle,
    required Future<void> Function() onNext,
    required Future<void> Function() onPrevious,
  }) {
    final handler = _handler;
    if (handler == null) return;
    handler.onToggle = onToggle;
    handler.onNext = onNext;
    handler.onPrevious = onPrevious;
  }

  static void update({
    required SongEntity? song,
    required bool isPlaying,
    required Duration position,
  }) {
    final handler = _handler;
    if (handler == null) return;
    try {
      handler.update(song: song, isPlaying: isPlaying, position: position);
    } catch (_) {
      // Nunca dejar que un error de la notificación cierre la reproducción.
    }
  }
}

class _MuShareAudioHandler extends BaseAudioHandler {
  Future<void> Function()? onToggle;
  Future<void> Function()? onNext;
  Future<void> Function()? onPrevious;
  String? _lastMediaSignature;

  void update({
    required SongEntity? song,
    required bool isPlaying,
    required Duration position,
  }) {
    if (song == null) return;
    final signature =
        '${song.filePath}|${song.title}|${song.artist}|${song.album}|${song.artworkPath}';
    if (_lastMediaSignature != signature) {
      _lastMediaSignature = signature;
      final artworkPath = song.artworkPath;
      final artworkUri = artworkPath != null && File(artworkPath).existsSync()
          ? Uri.file(artworkPath)
          : null;
      mediaItem.add(MediaItem(
        id: song.filePath,
        title: song.title,
        artist: song.artist,
        album: song.album,
        duration: Duration(milliseconds: song.durationMs),
        artUri: artworkUri,
      ));
    }
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (isPlaying) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {MediaAction.seek},
      androidCompactActionIndices: const [0, 1, 2],
      processingState: AudioProcessingState.ready,
      playing: isPlaying,
      updatePosition: position,
    ));
  }

  @override
  Future<void> play() async {
    if (onToggle != null) await onToggle!();
  }

  @override
  Future<void> pause() async {
    if (onToggle != null) await onToggle!();
  }

  @override
  Future<void> skipToNext() async {
    if (onNext != null) await onNext!();
  }

  @override
  Future<void> skipToPrevious() async {
    if (onPrevious != null) await onPrevious!();
  }
}
