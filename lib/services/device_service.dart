// 设备通信层：接口隔离
//
// UI 只依赖 DeviceService 这个抽象，不关心数据来自模拟器、蓝牙还是 MQTT。
// 现在有两套实现：
//   MockDeviceService  用 Timer + Random 造数据，断网也能演示
//   MqttDeviceService  连真实 MQTT broker，走网络收发
// 切换方式：flutter run --dart-define=USE_MQTT=true
//
// Demo 会在控制台打印收发日志，故关闭 avoid_print 提示
// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:math';

/// 设备上报的一条数据
class DeviceReport {
  const DeviceReport({required this.currentTemp});

  /// 当前室温（摄氏度，已保留一位小数）
  final double currentTemp;
}

/// 设备通信抽象：上报流 + 指令下发 + 在线状态
abstract class DeviceService {
  /// 建立连接并开始上报（蓝牙实现里是扫描、配对、订阅特征值）
  void connect();

  /// 设备 -> App：硬件上报的数据流
  Stream<DeviceReport> get reports;

  /// 设备在线状态流：连接建立、心跳超时都由实现方判定
  Stream<bool> get onlineStates;

  /// App -> 设备：下发一条指令，payload 约定为 {cmd, value}
  void sendCommand(String cmd, Object value);

  /// 释放定时器、断开连接、关闭数据流
  void dispose();
}

/// 模拟实现：每 3 秒推送一次室温，指令下发只打印日志
class MockDeviceService implements DeviceService {
  MockDeviceService({double initialTemp = 28.5, this.interval = const Duration(seconds: 3)})
      : _currentTemp = initialTemp;

  /// 上报周期，单独提出来方便测试时改成 100ms
  final Duration interval;

  double _currentTemp;
  final Random _random = Random();
  final StreamController<DeviceReport> _controller =
      StreamController<DeviceReport>.broadcast();
  final StreamController<bool> _onlineController =
      StreamController<bool>.broadcast();
  Timer? _timer;

  /// 开始模拟上报（重复调用不会叠加定时器）
  @override
  void connect() {
    if (_timer != null) return;

    // 模拟设备一直在线，进入页面即视为连接成功
    _onlineController.add(true);

    _timer = Timer.periodic(interval, (_) {
      // 随机 ±0.1 模拟温度计漂移
      final double delta = _random.nextBool() ? 0.1 : -0.1;

      // 先 clamp 到合理区间，再用 toStringAsFixed 规避浮点精度问题（如 28.50000001）
      _currentTemp = double.parse(
        (_currentTemp + delta).clamp(5.0, 45.0).toStringAsFixed(1),
      );

      _controller.add(DeviceReport(currentTemp: _currentTemp));
    });
  }

  @override
  Stream<DeviceReport> get reports => _controller.stream;

  @override
  Stream<bool> get onlineStates => _onlineController.stream;

  @override
  void sendCommand(String cmd, Object value) {
    // 真实实现里这里是写 BLE 特征值或 publish MQTT 消息
    print('[Log] 发送指令：$cmd = $value');
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _controller.close();
    _onlineController.close();
  }
}
