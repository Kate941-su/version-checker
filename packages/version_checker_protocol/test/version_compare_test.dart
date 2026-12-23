import 'package:test/test.dart';
import 'package:version_checker_protocol/version_checker_protocol.dart';

void main() {
  group('compareVersions', () {
    test('数字として比べる', () {
      expect(compareVersions('1.10.0', '1.9.9'), greaterThan(0));
      expect(compareVersions('v2.0', '2.0'), 0);
      expect(compareVersions('1.2.3', '1.2.3_1'), lessThan(0));
    });
    test('プレリリースは正式版より古い', () {
      expect(compareVersions('1.0.0rc1', '1.0.0'), lessThan(0));
      expect(compareVersions('1.0.0-beta.2', '1.0.0'), lessThan(0));
    });
    test('Debian の epoch', () {
      expect(compareVersions('1:1.0', '2.0'), greaterThan(0));
    });
  });
}
