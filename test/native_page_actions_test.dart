import 'package:PiliPlus/utils/ios/native_page_actions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'initial video controls are visual only until real handler registers',
    () async {
      late Map<String, Object> state;
      final registry = NativePageActionRegistry(
        onChanged: (value) => state = value,
      );
      final page = Object();
      const actions = [NativePageAction(id: 'fullscreen', title: '全屏')];
      registry.setTopPage(page, backOnly: false, initialActions: actions);
      expect((state['items'] as List).single, containsPair('id', 'fullscreen'));
      expect(state['owner'], 0);
      await registry.handle(owner: 0, id: 'fullscreen');
      final called = <String>[];
      registry.register(page: page, actions: actions, handler: called.add);
      await registry.handle(owner: state['owner'] as int, id: 'fullscreen');
      expect(called, ['fullscreen']);
      registry.setTopPage(Object());
      expect(state['items'], isEmpty);
    },
  );
  const like = NativePageAction(id: 'like', title: '点赞', count: '428');
  test(
    'commands stay with their route across modals and stacked details',
    () async {
      late Map<String, Object> state;
      final registry = NativePageActionRegistry(
        onChanged: (value) => state = value,
      );
      final first = Object();
      final second = Object();
      final modal = Object();
      final called = <String>[];
      registry
        ..setTopPage(first)
        ..register(
          page: first,
          actions: [like],
          handler: (id) => called.add('first:$id'),
        );
      final firstOwner = state['owner'] as int;
      registry.register(
        page: second,
        actions: [like],
        handler: (id) => called.add('second:$id'),
      );
      expect(state['owner'], firstOwner);
      registry.setTopPage(second);
      final secondOwner = state['owner'] as int;
      await registry.handle(owner: firstOwner, id: 'like');
      expect(called, isEmpty);
      await registry.handle(owner: secondOwner, id: 'like');
      expect(called, ['second:like']);
      registry.setTopPage(modal);
      expect(state['items'], isEmpty);
      await registry.handle(owner: secondOwner, id: 'like');
      expect(called.length, 1);
      registry.setTopPage(first);
      expect(state['owner'], firstOwner);
      await registry.handle(owner: firstOwner, id: 'like');
      expect(called.last, 'first:like');
    },
  );

  test(
    'updates keep owner stable; disabled and removed actions cannot dispatch',
    () async {
      late Map<String, Object> state;
      final registry = NativePageActionRegistry(
        onChanged: (value) => state = value,
      );
      final page = Object();
      final called = <String>[];
      registry
        ..setTopPage(page)
        ..register(page: page, actions: [like], handler: called.add);
      final owner = state['owner'] as int;
      registry.register(
        page: page,
        actions: [
          const NativePageAction(
            id: 'like',
            title: '点赞',
            count: '429',
            selected: true,
          ),
          const NativePageAction(id: 'compose', title: '写评论', enabled: false),
        ],
        handler: called.add,
      );
      expect(state['owner'], owner);
      expect((state['items'] as List).first, containsPair('selected', true));
      await registry.handle(owner: owner, id: 'compose');
      await registry.handle(owner: owner, id: 'unknown');
      expect(called, isEmpty);
      registry.unregister(page);
      expect(state['items'], isEmpty);
      await registry.handle(owner: owner, id: 'like');
      expect(called, isEmpty);
      registry.register(page: page, actions: [like], handler: called.add);
      expect(state['owner'], isNot(owner));
      await registry.handle(owner: owner, id: 'like');
      expect(called, isEmpty);
    },
  );
  test('stacked videos reject covered updates and stale disposal', () {
    final a = Object(), b = Object();
    final published = <Map<String, Object>>[];
    final registry = NativePageActionRegistry(onChanged: published.add);
    const playing = NativeVideoChrome(
      controlsVisible: false,
      fullScreen: false,
      locked: false,
    );
    const paused = NativeVideoChrome(
      controlsVisible: true,
      fullScreen: false,
      locked: false,
      paused: true,
    );
    registry
      ..register(
        page: a,
        actions: const [NativePageAction(id: 'home', title: '主页')],
        handler: (_) {},
        video: playing,
      )
      ..setTopPage(a, backOnly: false);
    final ownerA = published.last['owner'];
    registry
      ..register(
        page: b,
        actions: const [NativePageAction(id: 'home', title: '主页')],
        handler: (_) {},
        video: paused,
      )
      ..setTopPage(b, backOnly: false);
    final stateB = published.last;
    final count = published.length;
    registry.register(
      page: a,
      actions: const [NativePageAction(id: 'home', title: '主页')],
      handler: (_) {},
      video: playing,
    );
    expect(published.length, count);
    expect(published.last, stateB);
    registry
      ..setTopPage(a, backOnly: false)
      ..unregister(b);
    expect(published.last['owner'], ownerA);
    expect(published.last['backOnly'], false);
    expect(published.last['video'], playing.toMap());
  });

  test('topIndependent actions and nested menu items serialize and dispatch', () async {
    late Map<String, Object> state;
    final registry = NativePageActionRegistry(
      onChanged: (value) => state = value,
    );
    final page = Object();
    final called = <String>[];
    registry
      ..setTopPage(page)
      ..register(
        page: page,
        actions: const [
          NativePageAction(
            id: 'more',
            title: '更多',
            symbol: 'ellipsis',
            placement: 'topIndependent',
            menu: [
              NativePageMenuItem(
                id: 'more:save',
                title: '保存动态',
                symbol: 'square.and.arrow.down',
              ),
              NativePageMenuItem(
                id: 'more:report',
                title: '举报',
                symbol: 'exclamationmark.triangle',
                destructive: true,
              ),
              NativePageMenuItem(
                id: 'more:disabled',
                title: '禁用项',
                enabled: false,
              ),
            ],
          ),
          NativePageAction(
            id: 'splitRatio',
            title: '页面比例调节',
            symbol: 'rectangle.split.2x1',
            placement: 'topIndependent',
          ),
        ],
        handler: called.add,
      );
    final items = state['items'] as List;
    expect(items.length, 2);
    expect(items[0], containsPair('placement', 'topIndependent'));
    final menu = (items[0] as Map)['menu'] as List;
    expect(menu.length, 3);
    expect(menu[1], containsPair('destructive', true));
    final owner = state['owner'] as int;
    await registry.handle(owner: owner, id: 'more:save');
    await registry.handle(owner: owner, id: 'more:report');
    await registry.handle(owner: owner, id: 'more:disabled');
    await registry.handle(owner: owner, id: 'splitRatio');
    expect(called, ['more:save', 'more:report', 'splitRatio']);
  });

  test(
    'article favorite, browser-in-more, and article-list sort menu dispatch cleanly',
    () async {
      late Map<String, Object> state;
      final registry = NativePageActionRegistry(
        onChanged: (value) => state = value,
      );
      final articlePage = Object();
      final listPage = Object();
      final called = <String>[];
      registry
        ..setTopPage(articlePage)
        ..register(
          page: articlePage,
          actions: const [
            NativePageAction(
              id: 'more',
              title: '更多',
              symbol: 'ellipsis',
              placement: 'topIndependent',
              menu: [
                NativePageMenuItem(
                  id: 'more:openInBrowser',
                  title: '浏览器打开',
                  symbol: 'safari',
                ),
                NativePageMenuItem(
                  id: 'more:share',
                  title: '分享',
                  symbol: 'square.and.arrow.up',
                ),
              ],
            ),
            NativePageAction(
              id: 'favorite',
              title: '收藏',
              symbol: 'star.fill',
              selected: true,
              count: '12',
            ),
          ],
          handler: called.add,
        );
      final articleOwner = state['owner'] as int;
      final items = (state['items'] as List).cast<Map<String, Object>>();
      expect(items.first['placement'], 'topIndependent');
      expect(
        (items.first['menu'] as List).map((e) => (e as Map)['id']),
        ['more:openInBrowser', 'more:share'],
      );
      expect(items[1]['id'], 'favorite');
      expect(items[1]['selected'], true);
      await registry.handle(owner: articleOwner, id: 'more:openInBrowser');
      await registry.handle(owner: articleOwner, id: 'favorite');
      expect(called, ['more:openInBrowser', 'favorite']);

      registry
        ..setTopPage(listPage)
        ..register(
          page: listPage,
          actions: const [
            NativePageAction(
              id: 'sort',
              title: '排序方式',
              symbol: 'arrow.up.arrow.down',
              placement: 'topIndependent',
              menu: [
                NativePageMenuItem(
                  id: 'sort:asc',
                  title: '正序',
                  symbol: 'checkmark',
                ),
                NativePageMenuItem(id: 'sort:desc', title: '倒序'),
              ],
            ),
            NativePageAction(
              id: 'openInBrowser',
              title: '浏览器打开',
              symbol: 'safari',
              placement: 'topIndependent',
            ),
          ],
          handler: called.add,
        );
      final listOwner = state['owner'] as int;
      await registry.handle(owner: listOwner, id: 'sort:desc');
      await registry.handle(owner: listOwner, id: 'openInBrowser');
      expect(called.skip(2), ['sort:desc', 'openInBrowser']);
    },
  );
}
