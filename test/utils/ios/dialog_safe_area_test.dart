import 'package:PiliPlus/common/widgets/rail_page_view.dart';
import 'package:PiliPlus/utils/ios/native_tab_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const screen = Size(466, 800);

  setUp(() => DialogRoute.safeAreaBuilder = IOSNativeTabBar.dialogSafeArea);

  tearDown(() {
    DialogRoute.safeAreaBuilder = null;
    IOSNativeTabBar.playerFullScreen.value = false;
    IOSNativeTabBar.setTopRoute(null);
    IOSNativeTabBar.verticalBarHidden.value = false;
    IOSNativeTabBar.rightRailDevice.value = false;
    IOSNativeTabBar.railSide.value = null;
    IOSNativeTabBar.railContentMargin.value = RailSpacing.clearance;
    IOSNativeTabBar.safeArea.value = null;
  });

  /// 合上时竖屏：右边是 84pt 的竖状态栏，底部是 Home 条
  Future<void> open(
    WidgetTester tester, {
    double contentHeight = 100,
    FakeViewPadding padding = const FakeViewPadding(right: 84, bottom: 34),
    Widget? content,
    bool sheet = false,
    Size size = screen,
    bool nativeInsets = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1
      ..padding = padding
      ..viewPadding = padding;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: nativeInsets
            ? (_, child) => NativeSafeArea(scale: 1, child: child!)
            : null,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => sheet
                ? IOSNativeTabBar.showSheet<void>(
                    context: context,
                    builder: (_) => content!,
                  )
                : showDialog<void>(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: const Text('播放信息'),
                      content:
                          content ??
                          SizedBox(height: contentHeight, width: 1000),
                    ),
                  ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Rect dialogRect(WidgetTester tester) => tester.getRect(
    find.descendant(of: find.byType(Dialog), matching: find.byType(Material)),
  );

  testWidgets('centers on the screen when the vertical bar is hidden', (
    tester,
  ) async {
    IOSNativeTabBar.playerFullScreen.value = true;
    await open(tester);

    final rect = dialogRect(tester);
    expect(rect.center.dx, screen.width / 2);
    // 两边都留出竖状态栏的宽度，碰不到它一端的摄像头
    expect(rect.left, 84);
    expect(rect.right, screen.width - 84);
  });

  testWidgets('lets a tall dialog use the full height', (tester) async {
    IOSNativeTabBar.playerFullScreen.value = true;
    await open(tester, contentHeight: 2000);

    final rect = dialogRect(tester);
    // 只有对话框自己的 24pt 边距和底部的 Home 条
    expect(rect.top, 24);
    expect(rect.bottom, screen.height - 34 - 24);
    expect(rect.right, screen.width - 84);
  });

  testWidgets('uses the full height in folded landscape', (tester) async {
    IOSNativeTabBar.playerFullScreen.value = true;
    await open(
      tester,
      size: const Size(678, 466),
      contentHeight: 2000,
      padding: const FakeViewPadding(left: 84, bottom: 21),
    );

    final rect = dialogRect(tester);
    expect(rect.top, 24);
    expect(rect.bottom, 466 - 21 - 24);
    expect(rect.center.dx, 678 / 2);
  });

  testWidgets('keeps clear of the vertical bar while it is shown', (
    tester,
  ) async {
    await open(tester);

    final rect = dialogRect(tester);
    expect(rect.left, 40);
    expect(rect.right, screen.width - 84 - 40);
  });

  testWidgets('follows the vertical bar when it hides', (tester) async {
    await open(tester);
    expect(dialogRect(tester).right, screen.width - 84 - 40);

    IOSNativeTabBar.playerFullScreen.value = true;
    await tester.pumpAndSettle();
    expect(dialogRect(tester).center.dx, screen.width / 2);
  });

  testWidgets('keeps the dialog state when the vertical bar hides or shows', (
    tester,
  ) async {
    // 开合时竖状态栏会隐藏或恢复；对话框里有状态的内容（测速、输入框）
    // 不能因此被重建
    var created = 0;
    await open(
      tester,
      content: _Stateful(onInit: () => created++),
    );
    expect(created, 1);
    final state = tester.state(find.byType(_Stateful));

    IOSNativeTabBar.playerFullScreen.value = true;
    IOSNativeTabBar.verticalBarHidden.value = true;
    await tester.pumpAndSettle();
    expect(dialogRect(tester).center.dx, screen.width / 2);
    IOSNativeTabBar.playerFullScreen.value = false;
    IOSNativeTabBar.verticalBarHidden.value = false;
    await tester.pumpAndSettle();
    expect(dialogRect(tester).center.dx, (screen.width - 84) / 2);

    expect(created, 1);
    expect(tester.state(find.byType(_Stateful)), same(state));
  });

  testWidgets('is unchanged on a normal iPhone', (tester) async {
    await open(
      tester,
      padding: const FakeViewPadding(top: 62, bottom: 34),
    );

    final rect = dialogRect(tester);
    expect(rect.left, 40);
    expect(rect.right, screen.width - 40);
    // 和 Flutter 默认的 SafeArea 一样，在上下安全区之间居中
    expect(rect.center.dy, (62 + screen.height - 34) / 2);
  });

  // 合上横屏：竖状态栏在左边
  const landscapeBar = FakeViewPadding(left: 84, bottom: 21);

  /// 文字离 ListTile 左边的距离：竖状态栏的安全区留在 MediaQuery 里时，
  /// ListTile 会再让开一次，变成 16 + 84
  double textInset(WidgetTester tester) =>
      tester.getTopLeft(find.text('Player')).dx -
      tester.getTopLeft(find.byType(ListTile)).dx;

  const tile = SizedBox(
    width: 300,
    child: ListTile(title: Text('Player')),
  );

  testWidgets('list tiles in a dialog do not move right of the hidden bar', (
    tester,
  ) async {
    IOSNativeTabBar.playerFullScreen.value = true;
    await open(tester, padding: landscapeBar, content: tile);

    expect(textInset(tester), 16);
    // 对话框内容的 24pt 加 ListTile 的 16pt
    expect(
      tester.getTopLeft(find.text('Player')).dx - dialogRect(tester).left,
      40,
    );
  });

  testWidgets('list tiles in a sheet do not move right of the hidden bar', (
    tester,
  ) async {
    IOSNativeTabBar.playerFullScreen.value = true;
    await open(tester, padding: landscapeBar, content: tile, sheet: true);

    expect(textInset(tester), 16);
  });

  testWidgets('a sheet still keeps clear of the bar while it is shown', (
    tester,
  ) async {
    await open(tester, padding: landscapeBar, content: tile, sheet: true);

    expect(tester.getRect(find.byType(BottomSheet)).left, 84);
    expect(textInset(tester), 16);
  });
  testWidgets('paused video sheets fill the rail without inset duplication', (
    tester,
  ) async {
    IOSNativeTabBar.setTopRoute(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/videoV'),
        builder: (_) => const SizedBox(),
      ),
    );
    await open(tester, padding: landscapeBar, content: tile, sheet: true);

    expect(IOSNativeTabBar.verticalBarHidden.value, isFalse);
    expect(tester.getRect(find.byType(BottomSheet)).left, 0);
    expect(textInset(tester), 16);
  });

  testWidgets('nonfullscreen video dialogs respect the configured rail gap', (
    tester,
  ) async {
    IOSNativeTabBar.setTopRoute(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/videoV'),
        builder: (_) => const SizedBox(),
      ),
    );
    IOSNativeTabBar.rightRailDevice.value = true;
    IOSNativeTabBar.railSide.value = RailSide.right;
    IOSNativeTabBar.safeArea.value = const EdgeInsets.only(right: 84);
    IOSNativeTabBar.railContentMargin.value = 24;
    await open(tester, nativeInsets: true);

    final rect = dialogRect(tester);
    expect(rect.left, 96);
    expect(rect.right, screen.width - 96);
    expect(rect.center.dx, screen.width / 2);
  });

  testWidgets('fullscreen dialogs avoid the physical rail on both sides', (
    tester,
  ) async {
    IOSNativeTabBar.playerFullScreen.value = true;
    IOSNativeTabBar.rightRailDevice.value = true;
    for (final side in RailSide.values) {
      IOSNativeTabBar.railSide.value = side;
      IOSNativeTabBar.safeArea.value = EdgeInsets.only(
        left: side == RailSide.left ? 84 : 0,
        right: side == RailSide.right ? 84 : 0,
        bottom: 21,
      );
      await open(
        tester,
        size: const Size(678, 466),
        contentHeight: 2000,
        nativeInsets: true,
      );

      final rect = dialogRect(tester);
      expect(rect.left, 84);
      expect(rect.right, 678 - 84);
      expect(rect.top, 24);
      expect(rect.bottom, 466 - 21 - 24);
      await tester.pumpWidget(const SizedBox());
    }
  });
}

class _Stateful extends StatefulWidget {
  const _Stateful({required this.onInit});

  final VoidCallback onInit;

  @override
  State<_Stateful> createState() => _StatefulState();
}

class _StatefulState extends State<_Stateful> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => const SizedBox(width: 200, height: 80);
}
