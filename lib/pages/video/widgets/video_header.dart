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

import 'package:PiliPlus/common/style.dart';
import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/rendering.dart'
    show SliverGeometry, RenderSliverSingleBoxAdapter, SliverConstraints;
import 'package:material_ui/material_ui.dart';
import 'package:piliplus_share/video_box_constraints.dart';

const _kMinExtent = kToolbarHeight;

typedef VideoHeaderCallback = void Function(
  double videoHeight,
  double minVideoHeight,
  double maxVideoHeight,
);

class VideoHeader extends SingleChildRenderObjectWidget {
  const VideoHeader({
    super.key,
    required this.isVertical,
    required this.isFullScreen,
    required this.padding,
    required this.callback,
    this.minExtent = _kMinExtent,
    this.maxHeightLimit,
    this.onCollapsedChanged,
    required super.child,
  });

  final bool isVertical;
  final bool isFullScreen;
  final EdgeInsets padding;
  final VideoHeaderCallback callback;
  final double minExtent;
  final double? maxHeightLimit;
  final ValueChanged<bool>? onCollapsedChanged;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderVideoHeader(
      isVertical: isVertical,
      isFullScreen: isFullScreen,
      padding: padding,
      callback: callback,
      minExtent: minExtent,
      maxHeightLimit: maxHeightLimit,
      onCollapsedChanged: onCollapsedChanged,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderVideoHeader renderObject,
  ) {
    renderObject
      ..padding = padding
      ..isVertical = isVertical
      ..isFullScreen = isFullScreen
      ..minExtent = minExtent
      ..maxHeightLimit = maxHeightLimit
      ..onCollapsedChanged = onCollapsedChanged;
  }
}

class _RenderVideoHeader extends RenderSliverSingleBoxAdapter {
  _RenderVideoHeader({
    required bool isVertical,
    required bool isFullScreen,
    required this.padding,
    required VideoHeaderCallback callback,
    double minExtent = _kMinExtent,
    double? maxHeightLimit,
    this.onCollapsedChanged,
  }) : _isVertical = isVertical,
       _isFullScreen = isFullScreen,
       _callback = callback,
       _minExtent = minExtent,
       _maxHeightLimit = maxHeightLimit;

  final VideoHeaderCallback _callback;
  ValueChanged<bool>? onCollapsedChanged;
  bool? _collapsed;

  double _minExtent;
  set minExtent(double value) {
    if (_minExtent == value) return;
    _minExtent = value;
    markNeedsLayout();
  }

  double? _maxHeightLimit;
  set maxHeightLimit(double? value) {
    if (_maxHeightLimit == value) return;
    _maxHeightLimit = value;
    _constraints = null;
    markNeedsLayout();
  }

  EdgeInsets padding;

  bool _isFullScreen;
  bool get isFullScreen => _isFullScreen;
  set isFullScreen(bool value) {
    if (_isFullScreen == value) return;
    _isFullScreen = value;
    markNeedsLayout();
  }

  bool _isVertical;
  bool get isVertical => _isVertical;
  set isVertical(bool value) {
    if (_isVertical == value) return;
    _isVertical = value;
    markNeedsLayout();
  }

  late double _videoHeight;
  late double _minVideoHeight;
  late double _maxVideoHeight;
  SliverConstraints? _constraints;
  void _initIfNeeded(SliverConstraints constraints) {
    if (_constraints == constraints) {
      _initVideoHeight();
      return;
    }

    _constraints = constraints;
    final crossExtent = constraints.crossAxisExtent;
    final mainExtent = constraints.viewportMainAxisExtent + padding.top;
    final double shortestSide, longestSide;
    if (crossExtent > mainExtent) {
      longestSide = crossExtent;
      shortestSide = mainExtent;
    } else {
      longestSide = mainExtent;
      shortestSide = crossExtent;
    }
    _minVideoHeight = shortestSide / Style.aspectRatio16x9;
    _maxVideoHeight = math.max(longestSide * 0.65, shortestSide);
    if (_maxHeightLimit case final limit?) {
      _maxVideoHeight = math.min(_maxVideoHeight, limit);
      _minVideoHeight = math.min(_minVideoHeight, _maxVideoHeight);
    }
    _initVideoHeight();
  }

  void _initVideoHeight() {
    _videoHeight = isVertical ? _maxVideoHeight : _minVideoHeight;
    _callback(_videoHeight, _minVideoHeight, _maxVideoHeight);
  }

  @override
  void performLayout() {
    final constraints = this.constraints;

    void reportCollapsed(bool collapsed) {
      if (_collapsed != collapsed) {
        _collapsed = collapsed;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          onCollapsedChanged?.call(collapsed);
        });
      }
    }

    if (isFullScreen) {
      reportCollapsed(false);
      final crossExtent = constraints.crossAxisExtent;
      final mainExtent = constraints.viewportMainAxisExtent;
      child!.layout(
        VideoBoxConstraints.tightFor(
          width: crossExtent,
          height: mainExtent,
          videoHeight: mainExtent,
          minVideoHeight: mainExtent,
        ),
      );
      geometry = SliverGeometry(
        scrollExtent: mainExtent,
        paintExtent: mainExtent,
        layoutExtent: mainExtent,
        maxPaintExtent: mainExtent,
        maxScrollObstructionExtent: _minExtent,
        cacheExtent: mainExtent,
      );
    } else {
      _initIfNeeded(constraints);

      final double shrinkOffset = math.min(
        constraints.scrollOffset,
        _videoHeight,
      );
      final childExtent = math.max(_minExtent, _videoHeight - shrinkOffset);
      reportCollapsed(childExtent <= _minExtent + 0.5);
      final childSize = Size(constraints.crossAxisExtent, childExtent);
      child!.layout(
        VideoBoxConstraints.tight(
          childSize,
          videoHeight: _videoHeight,
          minVideoHeight: _minVideoHeight,
        ),
      );
      final double effectiveRemainingPaintExtent = math.max(
        0,
        constraints.remainingPaintExtent - constraints.overlap,
      );
      final double layoutExtent = clampDouble(
        _videoHeight - constraints.scrollOffset,
        0.0,
        effectiveRemainingPaintExtent,
      );
      geometry = SliverGeometry(
        scrollExtent: _videoHeight,
        paintOrigin: constraints.overlap,
        paintExtent: math.min(childExtent, effectiveRemainingPaintExtent),
        layoutExtent: layoutExtent,
        maxPaintExtent: _videoHeight,
        maxScrollObstructionExtent: _minExtent,
        cacheExtent: layoutExtent > 0.0
            ? -constraints.cacheOrigin + layoutExtent
            : layoutExtent,
        hasVisualOverflow: false,
      );
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child != null && geometry!.visible) {
      context.paintChild(child!, offset);
    }
  }

  @override
  double childMainAxisPosition(RenderBox child) => 0.0;
}
