import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// The leading page title doubles as a shortcut for the page's scroll view.
class ScrollTitle extends StatelessWidget {
  const ScrollTitle({
    super.key,
    required this.title,
    required this.onTap,
    required this.onLongPress,
  });

  final String title;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: 1,
      child: Semantics(
        button: true,
        onTap: onTap,
        onLongPress: onLongPress,
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          gestures: {
            TapGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  TapGestureRecognizer.new,
                  (recognizer) => recognizer.onTap = onTap,
                ),
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  LongPressGestureRecognizer
                >(
                  () => LongPressGestureRecognizer(
                    duration: const Duration(milliseconds: 200),
                  ),
                  (recognizer) => recognizer.onLongPress = onLongPress,
                ),
          },
          child: Text(title),
        ),
      ),
    );
  }
}

/// Go to the selected row when it lies outside the central 70% of the
/// viewport; otherwise go to the top. An absent selection also goes to the top.
void scrollFromTitleTap(
  ScrollPosition position, {
  required double? rowOffset,
  required double rowHeight,
  double topPadding = 0,
}) {
  final top = rowOffset == null ? null : rowOffset + topPadding;
  final edge = position.viewportDimension * 0.15;
  final visible =
      top != null &&
      top + rowHeight > position.pixels + edge &&
      top < position.pixels + position.viewportDimension - edge;
  _scrollFromTitle(
    position,
    visible ? position.minScrollExtent : rowOffset ?? position.minScrollExtent,
  );
}

void scrollFromTitleLongPress(ScrollPosition position) =>
    _scrollFromTitle(position, position.maxScrollExtent);

void _scrollFromTitle(ScrollPosition position, double offset) {
  unawaited(
    position.animateTo(
      offset.clamp(position.minScrollExtent, position.maxScrollExtent),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    ),
  );
}
