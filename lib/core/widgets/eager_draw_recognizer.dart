import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

/// Single-pointer gesture recognizer that claims the gesture arena immediately
/// on pointer-down so signature/drawing canvases never lose drags to parent
/// [TabBarView], [ListView], or dialog scrollables.
class EagerDrawGestureRecognizer extends OneSequenceGestureRecognizer {
  void Function(Offset localPosition)? onStart;
  void Function(Offset localPosition)? onUpdate;
  VoidCallback? onEnd;

  int? _activePointer;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    // Track only one active finger at a time so accidental palm/thumb contact
    // cannot jump the ink line across the canvas.
    if (_activePointer != null) return;
    _activePointer = event.pointer;
    startTrackingPointer(event.pointer, event.transform);
    resolve(GestureDisposition.accepted);
    onStart?.call(event.localPosition);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    if (event is PointerMoveEvent) {
      onUpdate?.call(event.localPosition);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _finish(event.pointer);
    }
  }

  void _finish(int pointer) {
    if (_activePointer != pointer) return;
    _activePointer = null;
    stopTrackingPointer(pointer);
    onEnd?.call();
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    if (_activePointer == pointer) {
      _activePointer = null;
      onEnd?.call();
    }
  }

  @override
  void dispose() {
    _activePointer = null;
    super.dispose();
  }

  @override
  String get debugDescription => 'eager draw';
}
