// MQTT 实现：把「假硬件」换成真正的网络收发
//
// 连公共 broker（broker.emqx.io:1883），订阅上报 topic 收温度，
// 向指令 topic 发布 {cmd, value}。配套的虚拟设备脚本在 tools/virtual_device.dart，
// 电脑上跑起来就相当于接了一台真空调。
//
// 在线状态由两件事判定：连接建立 / 断开，以及心跳超时（超过 12 秒没收到上报）。
// 这样拔掉网线或停掉虚拟设备，界面都能真实地变成离线态。
//
// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:convert';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import 'device_service.dart';

class MqttDeviceService implements DeviceService {
  MqttDeviceService({
    this.broker = 'broker.emqx.io',
    this.port = 1883,
    this.topicPrefix = 'aircon/living_room',
    this.heartbeatTimeout = const Duration(seconds: 12),
  }) {
    _client = MqttServerClient.withPort(broker, _clientId, port)
      ..logging(on: false)
      ..keepAlivePeriod = 20
      ..autoReconnect = true
      ..resubscribeOnAutoReconnect = true;
    _client.onConnected = _handleConnected;
    _client.onDisconnected = () => _emitOnline(false);
  }

  /// 公共 broker，生产环境换成自己的 EMQX 或云 IoT 平台
  final String broker;
  final int port;

  /// topic 前缀，上报与指令分别拼 /report 和 /cmd
  final String topicPrefix;

  /// 超过这个时间没收到上报，判定设备离线
  final Duration heartbeatTimeout;

  late final MqttServerClient _client;
  final StreamController<DeviceReport> _controller =
      StreamController<DeviceReport>.broadcast();
  final StreamController<bool> _onlineController =
      StreamController<bool>.broadcast();

  Timer? _heartbeatTimer;
  DateTime? _lastMessageAt;
  bool _online = false;
  bool _started = false;
  bool _disposed = false;

  String get _reportTopic => '$topicPrefix/report';
  String get _cmdTopic => '$topicPrefix/cmd';

  /// 每次启动用随机 clientId，避免和别的客户端撞车被踢下线
  String get _clientId =>
      'flutter_ac_${DateTime.now().millisecondsSinceEpoch}';

  @override
  void connect() {
    if (_disposed || _started) return;
    _started = true;

    // 心跳检查：定时看最近一次上报的时间，超时就判离线
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      final last = _lastMessageAt;
      if (last != null && DateTime.now().difference(last) > heartbeatTimeout) {
        _emitOnline(false);
      }
    });

    unawaited(_connect());
  }

  Future<void> _connect() async {
    try {
      await _client.connect();
    } catch (e) {
      // 常见原因：网络不通、broker 拒绝、clientId 冲突
      print('[Log] MQTT 连接失败：$e');
      _client.disconnect();
      _emitOnline(false);
      return;
    }

    if (_client.connectionStatus?.state != MqttConnectionState.connected) {
      print('[Log] MQTT 连接失败：${_client.connectionStatus?.state}');
      _emitOnline(false);
      return;
    }

    _handleConnected();
  }

  void _handleConnected() {
    if (_subscribed) return;
    _subscribed = true;

    print('[Log] MQTT 已连接：$broker:$port');
    _client.subscribe(_reportTopic, MqttQos.atLeastOnce);

    final updates = _client.updates;
    if (updates != null) {
      updates.listen(_handleMessages);
    }

    // 刚连上还没有数据，先乐观地标记在线，等心跳兜底
    _emitOnline(true);
  }

  bool _subscribed = false;

  void _handleMessages(List<MqttReceivedMessage<MqttMessage>> messages) {
    for (final message in messages) {
      final publish = message.payload as MqttPublishMessage;
      final text = MqttPublishPayload.bytesToStringAsString(
        publish.payload.message,
      );

      final temp = _parseTemp(text);
      if (temp == null) {
        print('[Log] 上报格式非法，已丢弃：$text');
        continue;
      }

      _lastMessageAt = DateTime.now();
      _emitOnline(true);
      _controller.add(DeviceReport(currentTemp: temp));
      print('[Log] 收到上报：CURRENT_TEMP = $temp');
    }
  }

  /// 约定 payload：{"temp": 28.5}
  double? _parseTemp(String text) {
    try {
      final data = jsonDecode(text);
      if (data is! Map<String, dynamic>) return null;
      final value = data['temp'];
      if (value is num) {
        return double.parse(value.toDouble().toStringAsFixed(1));
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<DeviceReport> get reports => _controller.stream;

  @override
  Stream<bool> get onlineStates => _onlineController.stream;

  @override
  void sendCommand(String cmd, Object value) {
    if (_client.connectionStatus?.state != MqttConnectionState.connected) {
      print('[Log] MQTT 未连接，指令丢弃：$cmd = $value');
      return;
    }

    // payload 约定：{"cmd": "SET_TEMP", "value": 24}
    final payload = jsonEncode({'cmd': cmd, 'value': value});
    final builder = MqttClientPayloadBuilder()..addString(payload);

    _client.publishMessage(_cmdTopic, MqttQos.atLeastOnce, builder.payload!);
    print('[Log] 发送指令：$cmd = $value');
  }

  /// 只有状态真的变了才广播，避免重复 setState
  void _emitOnline(bool value) {
    if (_disposed || _online == value) return;
    _online = value;
    print(value ? '[Log] 设备上线' : '[Log] 设备离线');
    _onlineController.add(value);
  }

  @override
  void dispose() {
    _disposed = true;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _controller.close();
    _onlineController.close();

    if (_client.connectionStatus?.state == MqttConnectionState.connected) {
      _client.disconnect();
    }
  }
}
