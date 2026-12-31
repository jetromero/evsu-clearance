import 'package:evsu_clearance/core/config/public_site.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Public site derives one reset destination and fails closed', () {
    expect(
      PublicSite.passwordResetUrl('https://staging.example.edu/'),
      'https://staging.example.edu/auth/reset-password',
    );
    expect(
      PublicSite.passwordResetUrl('https://production.example.edu'),
      'https://production.example.edu/auth/reset-password',
    );
    for (final value in [
      '',
      'http://untrusted.example',
      'https://user:password@example.edu',
      'https://example.edu/other',
      'https://example.edu?next=evil',
      'https://example.edu#token',
    ]) {
      expect(() => PublicSite.parse(value), throwsFormatException);
    }
  });
}
