import 'package:dio/dio.dart';
import '../core/api_client.dart';
import 'auth_service.dart';

class WatchlistItem {
  final int id;
  final int movieId;
  final String title;
  final String posterUrl;
  final String type;
  final String year;

  const WatchlistItem({
    required this.id,
    required this.movieId,
    required this.title,
    required this.posterUrl,
    required this.type,
    required this.year,
  });

  factory WatchlistItem.fromJson(Map<String, dynamic> json) {
    return WatchlistItem(
      id: int.tryParse(json['id']?.toString() ?? '') ?? 0,
      movieId: int.tryParse(json['movie_id']?.toString() ?? '') ?? 0,
      title: json['title']?.toString() ?? '',
      posterUrl: json['poster_url']?.toString() ?? '',
      type: json['type']?.toString() ?? 'movie',
      year: json['year']?.toString() ?? '',
    );
  }
}

/// Thrown when the server could not add/remove a favourite. [message] is safe to show to the user.
class WatchlistException implements Exception {
  final String message;
  const WatchlistException(this.message);

  @override
  String toString() => message;
}

class WatchlistService {
  final AuthService _authService = AuthService();

  Future<List<WatchlistItem>> fetchWatchlist() async {
    final token = await _authService.getUserToken();
    if (token == null || token.isEmpty) return [];

    try {
      final response = await ApiClient.dio.get(
        '${AuthService.laravelApiBase}/watchlist',
        options: Options(
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
      );

      final data = response.data;
      if (data is Map && data['data'] is List) {
        final rawList = data['data'] as List;
        return rawList
            .whereType<Map>()
            .map((e) => WatchlistItem.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<bool> isInWatchlist(int movieId) async {
    final token = await _authService.getUserToken();
    if (token == null || token.isEmpty) return false;

    try {
      final response = await ApiClient.dio.get(
        '${AuthService.laravelApiBase}/watchlist/check/$movieId',
        options: Options(
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
      );
      if (response.data is Map) {
        return response.data['in_watchlist'] == true;
      }
    } catch (_) {}
    return false;
  }

  /// Returns true when the movie is now in the list, false when it was removed.
  /// Throws [WatchlistException] with a readable message on any failure.
  Future<bool> toggleWatchlist({
    required int movieId,
    required String title,
    String? posterUrl,
    String type = 'movie',
    String? year,
  }) async {
    final token = await _authService.getUserToken();
    if (token == null || token.isEmpty) {
      throw const WatchlistException('Please sign in first.');
    }

    try {
      final response = await ApiClient.dio.post(
        '${AuthService.laravelApiBase}/watchlist/toggle',
        data: {
          'movie_id': movieId,
          'title': title,
          'poster_url': posterUrl,
          'type': type,
          'year': year,
        },
        options: Options(
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
      );
      final data = response.data;
      if (data is Map && data.containsKey('in_watchlist')) {
        return data['in_watchlist'] == true;
      }
      throw const WatchlistException('Unexpected server reply. Please try again.');
    } on WatchlistException {
      rethrow;
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 401) {
        throw const WatchlistException('Your session expired. Please sign in again.');
      }
      if (code == 404) {
        throw const WatchlistException('Watchlist is not available on the server yet.');
      }
      if (code == 422) {
        throw const WatchlistException('This movie cannot be added right now.');
      }
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.connectionError) {
        throw const WatchlistException('No connection. Check your internet and try again.');
      }
      throw WatchlistException('Server error${code != null ? ' ($code)' : ''}. Please try again.');
    }
  }

  /// Removes a movie from the list (never re-adds it, unlike toggle). Returns true on success.
  Future<bool> removeFromWatchlist(int movieId) async {
    final token = await _authService.getUserToken();
    if (token == null || token.isEmpty) return false;

    try {
      await ApiClient.dio.delete(
        '${AuthService.laravelApiBase}/watchlist/$movieId',
        options: Options(
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}
