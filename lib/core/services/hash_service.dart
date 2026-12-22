import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// Cryptographic hashing helpers for duplicate detection and text checksums.
abstract final class HashService {
  /// Computes SHA-256 hex digest of raw bytes inside a background isolate when large.
  static Future<String> sha256Bytes(Uint8List bytes) async {
    if (bytes.length > 256 * 1024 && !kIsWeb) {
      return compute(_sha256BytesSync, bytes);
    }
    return _sha256BytesSync(bytes);
  }

  static String _sha256BytesSync(Uint8List bytes) {
    return sha256.convert(bytes).toString();
  }

  /// Streaming SHA-256 digest of a file on disk to avoid loading huge files into RAM.
  static Future<String> sha256File(String filePath) async {
    final file = File(filePath);
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  static String md5Text(String input) => md5.convert(utf8.encode(input)).toString();
  static String sha1Text(String input) => sha1.convert(utf8.encode(input)).toString();
  static String sha256Text(String input) =>
      sha256.convert(utf8.encode(input)).toString();
}
