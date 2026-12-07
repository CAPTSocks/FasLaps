import 'dart:async';
import 'dart:convert';
import 'package:faslapsapp/Models/race_finished.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/io.dart';

import 'package:faslapsapp/Models/lap_data.dart';
import 'package:faslapsapp/Models/race_info.dart';
import 'package:faslapsapp/services/tts_service.dart';
import 'package:faslapsapp/Models/fuel_data.dart';
import 'package:faslapsapp/Models/race_time.dart';

class RaceSocketSession {
  RaceSocketSession(this.emit, {this.pingInterval});
  final void Function(Object) emit;
  final Duration? pingInterval;
  Timer? _registrationTimer;
  WebSocketChannel? _socketChannel;
  StreamSubscription? _socketSubscription;

  final List<LapData> _raceHistory = [];

  final TtsService _ttsService = TtsService.instance;

  bool _shouldReconnect = false;
  String? _serverAddress;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  int _connectionGeneration = 0;
  String? _currentRaceId;

  bool _readLastLap = true;
  bool _readBestLap = true;
  bool _readAverageLap = true;
  bool _readFuel = true;

  Future<void> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();

    _readLastLap = prefs.getBool('readLastLap') ?? true;
    _readBestLap = prefs.getBool('readBestLap') ?? true;
    _readAverageLap = prefs.getBool('readAverageLap') ?? true;
    _readFuel = prefs.getBool('readFuel') ?? true;
  }

  void handleCommand(Object data) {
    if (data is! Map) return;

    final type = data['type'];

    switch (type) {
      case 'connect':
        final serverAddress = data['serverAddress'];

        if (serverAddress is String) {
          _connectToServer(serverAddress);
        }
        break;

      case 'disconnect':
        stop();
        break;

      case 'getRaceHistory':
        _sendRaceHistoryToMain();
        break;

      case 'ttsSettings':
        _readLastLap = data['lastLap'] ?? true;
        _readBestLap = data['bestLap'] ?? true;
        _readAverageLap = data['averageLap'] ?? true;
        _readFuel = data['fuel'] ?? true;

        print(
          "TTS settings updated: "
          "Last Lap=$_readLastLap, "
          "Best Lap=$_readBestLap, "
          "Average Lap=$_readAverageLap, "
          "Fuel=$_readFuel",
        );
        break;

      case 'pauseRace':
        _pauseRace();
        break;
      default:
        print("Unknown background command: $type");
        break;
    }
  }

  void _sendRaceHistoryToMain() {
    final historyJson = _raceHistory.map((lap) => lap.toJson()).toList();

    emit({
      'type': 'raceHistory',
      'history': historyJson,
    });

    print(
      "Sent ${historyJson.length} laps "
      "to Flutter UI",
    );
  }

  void _connectToServer(String serverAddress) {
    final address = serverAddress.trim();
    if (address.isEmpty) return;
    if (_serverAddress != address) {
      _releaseConnection();
      _raceHistory.clear();
      _currentRaceId = null;
      _reconnectAttempt = 0;
    }
    _serverAddress = address;
    _shouldReconnect = true;
    _reconnectTimer?.cancel();
    unawaited(_openConnection());
  }

  Future<void> _close(WebSocketChannel? socket, StreamSubscription? sub) async {
    try {
      await sub?.cancel();
    } finally {
      await socket?.sink.close();
    }
  }

  Future<void> _releaseConnection() {
    _connectionGeneration++;
    _registrationTimer?.cancel();
    _reconnectTimer?.cancel();
    final closing = _close(_socketChannel, _socketSubscription);
    _socketChannel = null;
    _socketSubscription = null;
    return closing.catchError((Object e) { print('Socket close: $e'); });
  }

  void suspend() {
    _shouldReconnect = false;
    _releaseConnection();
    emit({'type': 'connectionStatus', 'status': 'disconnected'});
  }

  void resume() {
    if (_serverAddress == null) return;
    _shouldReconnect = true;
    // Preserve a live or in-progress socket. If disconnected, retry now
    // rather than waiting for a backgrounded reconnect timer.
    if (_socketChannel != null) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    unawaited(_openConnection());
  }

  Future<void> stop() {
    _serverAddress = null;
    _shouldReconnect = false;
    final closing = _releaseConnection();
    emit({'type': 'connectionStatus', 'status': 'disconnected'});
    return closing;
  }

  Future<void> _openConnection() async {
    final address = _serverAddress;
    if (!_shouldReconnect || address == null || _socketChannel != null) return;
    final generation = ++_connectionGeneration;
    emit({'type': 'connectionStatus',
      'status': _reconnectAttempt == 0 ? 'connecting' : 'reconnecting'});
    try {
      final uri = address.contains('://')
          ? Uri.parse(address)
          : Uri(scheme: 'ws', host: address, port: 5000, path: '/mobile');
      // Only iOS opts into ping/pong health checks for this experiment.
      final channel = pingInterval == null
          ? WebSocketChannel.connect(uri)
          : IOWebSocketChannel.connect(uri, pingInterval: pingInterval);
      _socketChannel = channel;
      _socketSubscription = channel.stream.listen((event) {
        if (generation == _connectionGeneration && event is String) {
          _receiveJSONString(event);
        }
      }, onDone: () => _connectionLost(generation), onError: (Object error) {
        print('Race socket: $error');
        _connectionLost(generation);
      }, cancelOnError: true);
      await channel.ready.timeout(const Duration(seconds: 10));
      final prefs = await SharedPreferences.getInstance();
      if (generation != _connectionGeneration) return;
      final token = prefs.getString(_tokenKey(address)) ?? '';
      _registrationTimer = Timer(const Duration(seconds: 10),
          () => _connectionLost(generation));
      channel.sink.add(jsonEncode({
        'type': 'registration',
        'firstName': prefs.getString('firstName') ?? '',
        'lastName': prefs.getString('lastName') ?? '',
        'pin': prefs.getString('pin') ?? '',
        if (token.isNotEmpty) 'resumeToken': token,
      }));
    } catch (e) {
      print('Race connection failed: $e');
      _connectionLost(generation);
    }
  }

  String _tokenKey(String address) {
    final uri = Uri.tryParse(address);
    // Retain the existing preference key for the original FasLaps endpoint.
    final original = uri != null && uri.scheme == 'ws' && uri.port == 5000 &&
        uri.path == '/mobile' && !uri.hasQuery;
    return 'raceResumeToken_${original ? uri!.host : address}';
  }

  void _connectionLost(int generation) {
    if (generation != _connectionGeneration) return;
    _releaseConnection();
    emit({'type': 'connectionStatus', 'status': 'disconnected'});
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (!_shouldReconnect || _serverAddress == null ||
        _reconnectTimer?.isActive == true) return;

    // Exponential backoff: 2, 4, 8, 16, 30, 30... seconds.
    final seconds = _reconnectAttempt >= 4
        ? 30
        : 2 * (1 << _reconnectAttempt);
    _reconnectAttempt++;
    print('Retrying WebSocket in $seconds seconds');
    _reconnectTimer = Timer(Duration(seconds: seconds), () {
      _reconnectTimer = null;
      unawaited(_openConnection());
    });
  }

  Future<void> _handleSessionIdentity(Map<String, dynamic> data) async {
    final token = data['resumeToken'];
    final address = _serverAddress;
    final generation = _connectionGeneration;
    if (token is! String || token.isEmpty || address == null) return;
    _registrationTimer?.cancel();
    final prefs = await SharedPreferences.getInstance();
    if (generation != _connectionGeneration) return;
    await prefs.setString(_tokenKey(address), token);
    if (generation != _connectionGeneration) return;
    _reconnectAttempt = 0;
    emit({'type': 'connectionStatus', 'status': 'connected'});
  }

  void _pauseRace() {
    if (_socketChannel == null) {
      print("Cannot pause race: WebSocket is not connected.");
      return;
    }

    final pauseMessage = {"type": "pauseRace"};

    final json = jsonEncode(pauseMessage);

    _socketChannel!.sink.add(json);

    print("Pause race command sent: $json");
  }

  void _receiveJSONString(String jsonString) {
    try {

      // The test server also sends a legacy plain-text CLIENT_ID message.
      if (jsonString.startsWith('CLIENT_ID:')) return;
      final Map<String, dynamic> jsonData = jsonDecode(jsonString);

      final String? messageType = jsonData['type'];

      if (messageType == null) {
        print("Received JSON without a type.");
        return;
      }

      switch (messageType) {
        case 'sessionIdentity':
          unawaited(_handleSessionIdentity(jsonData));
          break;

        case 'notification':
          emit({
            'type': 'serverNotification',
            'notification': jsonData,
          });
          break;

        case 'raceSync':
          _handleRaceSync(jsonData);
          break;

        case 'lapData':
          _handleLapData(jsonData);
          break;

        case 'raceInfo':
          _handleRaceInfo(jsonData);
          break;

        case 'fuelData':
          _handleFuelData(jsonData);
          break;

        case 'pauseRace':
          emit({'type': 'pauseRace'});
          break;

        case 'unpauseRace':
          emit({'type': 'unpauseRace'});
          break;

        case 'startRaceTimer':
          _handleStartTime(jsonData);
          break;

        case 'raceFinished':
          _handleFinishRace(jsonData);
          break;

        default:
          print("Unknown message type received: $messageType");
          break;
      }
    } catch (e, stack) {
      print("JSON Error:");
      print(e);
      print(stack);
    }
  }

  // Replaces the background service's history without replaying old lap TTS.
  // The UI must also handle the forwarded raceSync event atomically.
  void _handleRaceSync(Map<String, dynamic> data) {
    try {
      final rawInfo = data['raceInfo'];
      if (rawInfo is! Map) {
        print('Ignoring raceSync without raceInfo');
        return;
      }

      final raceInfoJson = Map<String, dynamic>.from(rawInfo);
      // raceSync already carries raceInfo. Do not forward an additional
      // raceInfo event, since it could asynchronously reset the UI snapshot.
      final incomingRaceId = raceInfoJson['raceID']?.toString();
      if (incomingRaceId != null && incomingRaceId != _currentRaceId) {
        _currentRaceId = incomingRaceId;
        _raceHistory.clear();
      }

      final rawLaps = data['laps'];
      if (rawLaps is! List) {
        print('Ignoring raceSync without laps list');
        return;
      }

      final restored = <LapData>[];
      for (final item in rawLaps) {
        if (item is! Map) continue;
        restored.add(LapData.fromJson(Map<String, dynamic>.from(item)));
      }
      restored.sort((a, b) => a.lapNumber.compareTo(b.lapNumber));

      _raceHistory
        ..clear()
        ..addAll(restored);

      emit({
        ...data,
        'type': 'raceSync',
        'raceInfo': raceInfoJson,
        'laps': restored.map((lap) => lap.toJson()).toList(),
      });

      print('Restored ${restored.length} historical laps (no TTS).');
    } catch (e, stack) {
      print('Error applying raceSync: $e');
      print(stack);
    }
  }

  void _handleLapData(Map<String, dynamic> jsonData) async {
    try {
      final lapData = LapData.fromJson(jsonData);

      if (_raceHistory.any((lap) => lap.lapNumber == lapData.lapNumber)) {
        print('Ignoring duplicate lap ${lapData.lapNumber}');
        return;
      }
      _raceHistory.add(lapData);

      emit({
        'type': 'lapData',
        'lapData': lapData.toJson(),
      });

      // Calculate the average lap.
      final averageLap =
          _raceHistory
              .map((lap) => lap.lapTimeSeconds)
              .reduce((a, b) => a + b) /
          _raceHistory.length;

      final bestLap = _raceHistory
          .map((lap) => lap.lapTimeSeconds)
          .reduce((a, b) => a < b ? a : b);

      await _ttsService.announceLapStats(
        lap: lapData,
        bestLap: bestLap,
        averageLap: averageLap,
        readLastLap: _readLastLap,
        readBestLap: _readBestLap,
      );
    } catch (e, stack) {
      print("Error handling lap data:");
      print(e);
      print(stack);
    }
  }

  void _handleRaceInfo(Map<String, dynamic> jsonData) {
    try {
      final raceInfo = RaceInfo.fromJson(jsonData);
      final incomingRaceId = jsonData['raceID']?.toString();
      if (incomingRaceId != null && incomingRaceId != _currentRaceId) {
        _raceHistory.clear();
        _currentRaceId = incomingRaceId;
      }

      emit({
        'type': 'raceInfo',
        'raceInfo': raceInfo.toJson(),
      });
    } catch (e, stack) {
      print("Error handling race info:");
      print(e);
      print(stack);
    }
  }

  void _handleFuelData(Map<String, dynamic> jsonData) async {
    try {
      final fuelData = FuelData.fromJson(jsonData);

      emit({
        'type': 'fuelData',
        'fuelData': fuelData.toJson(),
      });

      if (_readFuel) {
        await _ttsService.announceFuel(fuelData.fuelLevel);
      }
    } catch (e, stack) {
      print("Error handling fuel data:");
      print(e);
      print(stack);
    }
  }

  void _handleStartTime(Map<String, dynamic> jsonData) {
    try {
      final receivedAt = DateTime.now();

      print(
        '[TIMER DEBUG] Background received start command at '
        '${receivedAt.toIso8601String()}',
      );

      final raceTime = RaceTime.fromJson(jsonData);

      print(
        '[TIMER DEBUG] Parsed start time: '
        '${raceTime.startTime.toIso8601String()}',
      );

      final message = {...raceTime.toJson(), 'type': 'startRaceTimer'};

      print(
        '[TIMER DEBUG] Sending start command to UI at '
        '${DateTime.now().toIso8601String()}',
      );

      emit(message);
    } catch (e, stack) {
      print("Error handling start race time: $e");
      print(stack);
    }
  }

  void _handleFinishRace(Map<String, dynamic> jsonData) {
    try {
      final raceFinished = RaceFinished.fromJson(jsonData);

      final message = {...raceFinished.toJson(), 'type': 'raceFinished'};

      emit(message);

      print('Race finished message forwarded to UI: $message');
    } catch (e, stack) {
      print('Error handling race finished info:');
      print(e);
      print(stack);
    }
  }
}
