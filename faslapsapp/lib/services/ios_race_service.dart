import 'package:flutter/widgets.dart';
import 'race_socket_session.dart';
import 'tts_service.dart';

class IosRaceService with WidgetsBindingObserver {
  final listeners = <void Function(Object)>{};
  RaceSocketSession? _session;
  String? _pendingAddress;
  bool _paused = false;

  Future<void> start() async {
    if (_session != null) return;
    final session = RaceSocketSession(
      (event) {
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

  void send(Object command) {
    if (command is Map && command['type'] == 'connect' && _paused) {
      _pendingAddress = command['serverAddress'] as String;
      return;
    }
    if (command is Map && command['type'] == 'disconnect') {
      _pendingAddress = null;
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
  }
}
