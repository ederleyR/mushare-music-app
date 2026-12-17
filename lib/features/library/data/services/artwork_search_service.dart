import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/entities/song.dart';

class ArtworkSuggestion {
  const ArtworkSuggestion({
    required this.title,
    required this.artist,
    required this.album,
    required this.imageUrl,
    required this.source,
  });

  final String title;
  final String artist;
  final String album;
  final Uri imageUrl;
  final String source;
}

/// Busca metadatos en MusicBrainz y usa la portada frontal del Cover Art
/// Archive. El usuario siempre revisa y elige el resultado antes de guardarlo.
class ArtworkSearchService {
  const ArtworkSearchService();

  Future<List<ArtworkSuggestion>> search(SongEntity song) async {
    final title = song.title.trim();
    if (title.isEmpty) return const [];
    final artist = song.artist.trim();
    final terms = artist.isEmpty || artist.toLowerCase() == 'desconocido'
        ? 'recording:${_quote(title)}'
        : 'recording:${_quote(title)} AND artist:${_quote(artist)}';
    final uri = Uri.https('musicbrainz.org', '/ws/2/recording', {
      'query': terms,
      'fmt': 'json',
      'limit': '8',
    });
    final seen = <String>{};
    final suggestions = <ArtworkSuggestion>[];
    try {
      final response = await http.get(uri, headers: const {
        'User-Agent': 'MuShare/1.0 (artwork search)',
        'Accept': 'application/json',
      }).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        _addMusicBrainzSuggestions(suggestions, seen,
            body['recordings'] as List<dynamic>? ?? const [], title, artist);
      }
    } catch (_) {
      // La búsqueda alternativa permite continuar si MusicBrainz no responde.
    }
    if (suggestions.length < 5) {
      await _addAudioDbSuggestions(suggestions, seen, title, artist);
    }
    return suggestions;
  }

  void _addMusicBrainzSuggestions(
    List<ArtworkSuggestion> suggestions,
    Set<String> seen,
    List<dynamic> recordings,
    String title,
    String artist,
  ) {
    for (final item in recordings) {
      final recording = item as Map<String, dynamic>;
      final releases = recording['releases'] as List<dynamic>? ?? const [];
      if (releases.isEmpty) continue;
      final release = releases.first as Map<String, dynamic>;
      final releaseId = release['id'] as String?;
      if (releaseId == null || !seen.add(releaseId)) continue;
      final credits = recording['artist-credit'] as List<dynamic>? ?? const [];
      final resultArtist = credits
          .whereType<Map<String, dynamic>>()
          .map((credit) => credit['name'] as String? ?? '')
          .where((name) => name.isNotEmpty)
          .join(', ');
      suggestions.add(ArtworkSuggestion(
        title: recording['title'] as String? ?? title,
        artist: resultArtist.isEmpty ? artist : resultArtist,
        album: release['title'] as String? ?? 'Álbum desconocido',
        imageUrl: Uri.parse(
            'https://coverartarchive.org/release/$releaseId/front-250'),
        source: 'MusicBrainz',
      ));
    }
  }

  Future<void> _addAudioDbSuggestions(
    List<ArtworkSuggestion> suggestions,
    Set<String> seen,
    String title,
    String artist,
  ) async {
    try {
      final uri = Uri.https('www.theaudiodb.com',
          '/api/v1/json/2/searchtrack.php', {'s': artist, 't': title});
      final response = await http.get(uri).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return;
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      for (final item in (body['track'] as List<dynamic>? ?? const [])) {
        final track = item as Map<String, dynamic>;
        final image = (track['strAlbumThumb'] as String?) ??
            (track['strTrackThumb'] as String?);
        if (image == null || image.isEmpty || !seen.add(image)) continue;
        suggestions.add(ArtworkSuggestion(
          title: track['strTrack'] as String? ?? title,
          artist: track['strArtist'] as String? ?? artist,
          album: track['strAlbum'] as String? ?? 'Álbum desconocido',
          imageUrl: Uri.parse(image),
          source: 'TheAudioDB',
        ));
      }
    } catch (_) {
      // No interrumpir la búsqueda si este catálogo no está disponible.
    }
  }

  String _quote(String value) => '"${value.replaceAll('"', r'\"')}"';
}
