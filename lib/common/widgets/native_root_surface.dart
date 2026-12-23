import 'package:PiliPlus/common/widgets/rail_page_view.dart';
import 'package:flutter/widgets.dart';

/// While raised, the root leaves its native rail unpainted. A detail page
/// paints its own full background above the original UIKit tabs. The native
/// tabs are never faded, cropped or replaced by Flutter controls.
class NativeRootSurface extends StatelessWidget {
  const NativeRootSurface({super.key, this.raised = true, required this.child});
  final bool raised;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final viewport = RailViewportScope.of(context);
    final insets = raised
        ? viewport?.insets ?? EdgeInsets.zero
        : EdgeInsets.zero;
    return ClipRect(
      clipper: _RootPageClip(
        insets.left > insets.right ? insets.left : 0,
        insets.right >= insets.left ? insets.right : 0,
      ),
      child: child,
    );
  }
}

class _RootPageClip extends CustomClipper<Rect> {
  const _RootPageClip(this.left, this.right);
  final double left, right;
  @override
  Rect getClip(Size size) => Rect.fromLTWH(
    left.clamp(0, size.width),
    0,
    (size.width - left - right).clamp(0, size.width),
    size.height,
  );
  @override
  bool shouldReclip(_RootPageClip oldClipper) =>
      oldClipper.right != right || oldClipper.left != left;
}
