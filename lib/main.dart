// 智能温控设备（智能空调）控制端 Demo
//
// 本 Demo 按需求用 print 模拟指令下发与硬件上报日志，故关闭 avoid_print 提示
// ignore_for_file: avoid_print
//
// 设计说明：
// 1. 设备通信被抽到 services/ 下，UI 只依赖 DeviceService 接口；
// 2. 两套实现：MockDeviceService（Timer 造数据，默认）和 MqttDeviceService（真网络）；
// 3. 用 --dart-define=USE_MQTT=true 切到 MQTT，UI 层一行都不用改；
// 4. 在线状态由服务层的连接态与心跳决定，UI 只是展示；
// 5. 状态全部放在 StatefulWidget 的 State 里，通过 setState 触发重绘。

import 'dart:async';

import 'package:flutter/material.dart';

import 'services/device_service.dart';
import 'services/mqtt_device_service.dart';

void main() {
  runApp(const SmartAcApp());
}

/// 应用根组件：只负责全局主题和首页入口
class SmartAcApp extends StatelessWidget {
  const SmartAcApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '智能温控',
      debugShowCheckedModeBanner: false,
      // 米家风格：浅色底 + 圆角卡片 + 蓝色主色（Material 3）
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF2F6BFF),
        scaffoldBackgroundColor: const Color(0xFFF5F6FA),
        fontFamily: 'PingFang SC',
      ),
      home: const AcControlPage(),
    );
  }
}

/// 温控器控制页
class AcControlPage extends StatefulWidget {
  const AcControlPage({super.key});

  @override
  State<AcControlPage> createState() => _AcControlPageState();
}

class _AcControlPageState extends State<AcControlPage> {
  // ==================== 一、状态定义 ====================

  /// 设备是否在线：false 时整个控制区置灰并禁止操作
  bool isOnline = true;

  /// 当前室温（模拟硬件上报，保留一位小数）
  double currentTemp = 28.5;

  /// 目标温度（用户通过 Slider 设置，整数，范围 16-30）
  int targetTemp = 24;

  /// 电源开关状态
  bool isPowerOn = false;

  /// 设备名称（固定值，真实项目里一般由设备列表传入）
  final String deviceName = '客厅智能空调';

  /// 是否走 MQTT：flutter run --dart-define=USE_MQTT=true
  static const bool _useMqtt = bool.fromEnvironment('USE_MQTT');

  /// 设备通信服务：整个 App 只有这一行决定用哪套实现
  final DeviceService _device =
      _useMqtt ? MqttDeviceService() : MockDeviceService();

  /// 订阅设备上报，需要在 dispose 里取消，避免页面销毁后仍收到数据
  StreamSubscription<DeviceReport>? _reportSubscription;

  /// 订阅设备在线状态
  StreamSubscription<bool>? _onlineSubscription;

  /// 主色，统一放在这里方便调整
  static const Color _primaryColor = Color(0xFF2F6BFF);

  // ==================== 二、生命周期 ====================

  @override
  void initState() {
    super.initState();
    _startReportTimer();
  }

  @override
  void dispose() {
    // 页面销毁时一定要退订数据流并释放服务，避免内存泄漏和「setState called after dispose」
    _reportSubscription?.cancel();
    _onlineSubscription?.cancel();
    _device.dispose();
    super.dispose();
  }

  // ==================== 三、设备侧 ====================

  /// 连接设备，并订阅上报流与在线状态流
  void _startReportTimer() {
    _device.connect();

    // 在线状态由服务层判定（连接建立 / 断开 / 心跳超时），UI 只负责展示
    _onlineSubscription = _device.onlineStates.listen((bool online) {
      if (!mounted) return;
      setState(() {
        isOnline = online;
      });
    });

    _reportSubscription = _device.reports.listen((DeviceReport report) {
      // 离线状态下设备无法上报数据，直接忽略
      if (!isOnline) return;

      setState(() {
        currentTemp = report.currentTemp;
      });
    });
  }

  // ==================== 四、指令下发 ====================

  /// 统一下发指令的出口：以后接真实硬件，只改 DeviceService 的实现即可
  void _sendCommand(String cmd, Object value) {
    _device.sendCommand(cmd, value);
  }

  /// 点击电源按钮：切换开关并下发 SET_POWER 指令
  void _togglePower() {
    if (!isOnline) return; // 离线时不允许操作
    setState(() {
      isPowerOn = !isPowerOn;
    });
    _sendCommand('SET_POWER', isPowerOn);
  }

  /// 拖动 Slider 过程中：只更新本地 UI，不刷日志
  void _onTargetTempChanging(double value) {
    setState(() {
      targetTemp = value.round();
    });
  }

  /// 松开 Slider 时：真正下发一次 SET_TEMP 指令
  /// （如果放在 onChanged 里，拖动一次会打印几十条日志，没有任何意义）
  void _onTargetTempChanged() {
    _sendCommand('SET_TEMP', targetTemp);
  }

  // ==================== 五、UI 构建 ====================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              const SizedBox(height: 16),
              // 温度展示区占据中间剩余空间
              Expanded(child: _buildTemperaturePanel()),
              const SizedBox(height: 16),
              _buildControlPanel(),
            ],
          ),
        ),
      ),
    );
  }

  /// 顶部：设备名称 + 在线状态
  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: _cardDecoration(),
      child: Row(
        children: [
          // 设备图标底座
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: isOnline
                  ? _primaryColor.withValues(alpha: 0.10)
                  : const Color(0xFFE9EBF0),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.ac_unit_rounded,
              color: isOnline ? _primaryColor : const Color(0xFFA6ACB8),
            ),
          ),
          const SizedBox(width: 14),
          // 名称 + 状态
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  deviceName,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1B1D22),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    // 在线为绿点，离线为灰点
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isOnline
                            ? const Color(0xFF34C759)
                            : const Color(0xFFB0B5BF),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isOnline ? '设备在线' : '设备已离线',
                      style: TextStyle(
                        fontSize: 13,
                        color: isOnline
                            ? const Color(0xFF34C759)
                            : const Color(0xFF9AA0AB),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // 右侧：电源状态文本
          Text(
            isPowerOn ? '运行中' : '已关闭',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: isPowerOn ? _primaryColor : const Color(0xFF9AA0AB),
            ),
          ),
        ],
      ),
    );
  }

  /// 中间：大字号当前温度
  Widget _buildTemperaturePanel() {
    // 离线时整体降透明度，做出「置灰」的视觉效果
    return Opacity(
      opacity: isOnline ? 1 : 0.45,
      child: Container(
        width: double.infinity,
        decoration: _cardDecoration(),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '当前室温',
              style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 8),
            // 数字大、单位小，用 RichText 拼在同一条基线上
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: currentTemp.toStringAsFixed(1), // 保留一位小数
                    style: const TextStyle(
                      fontSize: 88,
                      fontWeight: FontWeight.w300,
                      height: 1.0,
                      color: Color(0xFF1B1D22),
                    ),
                  ),
                  TextSpan(
                    text: ' °C',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w400,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            // 目标温度小胶囊
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: _primaryColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(30),
              ),
              child: Text(
                '目标温度 $targetTemp°C',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: _primaryColor,
                ),
              ),
            ),
            if (!isOnline) ...[
              const SizedBox(height: 16),
              Text(
                '设备已离线，无法获取与下发数据',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 底部：电源按钮 + 温度 Slider
  Widget _buildControlPanel() {
    return Opacity(
      opacity: isOnline ? 1 : 0.45,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
        decoration: _cardDecoration(),
        child: Column(
          children: [
            Row(
              children: [
                // 电源按钮：开启时填充主色，关闭时灰色线框
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: isOnline ? _togglePower : null,
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isPowerOn
                            ? _primaryColor
                            : const Color(0xFFF1F3F7),
                        boxShadow: isPowerOn
                            ? [
                                BoxShadow(
                                  color: _primaryColor.withValues(alpha: 0.35),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ]
                            : null,
                      ),
                      child: Icon(
                        Icons.power_settings_new_rounded,
                        size: 26,
                        color: isPowerOn
                            ? Colors.white
                            : const Color(0xFF9AA0AB),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                // 温度滑条区域
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '目标温度',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey.shade600,
                            ),
                          ),
                          Text(
                            '$targetTemp°C',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF1B1D22),
                            ),
                          ),
                        ],
                      ),
                      // Slider 默认带上下内边距，用 SliderTheme 压一压更紧凑
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 4,
                          activeTrackColor: _primaryColor,
                          inactiveTrackColor: const Color(0xFFE4E7EE),
                          thumbColor: Colors.white,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 10,
                            elevation: 3,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 20,
                          ),
                        ),
                        child: Slider(
                          value: targetTemp.toDouble(),
                          min: 16, // 下限 16°C
                          max: 30, // 上限 30°C
                          divisions: 14, // 16-30 共 15 个刻度 => 14 段
                          label: '$targetTemp°C',
                          // 离线时传 null，Slider 自动进入禁用态
                          onChanged:
                              isOnline ? _onTargetTempChanging : null,
                          onChangeEnd:
                              isOnline ? (_) => _onTargetTempChanged() : null,
                        ),
                      ),
                      // 刻度说明
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('16°C',
                                style: TextStyle(
                                    fontSize: 11, color: Color(0xFF9AA0AB))),
                            Text('30°C',
                                style: TextStyle(
                                    fontSize: 11, color: Color(0xFF9AA0AB))),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 卡片统一装饰：白底 + 大圆角 + 极浅阴影，贴近米家观感
  BoxDecoration _cardDecoration() {
    return BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0D000000),
          blurRadius: 20,
          offset: Offset(0, 8),
        ),
      ],
    );
  }
}
