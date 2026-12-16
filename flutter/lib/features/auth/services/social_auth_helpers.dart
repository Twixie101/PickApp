import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

String generateAuthNonce() {
  final random = Random.secure();
  final values = List<int>.generate(32, (_) => random.nextInt(256));
  return base64Url.encode(values).replaceAll('=', '');
}

String sha256AuthNonce(String rawNonce) =>
    sha256.convert(utf8.encode(rawNonce)).toString();
