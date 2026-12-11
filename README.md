<img width="1260" height="2720" alt="ab1a5f9dd0e9864a69d4d38095579092" src="https://github.com/user-attachments/assets/aa20318e-c5bb-480d-8af8-7ff3ecfb8d12" /># 智能空调控制端（Flutter Demo）

基于 Flutter 开发的智能空调 / 温控器移动端控制 Demo，完整跑通「设备上报 → UI 渲染 → 用户操作 → 指令下发」的闭环。默认用定时器和随机数模拟硬件；加 `--dart-define=USE_MQTT=true` 则切到真实 MQTT 网络，由电脑上的虚拟设备脚本收发数据。项目从环境搭建到真机运行全部由 AI 辅助完成，开发过程中遇到的坑记录在技术难点一节。

## 演示截图

| 运行中 | 调温中 | 设备离线 |
|---|---|---|
| <img width="1260" height="2720" alt="ab1a5f9dd0e9864a69d4d38095579092" src="https://github.com/user-attachments/assets/bbdb0b0f-b9e1-425e-bda4-a0de0ab9960e" />| <img width="1260" height="2720" alt="6950ffbd4f2b3503892e57b3cf68fbda" src="https://github.com/user-attachments/assets/371b6edd-48ee-40c4-a32c-44179dc1105d" />| <img width="1260" height="2720" alt="969144e45f12f66a2486e533b7ae4b06" src="https://github.com/user-attachments/assets/e0acb542-0071-4b92-a44b-5bc82487892e" />|


## 核心功能

1. 设备状态模拟：`Timer.periodic` 每 3 秒推送一次室温，随机 ±0.1，模拟温度传感器的数据上报。
2. 远程控制：电源开关切换 `isPowerOn`，Slider 在 16 到 30 度之间调节 `targetTemp`，两者都通过统一出口下发指令，并在控制台打印日志。
3. 真网络模式：切到 MQTT 后订阅真实 topic 收温度，指令以 JSON 发布到 broker，电脑上的虚拟设备脚本能收到并打印，等于跑了一次真机联调。
4. 异常处理：连接断开或超过 12 秒没收到上报，判定设备离线，整个控制区置灰（`Opacity 0.45`），Slider 进入禁用态（`onChanged` 传 null），顶部状态标签变为「设备已离线」。

## 架构设计

核心思路是接口隔离：UI 只依赖抽象 `DeviceService`，不关心数据来自模拟器、蓝牙还是 MQTT。

```dart
abstract class DeviceService {
  void connect();                          // 建立连接并开始上报
  Stream<DeviceReport> get reports;        // 设备 -> App 的数据流
  Stream<bool> get onlineStates;           // 连接态 / 心跳判定出的在线状态
  void sendCommand(String cmd, Object value); // App -> 设备，payload 为 {cmd, value}
  void dispose();                          // 释放资源
}
```

两套实现：

| 实现 | 数据来源 | 用途 |
|---|---|---|
| `MockDeviceService` | `Timer.periodic` + `Random` | 默认模式，断网也能演示 |
| `MqttDeviceService` | `broker.emqx.io:1883` 真实网络 | 演示真联调：订阅上报 topic、发布指令 topic |

切换只改一处，UI 层一行都不用动：

```dart
static const bool _useMqtt = bool.fromEnvironment('USE_MQTT');
final DeviceService _device = _useMqtt ? MqttDeviceService() : MockDeviceService();
```

启动时加 `--dart-define=USE_MQTT=true` 就走真网络。

模块划分：

```
lib/
├── main.dart                          # 应用根 + 控制页（View 层，只依赖接口）
└── services/
    ├── device_service.dart            # DeviceService 抽象 + MockDeviceService
    └── mqtt_device_service.dart       # MqttDeviceService（真网络）
tools/
└── virtual_device.dart                # 虚拟设备：电脑上跑，发温度、收指令
```

MQTT 的 topic 与 payload 约定：

```
上报   aircon/living_room/report    {"temp": 28.5}
指令   aircon/living_room/cmd       {"cmd": "SET_TEMP", "value": 24}
```

## 状态管理

本项目规模小，只用 `setState`，不引入状态管理库。数据流如下：

```
用户操作 / 定时器上报
        ↓
   setState() 标记重建
        ↓
   build() 重新执行
        ↓
  Widget 配置树 → 布局绘制 → 屏幕
```

需要注意的一点：服务层改了温度，如果 UI 不调用 `setState`，界面不会有任何变化。声明式 UI 的重建由状态变更驱动，不由数据本身驱动。`isOnline` 也一样，它不由 UI 自己猜，而是订阅 `onlineStates` 流，由服务层根据连接态和心跳给出结论。

| 状态 | 类型 | 说明 |
|---|---|---|
| `isOnline` | bool | 设备是否在线，false 时置灰并阻断操作 |
| `currentTemp` | double | 当前室温，保留一位小数 |
| `targetTemp` | int | 目标温度，范围 16 到 30 |
| `isPowerOn` | bool | 电源开关状态 |

## 技术难点与排查记录

以下问题都是实际遇到的，每条按「现象 → 日志 → 定位 → 解决」记录，排查过程靠把控制台日志整段交给 AI 分析完成。

### 1. `Unable to create dart snapshot for flutter tool`

现象：敲 `flutter --version` 反复重建工具链，最后抛出 `Unable to create dart snapshot`，附带一段 `_Timer._handleMessage` 的 Dart 栈。

定位：栈本身没有信息量，真正的线索是磁盘。检查 C 盘发现可用空间为 0 字节，Flutter 编译 snapshot 时写不进临时文件。

解决：清理 Temp 目录、把 Gradle 缓存（`GRADLE_USER_HOME`）和 Android SDK 迁移到空间充足的盘，C 盘恢复到 7 GB 以上后 Flutter 正常启动。

### 2. `Failed to extract manifest from APK` 与 `Illegal byte sequence`

现象：真机 `flutter run` 时报

```
ziparchive: Unable to open ...\app-debug.apk: Illegal byte sequence
ERROR: dump failed because resource AndroidManifest.xml not found
Failed to extract manifest from APK
```

定位：APK 本身是好的，是 `aapt` 打不开那个路径。项目路径里含中文目录，`aapt` 走窄字符 API，在中文环境（GBK 代码页）下解析 UTF-8 路径失败。同时 Gradle 侧还有一道 `android.overridePathCheck=true` 的检查需要放行。

解决：用目录联接（junction）给工程建了一个纯 ASCII 的访问路径 `E:\flutter_ws\air_conditional_controller_demo`，从这个路径运行，文件本体仍在原目录。Gradle 侧在 `android/gradle.properties` 里加 `android.overridePathCheck=true`。

### 3. AGP 与 Gradle 版本不匹配

现象：按某篇教程把版本组合定为 AGP 8.8 加 Gradle 8.8，同步阶段直接失败。

定位：查官方兼容表，AGP 8.8 最低要求 Gradle 8.10.2；反过来要把 Gradle 锁在 8.8，AGP 最高只能到 8.6。另外 Flutter 3.41.7 的工程模板实际生成的是 AGP 8.11.1 加 Gradle 8.14 加 Kotlin 2.2.20，教程里的 Kotlin 1.9.0 已经落后好几个大版本。

解决：采用 AGP 8.8.2 加 Gradle 8.10.2 加 Kotlin 2.0.21 的组合，在 `android/settings.gradle.kts` 和 `gradle-wrapper.properties` 里显式声明。

### 4. 构建卡在 `Running Gradle task 'assembleDebug'`

现象：构建长时间无进展，Gradle 守护进程日志停在 `The daemon has started executing the build`，缓存目录也没有增长。

定位：对比上一次成功的构建，这次少了 `FLUTTER_STORAGE_BASE_URL` 环境变量。Flutter 的引擎产物默认从 `storage.googleapis.com` 拉取，国内网络下会静默挂起，命令行看不到重试日志。

解决：设置国内镜像并持久化到用户环境变量：

```powershell
[Environment]::SetEnvironmentVariable("FLUTTER_STORAGE_BASE_URL","https://storage.flutter-io.cn","User")
[Environment]::SetEnvironmentVariable("PUB_HOSTED_URL","https://pub.flutter-io.cn","User")
```

设置后同一条命令 81 秒完成构建并装到真机。

### 5. mqtt_client 的连接状态 API 变更

现象：接入 MQTT 时写了 `_client.connectionState.status` 和 `MqttConnectionStatus.connected`，`flutter analyze` 直接报 `Undefined class 'MqttConnectionStatus'` 与 `The getter 'connectionState' isn't defined`。

定位：新版 `mqtt_client` 把连接状态改成了可空的 `connectionStatus`，枚举名也从 `MqttConnectionStatus` 换成 `MqttConnectionState`。这类「库升级后 API 对不上」的问题，靠猜版本没用，直接去包源码里查签名最快。

解决：改成 `_client.connectionStatus?.state == MqttConnectionState.connected`，三处调用点统一替换后分析通过。

### 6. release 包联网闪退

现象：debug 包能连 MQTT，换成 release 包后连接直接失败。

定位：Android 的 `INTERNET` 权限只在 debug 变体里由 Flutter 自动注入，主 `AndroidManifest.xml` 里没有显式声明，release 包就真的没有网络权限。

解决：在 `android/app/src/main/AndroidManifest.xml` 里显式加上 `<uses-permission android:name="android.permission.INTERNET"/>`。

## 环境版本

| 组件 | 版本 |
|---|---|
| Flutter | 3.41.7 stable（Dart 3.11.5） |
| Android Studio | Ladybug 2024.2.2 |
| JDK | Temurin 17.0.21 |
| AGP | 8.8.2 |
| Gradle | 8.10.2 |
| Kotlin | 2.0.21 |
| 调试机 | 华为 ALN-AL00（Android 真机） |

## 本地运行

模拟模式，一个终端就够：

```bash
flutter pub get
flutter run
```

MQTT 模式，开两个终端：

```bash
# 终端 1：电脑上跑虚拟设备，每 3 秒发温度、收指令
dart run tools/virtual_device.dart

# 终端 2：App 走真网络
flutter run --dart-define=USE_MQTT=true
```

验证联调成功的标志：App 日志出现 `[Log] MQTT 已连接`，然后每 3 秒滚一条 `[Log] 收到上报`；点电源或拖动滑条时，虚拟设备终端打印 `[Device] 收到指令：{"cmd":"SET_TEMP","value":24}`。想演示离线态，把虚拟设备终端 Ctrl+C 停掉，约 12 秒后 App 自动置灰。

真机调试前确认设备已授权：

```bash
adb devices
```

首次构建需要联网下载依赖，国内建议先配好上面提到的两个镜像环境变量。

## 已完成与后续规划

已完成：真机安装运行、电源与滑条操作、温度定时上报、离线态置灰、`flutter analyze` 零告警、冒烟测试通过；MQTT 模式下真机与电脑虚拟设备双向收发验证通过（上报 28.x、指令 `{"cmd":"SET_POWER","value":true}` 均到达对端）。

后续可以做：

- 用 Provider 或 Riverpod 替换 `setState`，把设备状态与控制页解耦
- 新建 `RealBleDeviceService` 对接真实蓝牙设备
- 补单元测试：给 `MockDeviceService` 注入 100ms 的上报周期，验证温度 clamp 与指令日志
- 支持多设备列表与房间分组
