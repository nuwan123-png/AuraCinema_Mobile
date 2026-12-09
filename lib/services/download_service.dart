import 'package:dio/dio.dart';
import '../core/api_client.dart';
import 'auth_service.dart';

/// The server said no to a download: [code] is `limit_reached` (Free quota used up) or
/// `login_required`. [message] is safe to show to the user.
class DownloadException implements Exception {
  final String message;
  final String code;
  final String? upgradeUrl;
  final DownloadQuota? quota;

  const DownloadException(
    this.message, {
    this.code = 'error',
    this.upgradeUrl,
    this.quota,
  });

  bool get isLimitReached => code == 'limit_reached';
  bool get needsLogin => code == 'login_required';

  @override
  String toString() => message;
}

class PlanInfo {
  final DownloadQuota quota;
  final String? upgradeUrl;
  const PlanInfo(this.quota, this.upgradeUrl);
}

class DownloadGrant {
  final String url;
  final DownloadQuota? quota;
  const DownloadGrant(this.url, this.quota);
}

/// Talks to the download gate. The movie API never contains a download link; a link is only
/// handed out here, for a signed-in account that is inside its Free quota (or on Premium).
class DownloadService {
  final AuthService _authService = AuthService();

  Future<Options> _options() async {
    final token = await _authService.getUserToken();
    if (token == null || token.isEmpty) {
      throw const DownloadException('Please sign in to download.', code: 'login_required');
    }
    return Options(
      headers: {'Accept': 'application/json', 'Authorization': 'Bearer $token'},
    );
  }

  /// Asks for the real link of one download button ([key] comes from the movie JSON).
  Future<DownloadGrant> request({required int movieId, required String key}) async {
    final options = await _options();
    try {
      final response = await ApiClient.dio.post(
        '${AuthService.laravelApiBase}/movies/$movieId/download',
        data: {'key': key},
        options: options,
      );
      final data = response.data;
      if (data is Map && (data['url']?.toString().isNotEmpty ?? false)) {
        return DownloadGrant(
          data['url'].toString(),
          data['downloads'] is Map
              ? DownloadQuota.fromMap(Map<String, dynamic>.from(data['downloads'] as Map))
              : null,
        );
      }
      throw const DownloadException('Download link is not available.');
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      final data = e.response?.data;
      final message = data is Map && data['message'] != null
          ? data['message'].toString()
          : 'Could not start the download. Please try again.';

      if (status == 401) {
        throw const DownloadException('Please sign in again to download.', code: 'login_required');
      }
      if (status == 403 && data is Map && data['code'] == 'limit_reached') {
        throw DownloadException(
          message,
          code: 'limit_reached',
          upgradeUrl: data['upgrade_url']?.toString(),
          quota: data['downloads'] is Map
              ? DownloadQuota.fromMap(Map<String, dynamic>.from(data['downloads'] as Map))
              : null,
        );
      }
      if (status == 429) {
        throw const DownloadException('Too many downloads at once. Wait a minute and try again.');
      }
      throw DownloadException(message);
    }
  }

  /// The signed-in account's plan and remaining downloads, or null (signed out / offline).
  Future<PlanInfo?> fetchPlan() async {
    try {
      final response = await ApiClient.dio.get(
        '${AuthService.laravelApiBase}/user/plan',
        options: await _options(),
      );
      final data = response.data;
      if (data is Map && data['downloads'] is Map) {
        return PlanInfo(
          DownloadQuota.fromMap(Map<String, dynamic>.from(data['downloads'] as Map)),
          data['upgrade_url']?.toString(),
        );
      }
    } catch (_) {}
    return null;
  }
}
