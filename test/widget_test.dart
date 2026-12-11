// 冒烟测试：确认控制页能正常构建，且关键文案渲染出来。
// 注意：页面里有 Timer.periodic（3 秒上报一次），测试结束前必须让定时器随页面销毁，
// 否则 flutter_test 会报 “A Timer is still pending”。

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:air_conditional_controller_demo/main.dart';

void main() {
  testWidgets('控制页冒烟测试', (WidgetTester tester) async {
    await tester.pumpWidget(const SmartAcApp());

    // 设备名与状态应当出现在首屏
    expect(find.text('客厅智能空调'), findsOneWidget);
    expect(find.text('设备在线'), findsOneWidget);

    // 初始目标温度 24°C
    expect(find.text('目标温度 24°C'), findsOneWidget);

    // 卸载页面，触发 dispose 取消定时器
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
