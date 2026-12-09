import 'package:auracinema_mobile/models/movie_detail_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> sample() => {
        'id': 3,
        'title': 'Moana (2026)',
        'image': 'posters/moana.webp',
        'year': '2026',
        'type': 'movie',
        'watch_with_sub': true,
        'embed_url': ' https://embed.example/abc ',
        'stream_url': '',
        'downloads': {'480p': 'https://d/480', 'telegram': 'https://t.me/x'},
        'gallery': ['g/1.webp', '', 'https://x.example/2.webp'],
        'episodes': [
          {'id': 1, 'number': 1, 'url': 'https://e/1'},
          {'id': 2, 'number': 2, 'url': 'https://e/2', 'subtitle_url': 's/2.srt'},
        ],
      };

  group('MovieDetail.fromJson', () {
    test('reads the fields', () {
      final d = MovieDetail.fromJson(sample());

      expect(d.id, 3);
      expect(d.title, 'Moana (2026)');
      expect(d.watchWithSub, true);
      expect(d.downloads['480p'], 'https://d/480');
      expect(d.downloads['Telegram'], 'https://t.me/x');
      expect(d.downloads['720p'], isNull);
      expect(d.episodes.length, 2);
      expect(d.episodes[1].subtitleUrl, 's/2.srt');
    });

    test('trims urls and turns empty ones into null', () {
      final d = MovieDetail.fromJson(sample());

      expect(d.embedUrl, 'https://embed.example/abc');
      expect(d.streamUrl, isNull);
    });

    test('watchUrl prefers embed, then stream, then null', () {
      expect(MovieDetail.fromJson(sample()).watchUrl, 'https://embed.example/abc');

      final streamOnly = sample()
        ..['embed_url'] = null
        ..['stream_url'] = 'https://s.example/v.mp4';
      expect(MovieDetail.fromJson(streamOnly).watchUrl, 'https://s.example/v.mp4');

      final none = sample()
        ..['embed_url'] = null
        ..['stream_url'] = null;
      expect(MovieDetail.fromJson(none).watchUrl, isNull);
    });

    test('gallery drops empty entries and builds full urls', () {
      final d = MovieDetail.fromJson(sample());

      expect(d.gallery.length, 2);
      expect(d.fullGalleryUrls, [
        '${MovieDetail.r2BaseUrl}/g/1.webp',
        'https://x.example/2.webp',
      ]);
    });

    test('survives an empty response', () {
      final d = MovieDetail.fromJson({});

      expect(d.id, 0);
      expect(d.title, 'Unknown');
      expect(d.type, 'movie');
      expect(d.gallery, isEmpty);
      expect(d.episodes, isEmpty);
      expect(d.watchUrl, isNull);
    });
  });

  group('MovieDetail helpers', () {
    test('displayYear uses year, then the title, then a default', () {
      expect(MovieDetail.fromJson({'year': '2024'}).displayYear, '2024');
      expect(MovieDetail.fromJson({'title': 'Film (1999)'}).displayYear, '1999');
      expect(MovieDetail.fromJson({'title': 'Film'}).displayYear, '2026');
    });

    test('image and subtitle urls', () {
      final d = MovieDetail.fromJson({'image': 'p/a.webp', 'subtitle_url': 's/a.srt'});

      expect(d.fullImageUrl, '${MovieDetail.r2BaseUrl}/p/a.webp');
      expect(d.fullSubtitleUrl, '${MovieDetail.r2BaseUrl}/s/a.srt');
      expect(MovieDetail.fromJson({}).fullSubtitleUrl, isNull);
    });

    test('effectiveTrailerUrl prefers the embed link', () {
      final both = MovieDetail.fromJson({
        'trailer_url': 't/a.mp4',
        'trailer_embed_url': 'https://y.example/e',
      });
      expect(both.effectiveTrailerUrl, 'https://y.example/e');

      final fileOnly = MovieDetail.fromJson({'trailer_url': 't/a.mp4'});
      expect(fileOnly.effectiveTrailerUrl, '${MovieDetail.r2BaseUrl}/t/a.mp4');
    });
  });

  group('download gate fields', () {
    test('reads the download buttons and episode keys (no raw links)', () {
      final d = MovieDetail.fromJson({
        'id': 9,
        'download_gate': true,
        'downloads': {'480p': null, '720p': null, '1080p': null, 'telegram': null},
        'download_options': [
          {'key': '720p', 'label': '720p HD', 'badge': 'HD'},
          {'key': 'telegram', 'label': 'Telegram', 'badge': 'TG'},
          {'key': '', 'label': 'broken'},
        ],
        'episodes': [
          {'id': 5, 'number': 1, 'url': 'https://e/1', 'download_key': 'ep-5', 'telegram_key': 'ep-5-tg'},
          {'id': 6, 'number': 2, 'url': 'https://e/2', 'download_key': ' ', 'telegram_key': null},
        ],
      });

      expect(d.downloadGate, isTrue);
      expect(d.downloadOptions.map((o) => o.key), ['720p', 'telegram']);
      expect(d.downloadOptions.first.label, '720p HD');
      expect(d.downloadOptions.last.isTelegram, isTrue);
      expect(d.episodes[0].downloadKey, 'ep-5');
      expect(d.episodes[0].telegramKey, 'ep-5-tg');
      expect(d.episodes[1].downloadKey, isNull);
      expect(d.episodes[1].telegramKey, isNull);
      expect(d.downloads['720p'], isNull);
    });

    test('an old server (no download_options) still works', () {
      final d = MovieDetail.fromJson({
        'id': 1,
        'downloads': {'720p': 'https://d/720'},
      });

      expect(d.downloadGate, isFalse);
      expect(d.downloadOptions, isEmpty);
      expect(d.downloads['720p'], 'https://d/720');
    });
  });
}
