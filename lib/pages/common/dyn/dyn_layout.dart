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

import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/slotted_helper.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:flutter/rendering.dart' show BoxHitTestResult, RenderProxyBox;
import 'package:flutter/widgets.dart';

enum _DynLayoutType { left, right }

class DynLayout
    extends SlottedMultiChildRenderObjectWidget<_DynLayoutType, RenderBox> {
  const DynLayout({
    super.key,
    required this.left,
    this.right,
    this.ratio,
    this.horizontalPadding = true,
  });

  final Widget left;
  final Widget? right;
  final double? ratio;
  final bool horizontalPadding;

  @override
  Iterable<_DynLayoutType> get slots => _DynLayoutType.values;

  @override
  Widget? childForSlot(slot) => switch (slot) {
    .left => left,
    .right => right,
  };

  @override
  _RenderDynLayout createRenderObject(BuildContext context) {
    return _RenderDynLayout(
      ratio: ratio,
      horizontalPadding: horizontalPadding,
    );
  }

  @override
  void updateRenderObject(BuildContext context, _RenderDynLayout renderObject) {
    renderObject
      ..ratio = ratio
      ..horizontalPadding = horizontalPadding;
  }
}

class _RenderDynLayout extends RenderBox
    with SlottedContainerRenderObjectMixin<_DynLayoutType, RenderBox> {
  RenderBox get left => childForSlot(.left)!;
  RenderBox? get right => childForSlot(.right);

  _RenderDynLayout({required this._ratio, required this._horizontalPadding});

  double? _ratio;
  set ratio(double? value) {
    if (_ratio == value) return;
    _ratio = value;
    markNeedsLayout();
  }

  bool _horizontalPadding;
  set horizontalPadding(bool value) {
    if (_horizontalPadding == value) return;
    _horizontalPadding = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final constraints = this.constraints;
    size = constraints.biggest;

    final maxWidth = constraints.maxWidth;
    double padding = _horizontalPadding
        ? math.max(maxWidth / 2 - Grid.smallCardWidth, 0)
        : 0;

    final right = this.right;
    if (right == null) {
      final left = this.left
        ..layout(
          BoxConstraints(
            maxWidth: maxWidth - 2 * padding,
            maxHeight: constraints.maxHeight,
          ),
        );
      setOffset(left, Offset(padding, 0.0));
    } else {
      padding /= 4;
      final width = maxWidth - 2 * padding;
      final leftWidth = width * _ratio!;

      final left = this.left
        ..layout(
          BoxConstraints(
            maxWidth: leftWidth,
            maxHeight: constraints.maxHeight,
          ),
        );
      setOffset(left, Offset(padding, 0.0));

      right.layout(
        BoxConstraints(
          maxWidth: width - leftWidth,
          maxHeight: constraints.maxHeight,
        ),
      );
      setOffset(right, Offset(padding + leftWidth, 0.0));
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    void doPaint(RenderBox? child) {
      if (child != null) {
        context.paintChild(child, getOffset(child) + offset);
      }
    }

    doPaint(left);
    doPaint(right);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final type in _DynLayoutType.values) {
      final child = childForSlot(type);
      if (child == null) continue;
      final isHit = onHitTest(child, result, position: position);
      if (isHit) return true;
    }
    return false;
  }
}

class DynRatioLayout extends SingleChildRenderObjectWidget {
  const DynRatioLayout({
    super.key,
    this.rightInset = 0,
    required Widget super.child,
  });

  final double rightInset;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderDynRatioLayout(rightInset);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderDynRatioLayout renderObject,
  ) {
    renderObject.rightInset = rightInset;
  }
}

class _RenderDynRatioLayout extends RenderProxyBox {
  _RenderDynRatioLayout(this._rightInset);

  double _rightInset;
  set rightInset(double value) {
    if (_rightInset == value) return;
    _rightInset = value;
    markNeedsLayout();
  }

  Offset _offset = .zero;

  @override
  void performLayout() {
    final constraints = this.constraints;
    size = constraints.biggest;
    final childWidth = size.width / 4;
    child!.layout(
      BoxConstraints.tightFor(width: childWidth, height: 32),
    );
    final margin = math.max(16.0, _rightInset + 12.0);
    _offset = Offset(math.max(16.0, size.width - childWidth - margin), 56);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    context.paintChild(child!, offset + _offset);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    return result.addWithPaintOffset(
      offset: _offset,
      position: position,
      hitTest: (BoxHitTestResult result, Offset transformed) {
        assert(transformed == position - _offset);
        return child!.hitTest(result, position: transformed);
      },
    );
  }

  @override
  void applyPaintTransform(covariant RenderObject child, Matrix4 transform) {
    transform.translateByDouble(_offset.dx, _offset.dy, 0.0, 1.0);
  }
}
