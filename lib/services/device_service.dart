// 设备通信层：接口隔离
//
// UI 只依赖 DeviceService 这个抽象，不关心数据来自模拟器、蓝牙还是 MQTT。
// 现在挂的是 MockDeviceService（Timer + Random 造数据），
// 后续接入真实硬件时，新建一个 RealBleDeviceService 实现同一个接口即可，
// UI 层一行都不用改。
//
// Demo 用 print 模拟指令下发，故关闭 avoid_print 提示
// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:math';

/// 设备上报的一条数据
class DeviceReport {
  const DeviceReport({required this.currentTemp});

  /// 当前室温（摄氏度，已保留一位小数）
  final double currentTemp;
}

/// 设备通信抽象：上报流 + 指令下发
abstract class DeviceService {
  /// 建立连接并开始上报（蓝牙实现里是扫描、配对、订阅特征值）
  void connect();

  /// 设备 -> App：硬件上报的数据流
  Stream<DeviceReport> get reports;

  /// App -> 设备：下发一条指令（如 SET_TEMP = 24）
  void sendCommand(String command);

  /// 释放定时器、关闭数据流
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
  Timer? _timer;

  /// 开始模拟上报（重复调用不会叠加定时器）
  @override
  void connect() {
    _timer ??= Timer.periodic(interval, (_) {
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
  void sendCommand(String command) {
    // 真实实现里这里是写 BLE 特征值或 publish MQTT 消息
    print('[Log] 发送指令：$command');
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _controller.close();
  }
}
