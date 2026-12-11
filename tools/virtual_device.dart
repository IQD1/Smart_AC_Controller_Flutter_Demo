// 虚拟设备：在电脑上跑，模拟一台真实的空调
//
// 每 3 秒向 aircon/living_room/report 发布 {"temp": xx.x}，
// 同时订阅 aircon/living_room/cmd，收到指令后打印，相当于设备端执行了命令。
//
// 用法（在项目根目录）：
//   dart run tools/virtual_device.dart
//
// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

const String broker = 'broker.emqx.io';
const int port = 1883;
const String topicPrefix = 'aircon/living_room';

Future<void> main() async {
  final clientId = 'virtual_ac_${DateTime.now().millisecondsSinceEpoch}';
  final client = MqttServerClient.withPort(broker, clientId, port)
    ..logging(on: false)
    ..keepAlivePeriod = 20
    ..autoReconnect = true;

  final random = Random();
  var temp = 28.5;

  client.onConnected = () {
    print('[Device] 已连接 $broker:$port');
    client.subscribe('$topicPrefix/cmd', MqttQos.atLeastOnce);
    print('[Device] 已订阅 $topicPrefix/cmd');
  };

  client.onDisconnected = () => print('[Device] 连接断开');

  try {
    await client.connect();
  } catch (e) {
    print('[Device] 连接失败：$e');
    client.disconnect();
    return;
  }

  // 收到 App 下发的指令，打印出来，相当于设备执行了
  client.updates?.listen((messages) {
    for (final message in messages) {
      final publish = message.payload as MqttPublishMessage;
      final text = MqttPublishPayload.bytesToStringAsString(
        publish.payload.message,
      );
      print('[Device] 收到指令：$text');

      // SET_TEMP 时把温度往目标值靠一点，让演示看起来更真
      try {
        final data = jsonDecode(text) as Map<String, dynamic>;
        if (data['cmd'] == 'SET_TEMP' && data['value'] is num) {
          temp = (data['value'] as num).toDouble();
        }
      } catch (_) {
        // 忽略格式错误的指令
      }
    }
  });

  // 每 3 秒上报一次温度
  Timer.periodic(const Duration(seconds: 3), (_) {
    temp = double.parse(
      (temp + (random.nextBool() ? 0.1 : -0.1)).clamp(5.0, 45.0).toStringAsFixed(1),
    );

    final builder = MqttClientPayloadBuilder()
      ..addString(jsonEncode({'temp': temp}));
    client.publishMessage('$topicPrefix/report', MqttQos.atLeastOnce, builder.payload!);
    print('[Device] 上报：$temp');
  });

  // Ctrl+C 退出
  ProcessSignal.sigint.watch().listen((_) {
    print('[Device] 退出');
    client.disconnect();
    exit(0);
  });
}
