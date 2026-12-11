// The wallet holds the payment key, so it is kept in Android's Keystore-backed secure storage.
// If secure storage is not available (for example in tests), it falls back to normal preferences.
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const FlutterSecureStorage _secure = FlutterSecureStorage();

Future<String?> loadWalletJson() async {
  try {
    final v = await _secure.read(key: 'wallet');
    if (v != null) return v;
  } catch (_) {}
  final p = await SharedPreferences.getInstance();
  final old = p.getString('wallet');
  if (old != null && await saveWalletJson(old)) {
    await p.remove('wallet'); // moved from plain preferences into secure storage
  }
  return old;
}

/// Returns true when it was written to secure storage.
Future<bool> saveWalletJson(String? json) async {
  try {
    if (json == null) {
      await _secure.delete(key: 'wallet');
    } else {
      await _secure.write(key: 'wallet', value: json);
    }
    (await SharedPreferences.getInstance()).remove('wallet');
    return true;
  } catch (_) {
    final p = await SharedPreferences.getInstance();
    if (json == null) {
      await p.remove('wallet');
    } else {
      await p.setString('wallet', json);
    }
    return false;
  }
}
