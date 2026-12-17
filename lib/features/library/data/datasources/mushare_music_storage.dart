import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

const _publicMusicChannel = MethodChannel('mushare/public_music');

Future<Directory> getMuShareMusicFolder() async {
  if (Platform.isWindows) {
    final downloads = await getDownloadsDirectory();
    if (downloads != null) {
      final folder = Directory(path.join(downloads.path, 'MuShare'));
      await folder.create(recursive: true);
      return folder;
    }
  }

  final appDocuments = await getApplicationDocumentsDirectory();
  final folder = Directory(path.join(appDocuments.path, 'shared_music'));
  await folder.create(recursive: true);
  return folder;
}

File availableMuShareMusicFile(Directory folder, String name) {
  final stem = path.basenameWithoutExtension(name);
  final extension = path.extension(name);
  var candidate = File(path.join(folder.path, name));
  var number = 2;
  while (candidate.existsSync()) {
    candidate = File(path.join(folder.path, '$stem ($number)$extension'));
    number++;
  }
  return candidate;
}

Future<void> publishAudioToPublicMusic(File audioFile) async {
  if (!Platform.isAndroid) return;

  await _publicMusicChannel.invokeMethod<String>('publishAudio', {
    'sourcePath': audioFile.path,
    'displayName': path.basename(audioFile.path),
  });
}
