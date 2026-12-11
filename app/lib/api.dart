import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'core.dart';

/// Calls the Offline Pay server. Throws PaymentError with a readable message.
Future<Map<String, dynamic>> callApi(String base, String method, String path,
    [Map<String, dynamic>? body, String? token]) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final root = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final uri = Uri.parse('$root$path');
    final req = method == 'GET'
        ? await client.getUrl(uri)
        : await client.postUrl(uri);
    if (token != null) req.headers.set('Authorization', 'Bearer $token');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close().timeout(const Duration(seconds: 30));
    final text = await res.transform(utf8.decoder).join();
    final decoded = jsonDecode(text);
    if (res.statusCode != 200) {
      final detail = decoded is Map ? decoded['detail'] : null;
      throw PaymentError(detail is String ? detail : 'Server error ${res.statusCode}');
    }
    return Map<String, dynamic>.from(decoded as Map);
  } on PaymentError {
    rethrow;
  } on SocketException {
    throw PaymentError(
        'Cannot reach the server. Is it running, and are both on the same Wi-Fi?');
  } on TimeoutException {
    throw PaymentError('The server took too long to answer');
  } catch (_) {
    throw PaymentError('Network problem or unexpected answer from the server');
  } finally {
    client.close();
  }
}
