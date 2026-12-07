import 'dart:async';

import 'package:flutter/widgets.dart';
import 'ios_race_soundtrack.dart';
import 'race_socket_session.dart';
import 'tts_service.dart';

class IosRaceService with WidgetsBindingObserver {
  final listeners = <void Function(Object)>{};
  RaceSocketSession? _session;
  String? _pendingAddress;
  bool _paused = false;
  String? _soundtrackRaceId;
  Timer? _soundtrackReconnectGrace;
  final _soundtrack = IosRaceSoundtrack.instance;

  Future<void> start() async {
    if (_session != null) return;
    final session = RaceSocketSession(
      (event) {
        _handleSoundtrackEvent(event);
        for (final callback in listeners.toList()) {
          callback(event);
        }
      },
      pingInterval: const Duration(seconds: 15),
    );
    _session = session;
    WidgetsBinding.instance.addObserver(this);
    _paused = WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused;
    await session.loadSettings();
    try {
      await TtsService.instance.initializeTTS();
    } catch (e) {
      debugPrint('Race TTS initialization failed: $e');
    }
  }

  void _stopSoundtrack() {
    _soundtrackReconnectGrace?.cancel();
    _soundtrackReconnectGrace = null;
    unawaited(_soundtrack.setRaceActive(false));
  }

  void _handleSoundtrackEvent(Object event) {
    if (event is! Map) return;
    switch (event['type']) {
      case 'raceInfo':
        final info = event['raceInfo'];
        if (info is Map) {
          final id = info['raceID']?.toString();
          if (id != _soundtrackRaceId) {
            _soundtrackRaceId = id;
            _stopSoundtrack();
          }
        }
        break;
      case 'startRaceTimer':
        unawaited(_soundtrack.setRaceActive(true));
        break;
      case 'raceSync':
        final info = event['raceInfo'];
        if (info is Map) _soundtrackRaceId = info['raceID']?.toString();
        final state = event['raceState']?.toString().toLowerCase();
        // Keep the optional soundtrack playing through a race pause.
        if (state == 'running' || state == 'paused') {
          unawaited(_soundtrack.setRaceActive(true));
        } else {
          _stopSoundtrack();
        }
        break;
      case 'raceFinished':
        _stopSoundtrack();
        break;
      case 'connectionStatus':
        if (event['status'] == 'connected') {
          _soundtrackReconnectGrace?.cancel();
          _soundtrackReconnectGrace = null;
        } else if (event['status'] == 'disconnected') {
          // Allow brief automatic reconnections without interrupting music.
          _soundtrackReconnectGrace ??= Timer(const Duration(seconds: 30), () {
            _soundtrackReconnectGrace = null;
            unawaited(_soundtrack.setRaceActive(false));
          });
        }
        break;
    }
  }

  void send(Object command) {
    if (command is Map && command['type'] == 'connect' && _paused) {
      _pendingAddress = command['serverAddress'] as String;
      return;
    }
    if (command is Map && command['type'] == 'disconnect') {
      _pendingAddress = null;
      _soundtrackRaceId = null;
      _stopSoundtrack();
    }
    _session?.handleCommand(command);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _paused = true;
      // Keep the existing connection for the background audio experiment.
      // iOS may still suspend the app between spoken announcements.
      debugPrint('iOS race service: backgrounded; retaining socket');
    } else if (state == AppLifecycleState.resumed && _paused) {
      _paused = false;
      final address = _pendingAddress;
      _pendingAddress = null;
      debugPrint('iOS race service: resumed');
      if (address == null) {
        _session?.resume();
      } else {
        send({'type': 'connect', 'serverAddress': address});
      }
    }
  }

  Future<void> stop() async {
    WidgetsBinding.instance.removeObserver(this);
    _pendingAddress = null;
    final session = _session;
    _session = null;
    await session?.stop();
    _soundtrackRaceId = null;
    _stopSoundtrack();
    await _soundtrack.setRaceActive(false);
  }
}
