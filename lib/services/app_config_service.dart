import 'dart:convert';
import 'package:http/http.dart' as http;
import 'auth_service.dart';

/// The "how to add an ad blocker" tutorial video published by the website.
class AdblockTutorial {
  final String url;
  final String? posterUrl;

  const AdblockTutorial({required this.url, this.posterUrl});
}

/// Public settings from the website (no login needed).
class AppConfigService {
  static AdblockTutorial? _cached;
  static DateTime? _cachedAt;

  /// Returns the tutorial, or null when none is published (or the site cannot be reached).
  /// Remembered for 5 minutes so every movie page does not call the server again.
  Future<AdblockTutorial?> fetchAdblockTutorial() async {
    final at = _cachedAt;
    if (at != null && DateTime.now().difference(at) < const Duration(minutes: 5)) {
      return _cached;
    }

    try {
      final response = await http
          .get(Uri.parse('${AuthService.laravelApiBase}/app-config'))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;

      final decoded = json.decode(response.body);
      final tutorial = decoded is Map<String, dynamic> ? decoded['adblock_tutorial'] : null;

      AdblockTutorial? result;
      if (tutorial is Map<String, dynamic>) {
        final url = (tutorial['url'] ?? '').toString();
        final poster = (tutorial['poster'] ?? '').toString();
        if (url.isNotEmpty) {
          result = AdblockTutorial(
            url: url,
            posterUrl: poster.isEmpty ? null : poster,
          );
        }
      }

      _cached = result;
      _cachedAt = DateTime.now();
      return result;
    } catch (_) {
      return null;
    }
  }
}
