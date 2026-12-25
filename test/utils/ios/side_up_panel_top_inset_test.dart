import 'package:PiliPlus/pages/dynamics/widgets/up_panel.dart'
    show AnchoredTopInsetSliver, resolveSideUpPanelTopInset;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('resolveSideUpPanelTopInset', () {
    test(
      'tracks first dynamic card top position 1:1 from fullTopInset to 0',
      () {
        expect(
          resolveSideUpPanelTopInset(fullTopInset: 46, feedPixels: 0),
          46,
        );
        expect(
          resolveSideUpPanelTopInset(fullTopInset: 46, feedPixels: 16),
          30,
        );
        expect(
          resolveSideUpPanelTopInset(fullTopInset: 46, feedPixels: 46),
          0,
        );
        expect(
          resolveSideUpPanelTopInset(fullTopInset: 46, feedPixels: 500),
          0,
        );
      },
    );

    test('tracks negative top overscroll bounce 1:1 with the feed', () {
      expect(
        resolveSideUpPanelTopInset(fullTopInset: 62, feedPixels: -40),
        102,
      );
      expect(
        resolveSideUpPanelTopInset(
          fullTopInset: 62,
          baseTopInset: 20,
          feedPixels: -25,
        ),
        87,
      );
      expect(
        resolveSideUpPanelTopInset(fullTopInset: 0, feedPixels: -30),
        30,
      );
    });

    test('respects baseTopInset and returns 0 when fullTopInset is 0', () {
      expect(
        resolveSideUpPanelTopInset(
          fullTopInset: 62,
          baseTopInset: 10,
          feedPixels: 30,
        ),
        32,
      );
      expect(
        resolveSideUpPanelTopInset(
          fullTopInset: 62,
          baseTopInset: 10,
          feedPixels: 200,
        ),
        10,
      );
      expect(
        resolveSideUpPanelTopInset(fullTopInset: 0, feedPixels: 100),
        0,
      );
    });
  });

  group('AnchoredTopInsetSliver', () {
    Future<({ScrollController controller, ValueNotifier<double> feed})>
    pumpList(WidgetTester tester, {double fullTopInset = 46}) async {
      final controller = ScrollController();
      final feed = ValueNotifier<double>(0);
      addTearDown(controller.dispose);
      addTearDown(feed.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 64,
            height: 600,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                ValueListenableBuilder<double>(
                  valueListenable: feed,
                  builder: (_, pixels, _) => AnchoredTopInsetSliver(
                    extent: resolveSideUpPanelTopInset(
                      fullTopInset: fullTopInset,
                      feedPixels: pixels,
                    ),
                  ),
                ),
                SliverList.builder(
                  itemCount: 30,
                  itemBuilder: (_, index) => SizedBox(
                    height: 76,
                    child: Text('Item $index'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return (controller: controller, feed: feed);
    }

    testWidgets('tracks dynamic card top 1:1 while UP list is at top', (
      tester,
    ) async {
      final state = await pumpList(tester);
      expect(tester.getTopLeft(find.text('Item 0')).dy, 46);

      state.feed.value = 20;
      await tester.pump();
      expect(tester.getTopLeft(find.text('Item 0')).dy, 26);

      state.feed.value = 100;
      await tester.pump();
      expect(tester.getTopLeft(find.text('Item 0')).dy, 0);

      state.feed.value = 0;
      await tester.pump();
      expect(tester.getTopLeft(find.text('Item 0')).dy, 46);

      state.feed.value = -32;
      await tester.pump();
      expect(tester.getTopLeft(find.text('Item 0')).dy, 78);

      state.feed.value = 0;
      await tester.pump();
      expect(tester.getTopLeft(find.text('Item 0')).dy, 46);
    });

    testWidgets(
      'keeps visible items completely stationary if UP list was scrolled before feed scrolls',
      (tester) async {
        final state = await pumpList(tester, fullTopInset: 62);
        expect(tester.getTopLeft(find.text('Item 0')).dy, 62);

        // User scrolls UP list down first while feed is at 0.
        state.controller.jumpTo(260);
        await tester.pump();
        final yBefore = tester.getTopLeft(find.text('Item 5')).dy;

        // Now user scrolls feed down: UP list rows MUST NOT move at all.
        for (final px in [15.0, 40.0, 62.0, 300.0]) {
          state.feed.value = px;
          await tester.pump();
          expect(
            tester.getTopLeft(find.text('Item 5')).dy,
            moreOrLessEquals(yBefore),
          );
        }

        // Now user scrolls feed back up to 0: UP list rows STILL MUST NOT move.
        for (final px in [40.0, 15.0, 0.0]) {
          state.feed.value = px;
          await tester.pump();
          expect(
            tester.getTopLeft(find.text('Item 5')).dy,
            moreOrLessEquals(yBefore),
          );
        }

        // Scroll feed down again and then return UP list to top -> lands at y=0.
        state.feed.value = 300;
        await tester.pump();
        state.controller.jumpTo(0);
        await tester.pump();
        expect(tester.getTopLeft(find.text('Item 0')).dy, 0);
      },
    );

    testWidgets(
      'holds partially scrolled top item still until dynamic card catches up',
      (tester) async {
        final state = await pumpList(tester, fullTopInset: 46);
        state.controller.jumpTo(20); // Item 0 sits at y = 26.
        await tester.pump();
        expect(tester.getTopLeft(find.text('Item 0')).dy, 26);

        // Feed scrolls 15 (card top at 31 > 26): Item 0 stays at 26.
        state.feed.value = 15;
        await tester.pump();
        expect(tester.getTopLeft(find.text('Item 0')).dy, 26);

        // Feed scrolls 30 (card top at 16 < 26): Item 0 moves with card to 16.
        state.feed.value = 30;
        await tester.pump();
        expect(tester.getTopLeft(find.text('Item 0')).dy, 16);

        // Feed scrolls 46 (card top at 0): Item 0 lands cleanly at 0.
        state.feed.value = 46;
        await tester.pump();
        expect(tester.getTopLeft(find.text('Item 0')).dy, 0);
      },
    );
  });
}
