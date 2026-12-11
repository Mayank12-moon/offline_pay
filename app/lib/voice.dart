// Read-aloud. If the phone has no voice for a language (Odia often has none),
// nothing is spoken and the app still works with the text on screen.
import 'package:flutter_tts/flutter_tts.dart';
import 'i18n.dart';

final FlutterTts _tts = FlutterTts();



Future<void> speak(String text) async {
  if (!voiceOn.value) return;
  try {
    await _tts.stop();
    final loc = languages.firstWhere((x) => x.code == lang.value, orElse: () => languages.first);
    await _tts.setLanguage(loc.speech);
    await _tts.setSpeechRate(0.45);
    await _tts.speak(text);
  } catch (_) {
    // no voice installed: ignore, the screen text is still there
  }
}

Future<void> stopSpeaking() async {
  try {
    await _tts.stop();
  } catch (_) {}
}
