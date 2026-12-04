import 'package:auracinema_mobile/models/movie_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Movie.fromJson', () {
    test('reads a normal movie', () {
      final m = Movie.fromJson({
        'id': 7,
        'title': 'Inception',
        'image': 'posters/inception.webp',
        'year': 2010,
        'type': 'movie',
        'watch_with_sub': 1,
        'genre': 'Sci-Fi',
      });

      expect(m.id, 7);
      expect(m.title, 'Inception');
      expect(m.year, '2010');
      expect(m.watchWithSub, true);
      expect(m.genre, 'Sci-Fi');
    });

    test('survives missing and odd values', () {
      final m = Movie.fromJson({'id': '12'});

      expect(m.id, 12);
      expect(m.title, 'Unknown');
      expect(m.type, 'movie');
      expect(m.image, '');
      expect(m.watchWithSub, false);
      expect(m.episodesCount, 0);
    });

    test('tags can be a list or a string', () {
      expect(Movie.fromJson({'id': 1, 'tags': ['a', 'b']}).tags, 'a,b');
      expect(Movie.fromJson({'id': 1, 'tags': 'a,b'}).tags, 'a,b');
      expect(Movie.fromJson({'id': 1}).tags, isNull);
    });

    test('counts episodes from any supported field', () {
      expect(Movie.fromJson({'id': 1, 'episodes_count': 5}).episodesCount, 5);
      expect(Movie.fromJson({'id': 1, 'episodesCount': '4'}).episodesCount, 4);
      expect(Movie.fromJson({'id': 1}).isCompleted, false);
      expect(Movie.fromJson({'id': 1, 'is_completed': true}).isCompleted, true);
      expect(Movie.fromJson({'id': 1, 'is_completed': 1}).isCompleted, true);
      expect(
        Movie.fromJson({'id': 1, 'episodes': [{}, {}, {}]}).episodesCount,
        3,
      );
    });

    test('explicit is_incomplete wins', () {
      expect(Movie.fromJson({'id': 1, 'is_incomplete': true}).isIncomplete, true);
      expect(Movie.fromJson({'id': 1, 'is_incomplete': false}).isIncomplete, false);
    });

    test('a movie with no embed or downloads is incomplete', () {
      final m = Movie.fromJson({'id': 1, 'embed_url': '', 'download_720p': ''});
      expect(m.isIncomplete, true);
    });

    test('a movie with embed and a download is complete', () {
      final m = Movie.fromJson({
        'id': 1,
        'embed_url': 'https://e.example/x',
        'download_720p': 'https://d.example/x',
      });
      expect(m.isIncomplete, false);
    });

    test('a series with episodes is complete', () {
      final m = Movie.fromJson({
        'id': 1,
        'embed_url': '',
        'download_720p': '',
        'episodes_count': 3,
      });
      expect(m.isIncomplete, false);
    });
  });

  group('Movie urls and trailer', () {
    test('relative image gets the R2 base, full url is kept', () {
      expect(
        Movie.fromJson({'id': 1, 'image': 'p/a.webp'}).fullImageUrl,
        '${Movie.r2BaseUrl}/p/a.webp',
      );
      expect(
        Movie.fromJson({'id': 1, 'image': 'https://x.example/a.webp'}).fullImageUrl,
        'https://x.example/a.webp',
      );
    });

    test('hasTrailer', () {
      expect(Movie.fromJson({'id': 1}).hasTrailer, false);
      expect(Movie.fromJson({'id': 1, 'trailer_url': '  '}).hasTrailer, false);
      expect(Movie.fromJson({'id': 1, 'trailer_url': 't/a.mp4'}).hasTrailer, true);
      expect(
        Movie.fromJson({'id': 1, 'trailer_embed_url': 'https://y.example/e'}).hasTrailer,
        true,
      );
    });

    test('fullTrailerVideoUrl', () {
      expect(Movie.fromJson({'id': 1}).fullTrailerVideoUrl, isNull);
      expect(
        Movie.fromJson({'id': 1, 'trailer_url': 't/a.mp4'}).fullTrailerVideoUrl,
        '${Movie.r2BaseUrl}/t/a.mp4',
      );
    });
  });
}
