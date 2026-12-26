import 'dart:io';

import 'package:PiliPlus/common/widgets/rail_page_view.dart';
import 'package:PiliPlus/utils/ios/native_tab_bar.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory directory;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp(
      'piliplus-search-clearance-',
    );
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });
  tearDown(() {
    IOSNativeTabBar.nativeSearchBarBottom.value = null;
    IOSNativeTabBar.nativeTopChromeBottom.value = null;
    IOSNativeTabBar.nativeTopTabBarTop.value = null;
    IOSNativeTabBar.innerPortrait.value = false;
  });

  testWidgets('prefers nativeSearchBarBottom when reported', (tester) async {
    IOSNativeTabBar.nativeSearchBarBottom.value = 72.0;
    IOSNativeTabBar.nativeTopChromeBottom.value = 100.0;
    late double clearance;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            clearance = IOSNativeTabBar.nativeSearchBarClearance(
              context,
              extraSpacing: 12,
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(clearance, closeTo(72.0 / Pref.uiScale + 12, 0.001));
  });

  testWidgets(
    'falls back to outer topTabBarTop + 44 before searchBarBottom arrives',
    (tester) async {
      IOSNativeTabBar.nativeSearchBarBottom.value = null;
      IOSNativeTabBar.nativeTopTabBarTop.value = 28.0;
      IOSNativeTabBar.innerPortrait.value = false;
      late double clearance;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(430, 880)),
          child: RailViewportScope(
            insets: const EdgeInsets.only(right: 72),
            systemInsets: const EdgeInsets.only(right: 72),
            windowWidth: 430,
            normalizedTop: true,
            innerPortrait: false,
            topTabBarTop: 28.0,
            child: Builder(
              builder: (context) {
                clearance = IOSNativeTabBar.nativeSearchBarClearance(
                  context,
                  extraSpacing: 12,
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(clearance, closeTo(72.0 / Pref.uiScale + 12, 0.001));
    },
  );

  testWidgets('falls back to topChromeBottom on inner portrait', (
    tester,
  ) async {
    IOSNativeTabBar.nativeSearchBarBottom.value = null;
    IOSNativeTabBar.innerPortrait.value = true;
    late double clearance;

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(668, 950)),
        child: RailViewportScope(
          insets: EdgeInsets.zero,
          systemInsets: EdgeInsets.zero,
          windowWidth: 668,
          normalizedTop: false,
          innerPortrait: true,
          topChromeBottom: 64.0,
          child: Builder(
            builder: (context) {
              clearance = IOSNativeTabBar.nativeSearchBarClearance(
                context,
                extraSpacing: 8,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    expect(clearance, closeTo(64.0 / Pref.uiScale + 8, 0.001));
  });
}
