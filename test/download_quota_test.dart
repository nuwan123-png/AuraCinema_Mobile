import 'package:auracinema_mobile/services/auth_service.dart';
import 'package:auracinema_mobile/services/download_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DownloadQuota', () {
    test('free plan: shows how many downloads are left this month', () {
      final q = DownloadQuota.fromMap({
        'plan': 'free',
        'unlimited': false,
        'limit': 2,
        'used': 1,
        'remaining': 1,
        'period': 'month',
      });

      expect(q.unlimited, isFalse);
      expect(q.remaining, 1);
      expect(q.summaryText, 'Free: 1 of 2 downloads left this month');
    });

    test('lifetime free plan does not say "this month"', () {
      final q = DownloadQuota.fromMap({'limit': 2, 'remaining': 0, 'period': 'lifetime'});

      expect(q.summaryText, 'Free: 0 of 2 downloads left');
    });

    test('premium is unlimited', () {
      final q = DownloadQuota.fromMap({'plan': 'premium', 'unlimited': true, 'limit': null, 'remaining': null});

      expect(q.unlimited, isTrue);
      expect(q.summaryText, 'Premium: unlimited downloads');
    });

    test('numbers sent as strings are understood', () {
      final q = DownloadQuota.fromMap({'limit': '2', 'used': '2', 'remaining': '0'});

      expect(q.limit, 2);
      expect(q.used, 2);
      expect(q.remaining, 0);
    });
  });

  group('UserProfile plan fields', () {
    test('reads plan and quota from the login / profile JSON', () {
      final p = UserProfile.fromMap({
        'name': 'Kamal',
        'email': 'k@x.lk',
        'is_premium': true,
        'premium_until': '2027-01-01T00:00:00+00:00',
        'downloads': {'plan': 'premium', 'unlimited': true},
      });

      expect(p.isPremium, isTrue);
      expect(p.premiumUntil, startsWith('2027-01-01'));
      expect(p.downloads?.unlimited, isTrue);
    });

    test('an old server (no plan fields) is a free profile', () {
      final p = UserProfile.fromMap({'name': 'A', 'email': 'a@x.lk'});

      expect(p.isPremium, isFalse);
      expect(p.downloads, isNull);
    });
  });

  group('DownloadException', () {
    test('tells limit and login problems apart', () {
      const limit = DownloadException('Limit', code: 'limit_reached', upgradeUrl: 'https://wa.me/94');
      const login = DownloadException('Sign in', code: 'login_required');
      const other = DownloadException('Oops');

      expect(limit.isLimitReached, isTrue);
      expect(limit.needsLogin, isFalse);
      expect(login.needsLogin, isTrue);
      expect(other.isLimitReached, isFalse);
      expect(other.needsLogin, isFalse);
      expect(limit.toString(), 'Limit');
    });
  });
}
