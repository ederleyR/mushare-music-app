import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/settings/app_settings.dart';
import '../../../library/domain/entities/song.dart';
import '../../../library/presentation/providers/library_provider.dart';
import '../../../player/presentation/services/audio_output_service.dart';
import '../providers/local_share_provider.dart';
import 'qr_pairing_widgets.dart';

class ShareScreen extends ConsumerStatefulWidget {
  const ShareScreen({super.key});

  @override
  ConsumerState<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends ConsumerState<ShareScreen> {
  String? _startedForName;
  String? _startedForProfile;

  void _ensureStarted(String? name, String? profileImagePath) {
    final effectiveName =
        (name == null || name.trim().isEmpty) ? 'Usuario' : name;
    if (_startedForName == effectiveName &&
        _startedForProfile == profileImagePath) {
      return;
    }
    _startedForName = effectiveName;
    _startedForProfile = profileImagePath;
    ref.read(localShareProvider.notifier).start(
          userName: effectiveName,
          profileImagePath: profileImagePath,
        );
  }

  @override
  Widget build(BuildContext context) {
    final name = ref
        .watch(appSettingsProvider.select((settings) => settings.displayName));
    final profileImagePath = ref.watch(
        appSettingsProvider.select((settings) => settings.profileImagePath));
    final share = ref.watch(localShareProvider);
    final hasBackground = ref.watch(appSettingsProvider
        .select((settings) => settings.backgroundImagePath != null));
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _ensureStarted(name, profileImagePath));

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Compartir', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 6),
          Text(
            'Envía música a dispositivos conectados a esta misma red Wi-Fi. Cada envío debe ser aceptado por quien lo recibe.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 18),
          Card(
            color: hasBackground
                ? Theme.of(context)
                    .colorScheme
                    .surfaceContainerHighest
                    .withValues(alpha: .72)
                : null,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.bluetooth_connected_rounded,
                          color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 8),
                      Text('Bluetooth',
                          style: Theme.of(context).textTheme.titleLarge),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      FilledButton.icon(
                        onPressed: _openBluetoothSettings,
                        icon: const Icon(Icons.settings_bluetooth_rounded),
                        label: const Text('Conectar Bluetooth'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _shareSongViaBluetooth,
                        icon: const Icon(Icons.music_note_rounded),
                        label: const Text('Enviar canción'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _sharePlaylistViaBluetooth,
                        icon: const Icon(Icons.queue_music_rounded),
                        label: const Text('Enviar playlist'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          if (!share.isRunning)
            const Center(
                child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            )),
          if (share.error != null) _ErrorCard(message: share.error!),
          if (share.isRunning && share.pairingPayload != null) ...[
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: Icon(Icons.qr_code_2_rounded,
                    color: Theme.of(context).colorScheme.primary),
                title: const Text('Conectar con código QR'),
                subtitle: const Text(
                    'Úsalo si el otro equipo no aparece automáticamente.'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _showQrOptions(share.pairingPayload!),
              ),
            ),
          ],
          for (final incoming in share.incomingTransfers) ...[
            const SizedBox(height: 12),
            _IncomingTransferCard(transfer: incoming),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              Icon(Icons.devices_other_rounded,
                  color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Text('Dispositivos en la red',
                  style: Theme.of(context).textTheme.titleLarge),
            ],
          ),
          const SizedBox(height: 10),
          if (share.isRunning && share.devices.isEmpty)
            _EmptyDevices(
              onRetry: () =>
                  ref.read(localShareProvider.notifier).retryDiscovery(),
            ),
          for (final device in share.devices) ...[
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: _ProfileNetworkAvatar(
                  uri: device.profileImageUri,
                  fallback: Platform.isWindows
                      ? Icons.computer_rounded
                      : Icons.phone_android_rounded,
                ),
                // El orden es intencional: nombre de MuShare arriba y equipo abajo.
                title: Text(device.userName),
                subtitle: Text(device.deviceName),
                trailing: const Icon(Icons.send_rounded),
                onTap: () => _showSendOptions(device),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showQrOptions(String payload) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.qr_code_2_rounded),
            title: const Text('Mostrar mi código'),
            subtitle: const Text('La otra persona lo escanea desde MuShare'),
            onTap: () {
              Navigator.pop(sheetContext);
              showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                builder: (_) => PairingQrSheet(payload: payload),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.qr_code_scanner_rounded),
            title: const Text('Escanear código'),
            subtitle: const Text('Conecta un dispositivo de la misma red'),
            onTap: () {
              Navigator.pop(sheetContext);
              Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const QrScannerScreen()));
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _showSendOptions(LocalDevice device) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.music_note_rounded),
            title: const Text('Enviar canción'),
            subtitle: Text('A ${device.userName}'),
            onTap: () {
              Navigator.pop(context);
              _pickSong(device);
            },
          ),
          ListTile(
            leading: const Icon(Icons.queue_music_rounded),
            title: const Text('Enviar playlist'),
            subtitle: Text('A ${device.userName}'),
            onTap: () {
              Navigator.pop(context);
              _pickPlaylist(device);
            },
          ),
          ListTile(
            leading: const Icon(Icons.bluetooth_connected_rounded),
            title: const Text('Enviar por Bluetooth'),
            subtitle: const Text('Abre el selector del sistema'),
            onTap: () {
              Navigator.pop(context);
              _shareSongViaBluetooth();
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _openBluetoothSettings() async {
    final ok = await AudioOutputService.openBluetoothSettings();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No se pudo abrir la configuración de Bluetooth.')),
      );
    }
  }

  Future<void> _shareSongViaBluetooth() async {
    final songs =
        ref.read(songsStreamProvider).valueOrNull ?? const <SongEntity>[];
    if (songs.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('No hay canciones para compartir por Bluetooth.')),
        );
      }
      return;
    }

    final selected = await showDialog<SongEntity>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Elige una canción para Bluetooth'),
        content: SizedBox(
          width: 420,
          height: 420,
          child: ListView.builder(
            itemCount: songs.length,
            itemBuilder: (context, index) {
              final song = songs[index];
              return ListTile(
                leading: _ArtworkThumbnail(song: song),
                title: Text(song.title),
                subtitle: Text(song.artist),
                onTap: () => Navigator.pop(context, song),
              );
            },
          ),
        ),
      ),
    );

    if (selected == null || !mounted) return;
    final file = File(selected.filePath);
    if (!file.existsSync()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('La canción ya no está disponible.')),
        );
      }
      return;
    }

    await SharePlus.instance.share(
      ShareParams(
        subject: 'MuShare: ${selected.title}',
        files: [
          XFile(file.path,
              name: file.uri.pathSegments.lastOrNull ?? selected.title)
        ],
      ),
    );
  }

  Future<void> _sharePlaylistViaBluetooth() async {
    final playlists = ref.read(playlistsStreamProvider).valueOrNull ?? const [];
    if (playlists.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Aún no hay playlists para compartir.')),
        );
      }
      return;
    }

    final selected = await showDialog<dynamic>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Elige una playlist para Bluetooth'),
        content: SizedBox(
          width: 420,
          child: ListView.builder(
            itemCount: playlists.length,
            itemBuilder: (context, index) => _PlaylistPickerTile(
              playlist: playlists[index],
              onTap: () => Navigator.pop(context, playlists[index]),
            ),
          ),
        ),
      ),
    );

    if (selected == null || !mounted) return;
    final songs =
        await ref.read(playlistSongsStreamProvider(selected.id).future);
    if (!mounted) return;

    final files =
        songs.where((song) => File(song.filePath).existsSync()).toList();
    if (files.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('La playlist no tiene archivos disponibles.')),
        );
      }
      return;
    }

    await SharePlus.instance.share(
      ShareParams(
        subject: 'MuShare playlist: ${selected.name}',
        files: files
            .map((song) => XFile(song.filePath,
                name: File(song.filePath).uri.pathSegments.lastOrNull ??
                    song.title))
            .toList(),
      ),
    );
  }

  Future<void> _pickSong(LocalDevice device) async {
    final songs =
        ref.read(songsStreamProvider).valueOrNull ?? const <SongEntity>[];
    final selected = await showDialog<SongEntity>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Elige una canción'),
        content: SizedBox(
          width: 460,
          height: 420,
          child: songs.isEmpty
              ? const Center(child: Text('No hay canciones para enviar.'))
              : ListView.builder(
                  itemCount: songs.length,
                  itemBuilder: (context, index) {
                    final song = songs[index];
                    return ListTile(
                      leading: _ArtworkThumbnail(song: song),
                      title: Text(song.title,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(song.artist,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () => Navigator.pop(context, song),
                    );
                  },
                ),
        ),
      ),
    );
    if (selected != null && mounted) {
      await ref.read(localShareProvider.notifier).shareSong(device, selected);
      if (mounted) _sentMessage(device.userName);
    }
  }

  Future<void> _pickPlaylist(LocalDevice device) async {
    final playlists = ref.read(playlistsStreamProvider).valueOrNull ?? const [];
    final selected = await showDialog<dynamic>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Elige una playlist'),
        content: SizedBox(
          width: 460,
          child: playlists.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Aún no has creado playlists.'),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: playlists.length,
                  itemBuilder: (context, index) => _PlaylistPickerTile(
                    playlist: playlists[index],
                    onTap: () => Navigator.pop(context, playlists[index]),
                  ),
                ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    final songs =
        await ref.read(playlistSongsStreamProvider(selected.id).future);
    if (!mounted) return;
    await ref
        .read(localShareProvider.notifier)
        .sharePlaylist(device, selected, songs);
    if (mounted && songs.isNotEmpty) _sentMessage(device.userName);
  }

  void _sentMessage(String name) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Solicitud de envío enviada a $name.')),
    );
  }
}

class _IncomingTransferCard extends ConsumerWidget {
  const _IncomingTransferCard({required this.transfer});
  final IncomingTransfer transfer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final icon = transfer.isPlaylist
        ? Icons.queue_music_rounded
        : Icons.music_note_rounded;
    final description = transfer.isPlaylist
        ? 'Playlist con ${transfer.itemCount} canciones'
        : 'Canción';
    return Card(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            _NetworkArtworkThumbnail(uri: transfer.coverUri, fallback: icon),
            const SizedBox(width: 8),
            _ProfileNetworkAvatar(
              uri: transfer.senderImageUri,
              fallback: Icons.person_rounded,
            ),
            const SizedBox(width: 8),
            Expanded(
                child: Text('${transfer.senderName} quiere enviarte:',
                    style: Theme.of(context).textTheme.titleSmall)),
          ]),
          const SizedBox(height: 10),
          Text(transfer.title, style: Theme.of(context).textTheme.titleMedium),
          Text('$description · ${transfer.senderDevice}'),
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(
              onPressed: () => ref
                  .read(localShareProvider.notifier)
                  .rejectTransfer(transfer.id),
              child: const Text('Rechazar'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: () => _acceptWithProgress(context, ref, transfer),
              icon: const Icon(Icons.download_rounded),
              label: const Text('Aceptar'),
            ),
          ]),
        ]),
      ),
    );
  }
}

Future<void> _acceptWithProgress(
  BuildContext context,
  WidgetRef ref,
  IncomingTransfer transfer,
) async {
  final progress = ValueNotifier(const TransferProgress(
    receivedBytes: 0,
    totalBytes: 0,
    completedFiles: 0,
    totalFiles: 0,
  ));
  final cancellation = TransferCancellation();
  final cancelRequested = ValueNotifier(false);
  var completed = false;
  final dialog = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: ValueListenableBuilder<TransferProgress>(
        valueListenable: progress,
        builder: (context, value, _) {
          final percent = (value.fraction * 100).clamp(0, 100).round();
          return ValueListenableBuilder<bool>(
            valueListenable: cancelRequested,
            builder: (context, isCancelling, _) => AlertDialog(
              title: Text(isCancelling
                  ? 'Cancelando descarga'
                  : 'Descargando contenido'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                LinearProgressIndicator(
                    value: value.totalBytes > 0 ? value.fraction : null),
                const SizedBox(height: 16),
                Text(value.totalBytes > 0
                    ? '$percent% completado'
                    : 'Preparando descarga...'),
                const SizedBox(height: 6),
                Text(
                    'Canción ${value.completedFiles + 1} de ${value.totalFiles == 0 ? transfer.itemCount : value.totalFiles}'),
              ]),
              actions: [
                TextButton(
                  onPressed: isCancelling
                      ? null
                      : () {
                          cancelRequested.value = true;
                          cancellation.cancel();
                        },
                  child: Text(isCancelling ? 'Cancelando...' : 'Cancelar'),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
  completed = await ref.read(localShareProvider.notifier).acceptTransfer(
        transfer,
        cancellation: cancellation,
        onProgress: (value) => progress.value = value,
      );
  if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  await dialog;
  progress.dispose();
  cancelRequested.dispose();
  if (completed && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Contenido recibido y guardado en tu biblioteca.')),
    );
  } else if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Descarga cancelada.')),
    );
  }
}

class _ArtworkThumbnail extends StatelessWidget {
  const _ArtworkThumbnail({required this.song});
  final SongEntity song;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: song.artworkPath != null && File(song.artworkPath!).existsSync()
            ? Image.file(File(song.artworkPath!),
                width: 46, height: 46, fit: BoxFit.cover)
            : Container(
                width: 46,
                height: 46,
                color: Theme.of(context).colorScheme.primaryContainer,
                child: const Icon(Icons.music_note_rounded),
              ),
      );
}

class _NetworkArtworkThumbnail extends StatelessWidget {
  const _NetworkArtworkThumbnail({required this.uri, required this.fallback});
  final Uri? uri;
  final IconData fallback;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 54,
          height: 54,
          child: uri == null
              ? Icon(fallback)
              : Image.network(uri.toString(),
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Icon(fallback)),
        ),
      );
}

class _ProfileNetworkAvatar extends StatelessWidget {
  const _ProfileNetworkAvatar({required this.uri, required this.fallback});

  final Uri? uri;
  final IconData fallback;

  @override
  Widget build(BuildContext context) => CircleAvatar(
        backgroundImage: uri == null ? null : NetworkImage(uri.toString()),
        onBackgroundImageError: uri == null ? null : (_, __) {},
        child: uri == null ? Icon(fallback) : null,
      );
}

class _PlaylistPickerTile extends ConsumerWidget {
  const _PlaylistPickerTile({required this.playlist, required this.onTap});
  final dynamic playlist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs =
        ref.watch(playlistSongsStreamProvider(playlist.id)).valueOrNull ??
            const <SongEntity>[];
    final coverPath = playlist.coverPath as String?;
    return ListTile(
      leading: coverPath != null && File(coverPath).existsSync()
          ? ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.file(File(coverPath),
                  width: 46, height: 46, fit: BoxFit.cover),
            )
          : songs.isEmpty
              ? const Icon(Icons.queue_music_rounded)
              : _ArtworkThumbnail(song: songs.first),
      title: Text(playlist.name),
      subtitle: Text('${songs.length} canciones'),
      onTap: onTap,
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Card(
        color: Theme.of(context).colorScheme.errorContainer,
        child: ListTile(
          leading: const Icon(Icons.error_outline_rounded),
          title: const Text('Red local no disponible'),
          subtitle: Text(message),
        ),
      );
}

class _EmptyDevices extends StatelessWidget {
  const _EmptyDevices({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 30),
        child: Column(children: [
          const Icon(Icons.wifi_find_rounded, size: 48),
          const SizedBox(height: 10),
          const Text('Buscando otros dispositivos con MuShare...'),
          const SizedBox(height: 4),
          const Text('Conéctalos a la misma red Wi-Fi.'),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Volver a buscar'),
          ),
        ]),
      );
}
