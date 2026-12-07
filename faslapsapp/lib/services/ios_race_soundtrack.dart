import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Optional, audible instrumental soundtrack for the iOS race experiment.
class IosRaceSoundtrack {
  IosRaceSoundtrack._();
  static final instance = IosRaceSoundtrack._();

  static const enabledKey = 'iosRaceSoundtrackEnabled';
  static const volumeKey = 'iosRaceSoundtrackVolume';

  AudioPlayer? _player;
  bool _raceActive = false;
  Future<void> _operations = Future<void>.value();

  Future<void> setRaceActive(bool active) {
    _raceActive = active;
    return refreshSettings();
  }

  Future<void> refreshSettings() {
    if (!Platform.isIOS) return Future<void>.value();
    // Serialize loading, starting, stopping and settings changes.
    _operations = _operations.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final enabled = prefs.getBool(enabledKey) ?? false;
        if (!_raceActive || !enabled) {
          await _disposePlayer();
          return;
        }

        final volume = (prefs.getDouble(volumeKey) ?? 0.25)
            .clamp(0.1, 1.0).toDouble();
        if (_player != null) {
          await _player!.setVolume(volume);
          return;
        }

        final player = AudioPlayer();
        _player = player;
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration(
          avAudioSessionCategory: AVAudioSessionCategory.playback,
          avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.mixWithOthers,
        ));
        await player.setAsset('assets/race_soundtrack.wav');
        await player.setLoopMode(LoopMode.one);
        await player.setVolume(volume);
        if (!_raceActive) {
          await _disposePlayer();
          return;
        }
        // play() completes when playback ends or is paused, not when it starts.
        // Do not block the serialized operations on a looping track.
        unawaited(player.play().catchError((Object error, StackTrace stack) {
          debugPrint('Race soundtrack playback failed: $error');
        }));
        debugPrint('iOS race soundtrack started');
      } catch (error) {
        debugPrint('Race soundtrack error: $error');
        try {
          await _disposePlayer();
        } catch (disposeError) {
          debugPrint('Race soundtrack cleanup error: $disposeError');
        }
      }
    });
    return _operations;
  }

  Future<void> _disposePlayer() async {
    final player = _player;
    _player = null;
    if (player == null) return;
    await player.dispose();
    debugPrint('iOS race soundtrack stopped');
  }
}
