import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

/// Owns the app's sole player and serializes background audio initialization.
class QuranAudioService {
  QuranAudioService._();

  static final QuranAudioService instance = QuranAudioService._();

  AudioPlayer? _player;

  AudioPlayer get player => _player ??= AudioPlayer();

  bool get isPlaying => _player?.playing ?? false;
  Future<void>? _initialization;

  Future<void> initialize() async {
    final initialization = _initialization ??= JustAudioBackground.init(
      androidNotificationChannelId: 'com.devolio.app.mubin.channel.audio',
      androidNotificationChannelName: 'Quran Audio',
      androidNotificationOngoing: true,
      androidNotificationIcon: 'mipmap/launcher_icon',
    );
    try {
      await initialization;
    } catch (_) {
      if (identical(_initialization, initialization)) {
        _initialization = null;
      }
      rethrow;
    }
  }
}
