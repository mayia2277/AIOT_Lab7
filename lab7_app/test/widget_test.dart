
import 'package:flutter_test/flutter_test.dart';
import 'package:lab7_app/main.dart';

void main() {
  testWidgets('Lab7 app loads and navigation works',
      (WidgetTester tester) async {
    await tester.pumpWidget(const Lab7App());

    // 检查会议记录页面是否正常加载
    expect(find.text('会议记录'), findsOneWidget);

    // 检查底部导航是否正常显示
    expect(find.text('会议'), findsOneWidget);

    // 点击翻译页面
    await tester.tap(find.text('翻译'));
    await tester.pumpAndSettle();

    // 检查翻译页面是否成功切换
    expect(find.text('中英翻译'), findsOneWidget);

    // 点击生活记录页面
    await tester.tap(find.text('生活'));
    await tester.pumpAndSettle();

    expect(find.text('生活记录'), findsOneWidget);
  });
}
