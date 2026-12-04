import 'package:auracinema_mobile/models/movie_detail_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizePlayerUrl', () {
    test('Streamtape /v/ page link becomes the /e/ player link', () {
      expect(
        normalizePlayerUrl('https://streamtape.com/v/AbC123xyz/movie.mp4'),
        'https://streamtape.com/e/AbC123xyz',
      );
    });

    test('other Streamtape domains and www are accepted', () {
      expect(normalizePlayerUrl('https://www.streamtape.to/v/Q1'), 'https://streamtape.com/e/Q1');
      expect(normalizePlayerUrl('http://streamtape.net/e/Q2/'), 'https://streamtape.com/e/Q2');
    });

    test('an /e/ link stays an /e/ link', () {
      expect(normalizePlayerUrl('https://streamtape.com/e/Zz9'), 'https://streamtape.com/e/Zz9');
    });

    test('other players and spaces are left alone', () {
      expect(normalizePlayerUrl('  https://player.example/embed/1  '), 'https://player.example/embed/1');
      expect(normalizePlayerUrl(''), '');
    });
  });

  group('series episodes', () {
    test('episode urls are turned into player links', () {
      final ep = EpisodeItem.fromJson({
        'id': 1,
        'number': 3,
        'url': 'https://streamtape.com/v/Ep3Id/Show.S01E03.mp4',
      });

      expect(ep.number, 3);
      expect(ep.url, 'https://streamtape.com/e/Ep3Id');
    });

    test('a movie embed url is converted too', () {
      final d = MovieDetail.fromJson({
        'id': 1,
        'embed_url': 'https://streamtape.com/v/MovId/film.mp4',
      });

      expect(d.watchUrl, 'https://streamtape.com/e/MovId');
    });
  });
}
