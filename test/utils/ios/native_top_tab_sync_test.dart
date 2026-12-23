import 'package:PiliPlus/utils/ios/native_tab_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('resolveSwipeSyncedTabIndex', () {
    test('switches immediately upon crossing 0.52 midpoint hysteresis', () {
      expect(
        resolveSwipeSyncedTabIndex(
          animationValue: 1.49,
          currentSynced: 1,
          length: 6,
        ),
        1,
      );
      expect(
        resolveSwipeSyncedTabIndex(
          animationValue: 1.52,
          currentSynced: 1,
          length: 6,
        ),
        2,
      );
    });

    test('prevents flicker right around 50% boundary and supports cancel', () {
      // After advancing to 2, hovering around 1.49..1.51 stays at 2.
      expect(
        resolveSwipeSyncedTabIndex(
          animationValue: 1.49,
          currentSynced: 2,
          length: 6,
        ),
        2,
      );
      // Pulling back past 1.48 cleanly returns highlight to 1.
      expect(
        resolveSwipeSyncedTabIndex(
          animationValue: 1.48,
          currentSynced: 2,
          length: 6,
        ),
        1,
      );
    });

    test('clamps edge overscroll and handles fast multi-page movement', () {
      expect(
        resolveSwipeSyncedTabIndex(
          animationValue: -0.4,
          currentSynced: 0,
          length: 5,
        ),
        0,
      );
      expect(
        resolveSwipeSyncedTabIndex(
          animationValue: 5.8,
          currentSynced: 4,
          length: 5,
        ),
        4,
      );
      expect(
        resolveSwipeSyncedTabIndex(
          animationValue: 3.1,
          currentSynced: 1,
          length: 5,
        ),
        3,
      );
    });
  });

  group('NativeTopTabSync', () {
    testWidgets('tracks interactive horizontal drag offset in real time', (
      tester,
    ) async {
      final controller = TabController(
        length: 6,
        initialIndex: 1,
        vsync: tester,
      );
      addTearDown(controller.dispose);

      final events = <String>[];
      final sync = NativeTopTabSync(
        group: 'home',
        controller: controller,
        onSelectSync: (group, index) => events.add('select:$group:$index'),
        onRevealBar: () => events.add('reveal'),
      );
      addTearDown(sync.dispose);

      // Interactive horizontal drag moves offset before TabController.index updates.
      controller.offset = 0.45;
      expect(events, isEmpty);

      controller.offset = 0.55;
      expect(events, ['select:home:2', 'reveal']);

      // Hovering near 50% does not re-emit or flicker.
      controller.offset = 0.49;
      expect(events, ['select:home:2', 'reveal']);

      // Pulling back to cancel reverts highlight to 1 before release.
      controller.offset = 0.40;
      expect(events, ['select:home:2', 'reveal', 'select:home:1', 'reveal']);
    });

    testWidgets(
      'ignores intermediate indices during programmatic multi-hop animateTo',
      (tester) async {
        final controller = TabController(
          length: 6,
          initialIndex: 0,
          vsync: tester,
        );
        addTearDown(controller.dispose);

        final selected = <int>[];
        final sync = NativeTopTabSync(
          group: 'home',
          controller: controller,
          onSelectSync: (_, index) => selected.add(index),
          onRevealBar: () {},
        );
        addTearDown(sync.dispose);

        controller.animateTo(4, duration: const Duration(milliseconds: 300));
        expect(selected, [4]);

        // Advance through intermediate frames (1, 2, 3) while indexIsChanging.
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pumpAndSettle();

        expect(selected, [4]);
      },
    );
  });

  group('NativeTopTabScrollTracker', () {
    test('couples scroll deltas 1:1 with collapse progress and snaps', () {
      var progress = 0.0;
      final writes = <({double progress, bool animated})>[];
      final tracker = NativeTopTabScrollTracker(
        readProgress: () => progress,
        writeProgress: (value, {required bool animated}) {
          progress = value;
          writes.add((progress: value, animated: animated));
        },
      );

      const extent = 60.0;

      // Scroll down 30pt -> exact 0.50 progress, un-animated (1:1 finger follow).
      tracker.handleUpdate(
        pixels: 30,
        maxScrollExtent: 1000,
        scrollDelta: 30,
        collapseExtent: extent,
      );
      expect(progress, closeTo(0.5, 0.001));
      expect(writes.last.animated, isFalse);

      // Release mid-way after scrolling down (> 0.35) -> snaps collapsed (1.0).
      tracker.handleScrollEnd(pixels: 120, collapseExtent: extent);
      expect(progress, 1.0);
      expect(writes.last.animated, isTrue);

      // Scroll up 24pt -> pulls back 40% synchronously (1.0 -> 0.60).
      tracker.handleUpdate(
        pixels: 96,
        maxScrollExtent: 1000,
        scrollDelta: -24,
        collapseExtent: extent,
      );
      expect(progress, closeTo(0.6, 0.001));
      expect(writes.last.animated, isFalse);

      // Release after scrolling up (< 0.65) -> snaps fully visible (0.0).
      tracker.handleScrollEnd(pixels: 96, collapseExtent: extent);
      expect(progress, 0.0);
      expect(writes.last.animated, isTrue);
    });

    test('protects top overscroll bounce, bottom bounce, and top edge', () {
      var progress = 0.0;
      final tracker = NativeTopTabScrollTracker(
        readProgress: () => progress,
        writeProgress: (value, {required bool animated}) => progress = value,
      );

      // Pull-to-refresh bounce back toward 0 (pixels <= 0) never hides bar.
      tracker.handleUpdate(
        pixels: -12,
        maxScrollExtent: 1000,
        scrollDelta: 15,
        collapseExtent: 60,
      );
      expect(progress, 0.0);

      // Scroll partway down near top (pixels = 20 < extent * 0.5) -> snaps open.
      tracker.handleUpdate(
        pixels: 20,
        maxScrollExtent: 1000,
        scrollDelta: 20,
        collapseExtent: 60,
      );
      expect(progress, closeTo(20 / 60, 0.001));
      tracker.handleScrollEnd(pixels: 20, collapseExtent: 60);
      expect(progress, 0.0);

      // Bottom rubber-band bounce is ignored.
      progress = 1.0;
      tracker.handleUpdate(
        pixels: 1020,
        maxScrollExtent: 1000,
        scrollDelta: -30,
        collapseExtent: 60,
      );
      expect(progress, 1.0);

      // Non-scrollable short feed always keeps bar visible.
      tracker.handleUpdate(
        pixels: 10,
        maxScrollExtent: 0,
        scrollDelta: 10,
        collapseExtent: 60,
      );
      expect(progress, 0.0);
    });
  });
}
