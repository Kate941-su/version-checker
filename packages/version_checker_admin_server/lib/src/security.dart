import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

final _random = Random.secure();

List<int> _randomBytes(int n) => [
  for (var i = 0; i < n; i++) _random.nextInt(256),
];

/// UUID（版 4）。
String newUuid() {
  final b = _randomBytes(16);
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

bool isUuid(String s) => _uuid.hasMatch(s.toLowerCase());

/// トークンの種類。文字列の先頭（`vce_`・`vcd_`・`vcs_`）でわかるようにする。
enum TokenKind {
  /// 登録トークン（管理者が発行し、端末の登録に使う）。
  enroll('vce'),

  /// 端末トークン（登録のときに返し、レポートの送信に使う）。
  device('vcd'),

  /// 管理画面のログイン（Cookie）。
  session('vcs');

  const TokenKind(this.prefix);
  final String prefix;
}

/// `<種類>_<テナント ID（32 桁の 16 進）>_<乱数>` の形のトークン。
///
/// テナント ID を中に入れるのは、行単位セキュリティ（RLS）のもとで、トークンを
/// 探す前にどのテナントの行を見るかを決めるため。admin はトークンそのものではなく
/// [hashToken] の値だけを保存する。
String newToken(TokenKind kind, String tenantId) {
  final secret = base64Url.encode(_randomBytes(32)).replaceAll('=', '');
  return '${kind.prefix}_${tenantId.replaceAll('-', '')}_$secret';
}

/// [token] が [kind] の形なら、中のテナント ID（UUID の形）を返す。
String? tenantOfToken(String token, TokenKind kind) {
  // 乱数の部分（base64url）にも `_` が入るので、先頭の 2 つの区切りだけを見る。
  final head = '${kind.prefix}_';
  if (!token.startsWith(head) || token.length < head.length + 33 + 32) {
    return null;
  }
  final t = token.substring(head.length, head.length + 32);
  if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(t) ||
      token[head.length + 32] != '_') {
    return null;
  }
  return '${t.substring(0, 8)}-${t.substring(8, 12)}-${t.substring(12, 16)}-'
      '${t.substring(16, 20)}-${t.substring(20)}';
}

Uint8List hashToken(String token) =>
    Uint8List.fromList(sha256.convert(utf8.encode(token)).bytes);

/// パスワードのハッシュ（PBKDF2-HMAC-SHA256）。形は `pbkdf2-sha256$<回数>$<塩>$<値>`。
String hashPassword(String password, {int iterations = defaultIterations}) {
  final salt = _randomBytes(16);
  final dk = _pbkdf2(utf8.encode(password), salt, iterations);
  return 'pbkdf2-sha256\$$iterations\$${base64.encode(salt)}\$${base64.encode(dk)}';
}

/// PBKDF2 の回数。OWASP のすすめ（SHA-256 で 60 万回）より少ないが、Dart だけで
/// 計算するため、ログインが遅くなりすぎない値にしている。ログインの回数も制限する。
const defaultIterations = 210000;

bool verifyPassword(String password, String stored) {
  final parts = stored.split(r'$');
  if (parts.length != 4 || parts[0] != 'pbkdf2-sha256') return false;
  final iterations = int.tryParse(parts[1]);
  if (iterations == null || iterations < 1) return false;
  final salt = base64.decode(parts[2]);
  final expected = base64.decode(parts[3]);
  final actual = _pbkdf2(utf8.encode(password), salt, iterations);
  return constantTimeEquals(actual, expected);
}

bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// 長さ 32 バイト（SHA-256 の 1 ブロック分）の PBKDF2。
List<int> _pbkdf2(List<int> password, List<int> salt, int iterations) {
  final hmac = Hmac(sha256, password);
  var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
  final out = Uint8List.fromList(u);
  for (var i = 1; i < iterations; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < out.length; j++) {
      out[j] ^= u[j];
    }
  }
  return out;
}

/// 回数の制限（トークンバケット）。キーごとに [capacity] 回まで続けて使え、
/// [per] あたり [capacity] 回の速さで回復する。
class RateLimiter {
  RateLimiter({
    required this.capacity,
    required this.per,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final int capacity;
  final Duration per;
  final DateTime Function() _now;
  final _buckets = <String, ({double tokens, DateTime at})>{};

  /// 使えれば null、使えなければ待つ時間。
  Duration? take(String key) {
    final now = _now();
    final b = _buckets[key];
    final perMs = per.inMilliseconds / capacity;
    var tokens = b == null
        ? capacity.toDouble()
        : min(
            capacity.toDouble(),
            b.tokens + now.difference(b.at).inMilliseconds / perMs,
          );
    if (tokens < 1) {
      _buckets[key] = (tokens: tokens, at: now);
      return Duration(milliseconds: ((1 - tokens) * perMs).ceil());
    }
    tokens -= 1;
    _buckets[key] = (tokens: tokens, at: now);
    if (_buckets.length > 100000) _prune(now);
    return null;
  }

  void _prune(DateTime now) =>
      _buckets.removeWhere((_, b) => now.difference(b.at) > per);
}
