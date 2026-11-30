import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'ios_race_service.dart';
import 'race_socket_session.dart';

@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(RaceTaskHandler());
}

class RaceTaskHandler extends TaskHandler {
  final _session = RaceSocketSession(FlutterForegroundTask.sendDataToMain);

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    WidgetsFlutterBinding.ensureInitialized();
    await _session.loadSettings();
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await _session.stop();
  }

  @override
  void onNotificationButtonPressed(String id) {
    if (id == 'stop') FlutterForegroundTask.stopService();
  }

  @override
  void onReceiveData(Object data) => _session.handleCommand(data);
}

class BackgroundRaceService {
  static final _ios = IosRaceService();

  static void addListener(void Function(Object) callback) {
    if (Platform.isIOS) {
      _ios.listeners.add(callback);
    } else {
      FlutterForegroundTask.addTaskDataCallback(callback);
    }
  }

  static void removeListener(void Function(Object) callback) {
    if (Platform.isIOS) {
      _ios.listeners.remove(callback);
    } else {
      FlutterForegroundTask.removeTaskDataCallback(callback);
    }
  }

  static void _send(Object command) {
    if (Platform.isIOS) {
      _ios.send(command);
    } else {
      FlutterForegroundTask.sendDataToTask(command);
    }
  }

  static Future<void> requestPermissions() async {
    if (Platform.isIOS) return;
    final permission =
        await FlutterForegroundTask.checkNotificationPermission();

    if (permission != NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }
  }

  static Future<void> start() async {
    if (Platform.isIOS) return _ios.start();
    if (await FlutterForegroundTask.isRunningService) {
      print("FasLaps background service is already running.");
      return;
    }

    final result = await FlutterForegroundTask.startService(
      serviceId: 100,
      notificationTitle: 'FasLaps Race',
      notificationText: 'Race monitoring is active.',
      callback: startCallback,
    );

    print("Foreground service result: $result");
  }

  static void pauseRace() {
    _send({'type': 'pauseRace'});
  }

  static void setTTSSettings({
    required bool lastLap,
    required bool bestLap,
    required bool averageLap,
    required bool fuel,
  }) {
    _send({
      'type': 'ttsSettings',
      'lastLap': lastLap,
      'bestLap': bestLap,
      'averageLap': averageLap,
      'fuel': fuel,
    });
  }

  static void sendServerAddress(String serverAddress) {
    _send({
      'type': 'connect',
      'serverAddress': serverAddress,
    });
  }

  static void disconnect() {
    _send({'type': 'disconnect'});
  }

  static void requestRaceHistory() {
    _send({'type': 'getRaceHistory'});
  }

  static Future<void> stop() async {
    if (Platform.isIOS) {
      await _ios.stop();
      return;
    }
    final result = await FlutterForegroundTask.stopService();

    print("Foreground service stop result: $result");
  }
}
