import 'dart:ui' as ui;

import 'package:PiliPlus/common/widgets/native_root_surface.dart';
import 'package:PiliPlus/common/widgets/rail_page_view.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/utils/ios/native_tab_bar.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<List<int>> pixel(GlobalKey key, int x, int y) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 1);
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final offset = (y * image.width + x) * 4;
  final rgba = bytes.buffer.asUint8List().sublist(offset, offset + 4);
  image.dispose();
  return rgba;
}

void main() {
  tearDown(() {
    IOSNativeTabBar.railSide.value = null;
    IOSNativeTabBar.safeArea.value = null;
    IOSNativeTabBar.rightRailDevice.value = false;
    IOSNativeTabBar.playerFullScreen.value = false;
    IOSNativeTabBar.railContentMargin.value = RailSpacing.clearance;
  });

  test('left and right rail reserve the same single configurable margin', () {
    for (final margin in [0.0, 4.0, 18.0, 32.0]) {
      for (final side in RailSide.values) {
        final raw = side == RailSide.left
            ? const EdgeInsets.only(left: 84, top: 24)
            : const EdgeInsets.only(right: 84, top: 24);
        final insets = RailSpacing.windowInsets(
          raw,
          fullScreen: false,
          contentMargin: margin,
        );
        expect(insets.horizontal, 72 + margin);
        expect(insets.top, 12);
        expect(side == RailSide.left ? insets.left : insets.right, 72 + margin);
        expect(RailSpacing.windowInsets(raw, fullScreen: true).horizontal, 0);
      }
    }
  });

  test(
    'reported side survives hidden icons and rejects opposite stale rail inset',
    () {
      expect(
        RailSpacing.windowInsets(
          const EdgeInsets.only(right: 84),
          fullScreen: false,
          reportedSide: RailSide.left,
        ),
        const EdgeInsets.only(left: 84, top: 12),
      );
      expect(
        RailSpacing.windowInsets(
          const EdgeInsets.only(left: 84),
          fullScreen: false,
          reportedSide: RailSide.right,
        ),
        const EdgeInsets.only(right: 84, top: 12),
      );
      expect(
        RailSpacing.windowInsets(
          EdgeInsets.zero,
          fullScreen: false,
          reportedSide: RailSide.left,
        ),
        const EdgeInsets.only(left: 84, top: 12),
      );
      const regular = EdgeInsets.fromLTRB(59, 24, 0, 21);
      expect(RailSpacing.windowInsets(regular, fullScreen: false), regular);
    },
  );

  testWidgets(
    'moving rail preserves content state, width, height and fullscreen',
    (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      IOSNativeTabBar.rightRailDevice.value = true;
      IOSNativeTabBar.railSide.value = RailSide.right;
      IOSNativeTabBar.safeArea.value = const EdgeInsets.only(right: 84);
      final content = GlobalKey();
      late MediaQueryData query;
      await tester.pumpWidget(
        MaterialApp(
          home: NativeSafeArea(
            scale: 1,
            child: SideSafeArea(
              child: Builder(
                builder: (context) {
                  query = MediaQuery.of(context);
                  return SizedBox.expand(key: content);
                },
              ),
            ),
          ),
        ),
      );
      final element = content.currentContext;
      expect(
        tester.getRect(find.byKey(content)),
        const Rect.fromLTWH(0, 0, 716, 600),
      );
      IOSNativeTabBar.railSide.value = RailSide.left;
      IOSNativeTabBar.safeArea.value = const EdgeInsets.only(left: 84);
      await tester.pump();
      expect(content.currentContext, same(element));
      expect(
        tester.getRect(find.byKey(content)),
        const Rect.fromLTWH(84, 0, 716, 600),
      );
      expect(query.padding.horizontal, 0);
      IOSNativeTabBar.playerFullScreen.value = true;
      await tester.pump();
      expect(
        tester.getRect(find.byKey(content)),
        const Rect.fromLTWH(0, 0, 800, 600),
      );
      expect(content.currentContext, same(element));
      IOSNativeTabBar.playerFullScreen.value = false;
      IOSNativeTabBar.railContentMargin.value = 18;
      await tester.pump();
      expect(tester.getRect(find.byKey(content)).left, 90);
    },
  );

  testWidgets('feed gutter mirrors without adding space on the rail side', (
    tester,
  ) async {
    final content = GlobalKey();
    for (final side in RailSide.values) {
      final inset = side == RailSide.left
          ? const EdgeInsets.only(left: 76)
          : const EdgeInsets.only(right: 76);
      await tester.pumpWidget(
        MaterialApp(
          home: RailViewportScope(
            insets: inset,
            windowWidth: 800,
            child: Padding(
              padding: inset,
              child: RailFeedFrame(child: SizedBox.expand(key: content)),
            ),
          ),
        ),
      );
      final rect = tester.getRect(find.byKey(content));
      expect(rect.width, 712);
      expect(side == RailSide.left ? rect.left : 800 - rect.right, 76);
    }
  });

  testWidgets(
    'left side margin scales once and leaves no phantom right gutter',
    (tester) async {
      IOSNativeTabBar.rightRailDevice.value = true;
      IOSNativeTabBar.railSide.value = RailSide.left;
      IOSNativeTabBar.safeArea.value = const EdgeInsets.only(left: 84);
      late EdgeInsets result;
      await tester.pumpWidget(
        MaterialApp(
          home: NativeSafeArea(
            scale: 1.5,
            child: Builder(
              builder: (context) {
                result = MediaQuery.viewPaddingOf(context);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(result, const EdgeInsets.only(left: 84 / 1.5, top: 8));
    },
  );

  testWidgets(
    'root clipping switches sides without hiding the detail surface',
    (tester) async {
      final boundary = GlobalKey();
      final content = GlobalKey();
      final side = ValueNotifier(RailSide.right);
      addTearDown(side.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 600,
              child: RepaintBoundary(
                key: boundary,
                child: ValueListenableBuilder(
                  valueListenable: side,
                  builder: (_, side, child) => RailViewportScope(
                    insets: side == RailSide.left
                        ? const EdgeInsets.only(left: 76, right: 12)
                        : const EdgeInsets.only(right: 76, left: 12),
                    windowWidth: 400,
                    child: NativeRootSurface(child: child!),
                  ),
                  child: ColoredBox(
                    key: content,
                    color: const Color(0xFF227733),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final render = content.currentContext!.findRenderObject();
      expect((await tester.runAsync(() => pixel(boundary, 390, 300)))!.last, 0);
      side.value = RailSide.left;
      await tester.pump();
      expect((await tester.runAsync(() => pixel(boundary, 10, 300)))!.last, 0);
      expect(await tester.runAsync(() => pixel(boundary, 390, 300)), [
        34,
        119,
        51,
        255,
      ]);
      expect(content.currentContext!.findRenderObject(), same(render));
    },
  );

  for (final fixedPanel in [0.0, 64.0]) {
    testWidgets(
      'left pager extends under rail without moving content or fixed panel $fixedPanel',
      (tester) async {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final controller = PageController(initialPage: 1);
        addTearDown(controller.dispose);
        final boundary = GlobalKey();
        final first = GlobalKey();
        final second = GlobalKey();
        var taps = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: RailViewportScope(
              insets: const EdgeInsets.only(left: 76),
              windowWidth: 800,
              child: RepaintBoundary(
                key: boundary,
                child: ColoredBox(
                  color: Colors.black,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 76),
                    child: Row(
                      children: [
                        if (fixedPanel > 0) SizedBox(width: fixedPanel),
                        Expanded(
                          child: RailPageView(
                            controller: controller,
                            leadingPanelWidth: fixedPanel,
                            children: [
                              ColoredBox(
                                color: Colors.red,
                                child: SizedBox.expand(key: first),
                              ),
                              GestureDetector(
                                onTap: () => taps++,
                                child: ColoredBox(
                                  color: Colors.blue,
                                  child: SizedBox.expand(key: second),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.getSize(find.byType(PageView)).width, 800);
        expect(
          tester.getRect(find.byKey(second)),
          Rect.fromLTWH(76 + fixedPanel, 0, 724 - fixedPanel, 600),
        );
        await tester.tapAt(Offset(200 + fixedPanel, 300));
        expect(taps, 1);
        final gesture = await tester.startGesture(const Offset(300, 300));
        await gesture.moveBy(const Offset(200, 0));
        await gesture.moveBy(const Offset(100, 0));
        await tester.pump();
        expect(
          tester.getTopLeft(find.byKey(second)).dx,
          greaterThan(76 + fixedPanel),
        );
        expect(await tester.runAsync(() => pixel(boundary, 10, 300)), [
          244,
          67,
          54,
          255,
        ]);
        if (fixedPanel > 0) {
          expect(await tester.runAsync(() => pixel(boundary, 100, 300)), [
            0,
            0,
            0,
            255,
          ]);
        }
        await gesture.moveBy(const Offset(400, 0));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byKey(first)),
          Rect.fromLTWH(76 + fixedPanel, 0, 724 - fixedPanel, 600),
        );
      },
    );
  }
}
