/*
 * This file is part of PiliPlus
 *
 * PiliPlus is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * PiliPlus is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with PiliPlus.  If not, see <https://www.gnu.org/licenses/>.
 */

// ignore_for_file: library_private_types_in_public_api

import 'package:PiliPlus/common/widgets/slotted_helper.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/gestures.dart' show TapGestureRecognizer, HitTestTarget;
import 'package:flutter/rendering.dart'
    show BoxHitTestResult, OpacityLayer, HitTestEntry;
import 'package:flutter/widgets.dart';
import 'package:piliplus_share/video_box_constraints.dart';

const _kMinHeight = 56.0;

const _itemWidth = 42.0;
const _itemHeight = 34.0;

const _leadingWidth = _itemWidth * 2;
const _leadingC = BoxConstraints.tightFor(
  width: _leadingWidth,
  height: _itemHeight,
);

const _actionC = BoxConstraints.tightFor(
  width: _itemWidth,
  height: _itemHeight,
);

enum _OverlayType { leading, content, action }

class PlayerOverlayLayout
    extends SlottedMultiChildRenderObjectWidget<_OverlayType, RenderBox> {
  const PlayerOverlayLayout({
    super.key,
    required this.color,
    this.padding = EdgeInsets.zero,
    this.minHeight = _kMinHeight,
    required this.onPlay,
    required this.onScrollRatioChanged,
    required this.leading,
    required this.content,
    required this.action,
  });

  final Color color;

  /// 背景铺满，按钮避开的边距（iPhone Duo 合上时竖状态栏里的摄像头，展开竖屏时状态栏行）
  final EdgeInsets padding;
  final double minHeight;
  final VoidCallback onPlay;
  final ValueChanged<double> onScrollRatioChanged;

  final Widget leading;
  final Widget content;
  final Widget action;

  @override
  Iterable<_OverlayType> get slots => _OverlayType.values;

  @override
  Widget? childForSlot(slot) => switch (slot) {
    .leading => leading,
    .content => content,
    .action => action,
  };

  @override
  _RenderPlayerOverlayLayout createRenderObject(BuildContext context) {
    return _RenderPlayerOverlayLayout(
      color: color,
      padding: padding,
      minHeight: minHeight,
      onPlay: onPlay,
      onScrollRatioChanged: onScrollRatioChanged,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPlayerOverlayLayout renderObject,
  ) {
    renderObject
      ..color = color
      ..padding = padding
      ..minHeight = minHeight;
  }
}

class _RenderPlayerOverlayLayout extends RenderBox
    with SlottedContainerRenderObjectMixin<_OverlayType, RenderBox> {
  RenderBox get leading => childForSlot(.leading)!;
  RenderBox get content => childForSlot(.content)!;
  RenderBox get action => childForSlot(.action)!;

  _RenderPlayerOverlayLayout({
    required this._color,
    required this._padding,
    double minHeight = _kMinHeight,
    required VoidCallback onPlay,
    required this._onScrollRatioChanged,
  }) : _minHeight = minHeight,
       _paint = Paint()
         ..color = _color
         ..isAntiAlias = false {
    _tapGestureRecognizer = TapGestureRecognizer()..onTap = onPlay;
  }

  bool _invisible = true;
  double _scrollRatio = 0.0;
  final ValueChanged<double> _onScrollRatioChanged;
  void _updateScrollRatio(double scrollRatio) {
    if (_scrollRatio == scrollRatio) return;

    _scrollRatio = scrollRatio;
    _invisible = scrollRatio <= 0;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _onScrollRatioChanged(scrollRatio),
    );
  }

  Color _color;
  final Paint _paint;
  set color(Color value) {
    if (_color == value) return;
    _color = value;
    _paint.color = value;
    markNeedsPaint();
  }

  EdgeInsets _padding;
  set padding(EdgeInsets value) {
    if (_padding == value) return;
    _padding = value;
    markNeedsLayout();
  }

  double _minHeight;
  set minHeight(double value) {
    if (_minHeight == value) return;
    _minHeight = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final constraints = this.constraints;
    final maxWidth = constraints.maxWidth;
    final maxHeight = constraints.maxHeight;
    size = constraints.biggest;

    final padding = _padding;
    final barHeight = _minHeight - padding.top - padding.bottom;
    final itemDy = padding.top + (barHeight - _itemHeight) / 2;
    final leading = this.leading..layout(_leadingC);
    setOffset(leading, Offset(padding.left, itemDy));

    final content = this.content;
    final contentSize =
        (content..layout(constraints.loosen(), parentUsesSize: true)).size;
    setOffset(
      content,
      Offset(
        padding.left +
            (maxWidth - padding.horizontal - contentSize.width) / 2,
        padding.top + (barHeight - contentSize.height) / 2,
      ),
    );

    final action = this.action..layout(_actionC);
    setOffset(
      action,
      Offset(maxWidth - padding.right - _itemWidth, itemDy),
    );

    if (constraints is VideoBoxConstraints) {
      final minVideoHeight = constraints.minVideoHeight;
      if (minVideoHeight > maxHeight) {
        final denom = (minVideoHeight - _minHeight).toPrecision(2);
        final scrollRatio = denom <= 0
            ? 1.0
            : (minVideoHeight - maxHeight).toPrecision(2) / denom;
        _updateScrollRatio(clampDouble(scrollRatio, 0.0, 1.0));
      } else {
        _updateScrollRatio(0.0);
      }
    } else {
      _updateScrollRatio(0.0);
    }
  }

  @override
  bool paintsChild(RenderBox child) {
    return !_invisible;
  }

  void _onPaint(PaintingContext context, Offset offset) {
    void doPaint(RenderBox child) {
      context.paintChild(child, getOffset(child) + offset);
    }

    final size = this.size;
    context.canvas.drawRect(offset & Size(size.width, size.height + 1), _paint);

    doPaint(leading);
    doPaint(content);
    doPaint(action);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_invisible) return;

    if (_scrollRatio > 0) {
      context.pushOpacity(
        offset,
        (_scrollRatio * 255.0).round().clamp(0, 255),
        _onPaint,
        oldLayer: layer as OpacityLayer?,
      );
    } else {
      layer = null;
      _onPaint(context, offset);
    }
  }

  late final TapGestureRecognizer _tapGestureRecognizer;

  @override
  void dispose() {
    _tapGestureRecognizer
      ..onTap = null
      ..dispose();
    super.dispose();
  }

  @override
  void handleEvent(PointerEvent event, HitTestEntry<HitTestTarget> entry) {
    if (event is PointerDownEvent) {
      _tapGestureRecognizer.addPointer(event);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (_invisible) return false;
    for (final child in children) {
      final isHit = onHitTest(child, result, position: position);
      if (isHit) return true;
    }
    return true;
  }
}
