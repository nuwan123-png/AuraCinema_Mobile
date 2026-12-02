import 'package:auracinema_mobile/services/watchlist_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('WatchlistItem.fromJson reads the server fields', () {
    final item = WatchlistItem.fromJson({
      'id': '4',
      'movie_id': 9,
      'title': 'Fav Film',
      'poster_url': 'https://x.example/p.webp',
      'type': 'series',
      'year': 2025,
    });

    expect(item.id, 4);
    expect(item.movieId, 9);
    expect(item.title, 'Fav Film');
    expect(item.type, 'series');
    expect(item.year, '2025');
  });

  test('WatchlistItem.fromJson survives missing fields', () {
    final item = WatchlistItem.fromJson({});

    expect(item.id, 0);
    expect(item.movieId, 0);
    expect(item.title, '');
    expect(item.type, 'movie');
  });

  test('WatchlistException shows its message', () {
    expect(const WatchlistException('Try again').toString(), 'Try again');
  });
}
