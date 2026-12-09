import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../core/api_client.dart';

/// The signed-in (normal) user shown on the profile screen.
/// What the account may download: Free = a few titles (per month), Premium = unlimited.
class DownloadQuota {
  final bool isPremium;
  final int? limit;
  final int used;
  final int? remaining;
  final String period; // "month" or "lifetime"

  const DownloadQuota({
    this.isPremium = false,
    this.limit,
    this.used = 0,
    this.remaining,
    this.period = 'month',
  });

  bool get unlimited => isPremium;

  factory DownloadQuota.fromMap(Map<String, dynamic> map) {
    int? asInt(dynamic v) => v == null ? null : int.tryParse(v.toString());
    return DownloadQuota(
      isPremium: map['unlimited'] == true || map['plan'] == 'premium',
      limit: asInt(map['limit']),
      used: asInt(map['used']) ?? 0,
      remaining: asInt(map['remaining']),
      period: map['period']?.toString() ?? 'month',
    );
  }

  /// "Premium: unlimited downloads" or "Free: 1 of 2 downloads left this month".
  String get summaryText {
    if (isPremium) return 'Premium: unlimited downloads';
    final left = remaining ?? 0;
    final total = limit ?? 0;
    final when = period == 'month' ? ' this month' : '';
    return 'Free: $left of $total downloads left$when';
  }
}

class UserProfile {
  final String name;
  final String email;
  final String bio;
  final String avatarUrl;
  final bool isPremium;
  final String? premiumUntil;
  final DownloadQuota? downloads;

  const UserProfile({
    required this.name,
    required this.email,
    this.bio = '',
    this.avatarUrl = '',
    this.isPremium = false,
    this.premiumUntil,
    this.downloads,
  });

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    return UserProfile(
      name: (map['name'] ?? '').toString(),
      email: (map['email'] ?? '').toString(),
      bio: (map['bio'] ?? '').toString(),
      avatarUrl: (map['avatar_url'] ?? '').toString(),
      isPremium: map['is_premium'] == true,
      premiumUntil: map['premium_until']?.toString(),
      downloads: map['downloads'] is Map
          ? DownloadQuota.fromMap(Map<String, dynamic>.from(map['downloads'] as Map))
          : null,
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'email': email,
        'bio': bio,
        'avatar_url': avatarUrl,
        'is_premium': isPremium,
        'premium_until': premiumUntil,
      };
}

class AuthService {
  // Admin token (admin screens use this)
  static const String _adminTokenKey = 'admin_auth_token';

  // Normal user account
  static const String _userTokenKey = 'user_auth_token';
  static const String _userProfileKey = 'user_profile_json';

  static const String laravelApiBase = 'https://auracinema.duckdns.org/api/v1';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  // =========================================================
  // 1. ADMIN AUTH (unchanged behaviour)
  // =========================================================

  Future<String> login({
    required String email,
    required String password,
  }) async {
    final response = await ApiClient.dio.post(
      '$laravelApiBase/auth/login',
      data: {
        'email': email,
        'password': password,
      },
    );

    final token =
        response.data is Map ? response.data['token']?.toString() : null;

    if (token == null || token.isEmpty) {
      throw Exception('Server එකෙන් valid token එකක් ලැබුණේ නෑ.');
    }

    await _storage.write(key: _adminTokenKey, value: token);
    return token;
  }

  Future<String?> getToken() async {
    return _storage.read(key: _adminTokenKey);
  }

  Future<bool> isLoggedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }

  Future<void> logout() async {
    await _storage.delete(key: _adminTokenKey);
  }

  // =========================================================
  // 2. NORMAL USER ACCOUNT (register / login / profile)
  // =========================================================

  Future<UserProfile> registerUser({
    required String name,
    required String email,
    required String password,
  }) async {
    try {
      final response = await ApiClient.dio.post(
        '$laravelApiBase/user/register',
        data: {
          'name': name,
          'email': email,
          'password': password,
        },
        options: Options(headers: {'Accept': 'application/json'}),
      );
      return await _saveUserSession(
        response.data,
        fallback: {'name': name, 'email': email},
      );
    } catch (e) {
      throw Exception(_extractErrorMessage(e, 'Account එක හදන්න බැරි වුණා.'));
    }
  }

  Future<UserProfile> loginUser({
    required String email,
    required String password,
  }) async {
    try {
      final response = await ApiClient.dio.post(
        '$laravelApiBase/user/login',
        data: {
          'email': email,
          'password': password,
        },
        options: Options(headers: {'Accept': 'application/json'}),
      );
      return await _saveUserSession(
        response.data,
        fallback: {'name': '', 'email': email},
      );
    } catch (e) {
      throw Exception(_extractErrorMessage(e, 'Email හෝ Password වැරදියි.'));
    }
  }

  /// Reads token + user from the server response and stores them securely.
  Future<UserProfile> _saveUserSession(
    dynamic data, {
    required Map<String, dynamic> fallback,
  }) async {
    final token = data is Map ? data['token']?.toString() : null;
    final userMap = data is Map && data['user'] is Map
        ? Map<String, dynamic>.from(data['user'] as Map)
        : fallback;

    if (token == null || token.isEmpty) {
      throw Exception('Server එකෙන් valid token එකක් ලැබුණේ නෑ.');
    }

    final user = UserProfile.fromMap(userMap);
    await _storage.write(key: _userTokenKey, value: token);
    await _storage.write(key: _userProfileKey, value: jsonEncode(user.toMap()));
    return user;
  }

  Future<String?> getUserToken() async {
    return _storage.read(key: _userTokenKey);
  }

  Future<bool> isUserLoggedIn() async {
    final token = await getUserToken();
    return token != null && token.isNotEmpty;
  }

  Future<UserProfile?> getCurrentUser() async {
    final raw = await _storage.read(key: _userProfileKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return UserProfile.fromMap(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> logoutUser() async {
    final token = await getUserToken();
    if (token != null && token.isNotEmpty) {
      try {
        await ApiClient.dio.post(
          '$laravelApiBase/user/logout',
          options: Options(
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
            },
          ),
        );
      } catch (_) {}
    }
    await _storage.delete(key: _userTokenKey);
    await _storage.delete(key: _userProfileKey);
  }

  // =========================================================
  // 3. EDIT PROFILE (name, bio, picture, password)
  // =========================================================

  Future<Options> _userOptions({bool slow = false}) async {
    final token = await getUserToken();
    if (token == null || token.isEmpty) {
      throw Exception('Please sign in again.');
    }
    return Options(
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      },
      sendTimeout: slow ? const Duration(seconds: 60) : null,
      receiveTimeout: slow ? const Duration(seconds: 60) : null,
    );
  }

  /// Saves the `user` object from a profile response and returns it.
  Future<UserProfile> _saveUserFromResponse(dynamic data) async {
    if (data is! Map || data['user'] is! Map) {
      throw Exception('Unexpected answer from the server.');
    }
    final user = UserProfile.fromMap(
      Map<String, dynamic>.from(data['user'] as Map),
    );
    await _storage.write(key: _userProfileKey, value: jsonEncode(user.toMap()));
    return user;
  }

  /// Fresh copy of the profile from the server (null when offline / signed out).
  Future<UserProfile?> refreshProfile() async {
    try {
      final response = await ApiClient.dio.get(
        '$laravelApiBase/user/profile',
        options: await _userOptions(),
      );
      return await _saveUserFromResponse(response.data);
    } catch (_) {
      return null;
    }
  }

  Future<UserProfile> updateProfile({
    required String name,
    required String bio,
  }) async {
    try {
      final response = await ApiClient.dio.put(
        '$laravelApiBase/user/profile',
        data: {'name': name, 'bio': bio},
        options: await _userOptions(),
      );
      return await _saveUserFromResponse(response.data);
    } catch (e) {
      throw Exception(_extractErrorMessage(e, 'Profile එක save කරන්න බැරි වුණා.'));
    }
  }

  Future<UserProfile> uploadAvatar(String filePath) async {
    try {
      final response = await ApiClient.dio.post(
        '$laravelApiBase/user/avatar',
        data: FormData.fromMap({
          'avatar': await MultipartFile.fromFile(
            filePath,
            filename: 'avatar.jpg',
          ),
        }),
        options: await _userOptions(slow: true),
      );
      return await _saveUserFromResponse(response.data);
    } catch (e) {
      throw Exception(_extractErrorMessage(e, 'Photo එක upload කරන්න බැරි වුණා.'));
    }
  }

  Future<UserProfile> removeAvatar() async {
    try {
      final response = await ApiClient.dio.delete(
        '$laravelApiBase/user/avatar',
        options: await _userOptions(),
      );
      return await _saveUserFromResponse(response.data);
    } catch (e) {
      throw Exception(_extractErrorMessage(e, 'Photo එක remove කරන්න බැරි වුණා.'));
    }
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmation,
  }) async {
    try {
      await ApiClient.dio.put(
        '$laravelApiBase/user/password',
        data: {
          'current_password': currentPassword,
          'password': newPassword,
          'password_confirmation': confirmation,
        },
        options: await _userOptions(),
      );
    } catch (e) {
      throw Exception(_extractErrorMessage(e, 'Password එක change කරන්න බැරි වුණා.'));
    }
  }

  String _extractErrorMessage(Object error, String fallback) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map) {
        if (data['errors'] is Map && (data['errors'] as Map).isNotEmpty) {
          final firstFieldErrors = (data['errors'] as Map).values.first;
          if (firstFieldErrors is List && firstFieldErrors.isNotEmpty) {
            return firstFieldErrors.first.toString();
          }
        }
        if (data['message'] != null) {
          return data['message'].toString();
        }
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.connectionError) {
        return 'Internet සම්බන්ධතාවය පරීක්ෂා කර නැවත උත්සාහ කරන්න.';
      }
    } else if (error is Exception) {
      // Our own "no token" message from _saveUserSession.
      return error.toString().replaceFirst('Exception: ', '');
    }
    return fallback;
  }
}