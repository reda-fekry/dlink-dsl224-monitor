import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dlink_net_monitor/main.dart';

void main() {
  testWidgets('D-Link DSL-224 monitor app renders new features', (WidgetTester tester) async {
    await tester.pumpWidget(const DLinkMonitorApp());
    expect(find.text('D-Link DSL-224'), findsOneWidget);
    expect(find.text('استهلاك الباقة الشهرية'), findsOneWidget);
    expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);
    expect(find.text('الرئيسية'), findsOneWidget);
    expect(find.text('السرعة'), findsOneWidget);
    expect(find.text('الأجهزة'), findsWidgets);
    expect(find.text('التحكم'), findsOneWidget);
  });
}
