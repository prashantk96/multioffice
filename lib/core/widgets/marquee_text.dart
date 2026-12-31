import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Displays [text] on a single line. If it fits within the available width, it
/// renders statically with zero animation overhead. If it would be clipped or
/// cropped, it smoothly scrolls horizontally like a marquee with brief pauses
/// at both ends and a soft edge fade.
///
/// Uses an intrinsic-safe custom [RenderProxyBox] instead of [LayoutBuilder] so
/// it works safely inside `AppBar`, `NavigationToolbar`, `IntrinsicWidth`,
/// `Chip`, `ListTile`, `AlertDialog`, and tight `Row` toolbars.
class MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final TextAlign textAlign;
  final double velocity; // logical pixels per second
  final Duration pauseDuration;
  final Duration endPauseDuration;
  final double fadeFraction;

  const MarqueeText(
    this.text, {
    super.key,
    this.style,
    this.textAlign = TextAlign.start,
    this.velocity = 34.0,
    this.pauseDuration = const Duration(milliseconds: 1100),
    this.endPauseDuration = const Duration(milliseconds: 900),
    this.fadeFraction = 0.08,
  });

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _pauseTimer;
  double _measuredMaxWidth = double.infinity;
  double _textWidth = 0.0;
  double _overflow = 0.0;
  bool _animating = false;
  bool _atEnd = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this)
      ..addStatusListener(_handleStatus);
  }

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
      _overflow = 0.0;
      _stopMarquee();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _pauseTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _stopMarquee() {
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _animating = false;
    _atEnd = false;
    _controller.stop();
    _controller.value = 0.0;
  }

  void _onAvailableWidth(double maxWidth, double textWidth, bool reduceMotion) {
    if (_disposed || !mounted) return;
    final prevOverflow = _overflow;
    _measuredMaxWidth = maxWidth;
    _textWidth = textWidth;

    final nextOverflow =
        (maxWidth.isFinite && maxWidth > 0 && !reduceMotion)
            ? (textWidth - maxWidth)
            : 0.0;

    if (nextOverflow <= 1.0) {
      if (_animating || prevOverflow > 1.0) {
        setState(() {
          _overflow = 0.0;
          _stopMarquee();
        });
      }
      return;
    }

    if (!_animating || (nextOverflow - prevOverflow).abs() > 1.0) {
      setState(() {
        _overflow = nextOverflow;
        _startMarquee();
      });
    }
  }

  void _startMarquee() {
    _pauseTimer?.cancel();
    _controller.stop();
    _controller.value = 0.0;
    _atEnd = false;
    _animating = true;

    final ms = (_overflow / widget.velocity * 1000.0)
        .round()
        .clamp(700, 9000);
    _controller.duration = Duration(milliseconds: ms);

    _pauseTimer = Timer(widget.pauseDuration, () {
      if (_disposed || !mounted || !_animating) return;
      _controller.forward(from: 0.0);
    });
  }

  void _handleStatus(AnimationStatus status) {
    if (_disposed || !mounted || !_animating) return;
    if (status == AnimationStatus.completed && !_atEnd) {
      _atEnd = true;
      _pauseTimer?.cancel();
      _pauseTimer = Timer(widget.endPauseDuration, () {
        if (_disposed || !mounted || !_animating) return;
        _controller.reverse(from: 1.0);
      });
    } else if (status == AnimationStatus.dismissed && _atEnd) {
      _atEnd = false;
      _pauseTimer?.cancel();
      _pauseTimer = Timer(widget.pauseDuration, () {
        if (_disposed || !mounted || !_animating) return;
        _controller.forward(from: 0.0);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveStyle =
        DefaultTextStyle.of(context).style.merge(widget.style);
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final painter = TextPainter(
      text: TextSpan(text: widget.text, style: effectiveStyle),
      maxLines: 1,
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout();

    final textWidth = painter.width;
    final textHeight = painter.height;
    final activeOverflow = (_measuredMaxWidth.isFinite &&
            _measuredMaxWidth > 0 &&
            !reduceMotion)
        ? (textWidth - _measuredMaxWidth)
        : 0.0;
    final shouldScroll = activeOverflow > 1.0;

    final Widget child;
    if (!shouldScroll) {
      child = Text(
        widget.text,
        style: effectiveStyle,
        textAlign: widget.textAlign,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
      );
    } else {
      final edgeFade = widget.fadeFraction.clamp(0.0, 0.2);
      child = ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: const [
            Colors.transparent,
            Colors.black,
            Colors.black,
            Colors.transparent,
          ],
          stops: [0.0, edgeFade * 0.5, 1.0 - edgeFade, 1.0],
        ).createShader(bounds),
        child: ClipRect(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, inner) {
              final dx = -Curves.easeInOut.transform(_controller.value) *
                  (activeOverflow + 4.0);
              return Transform.translate(
                offset: Offset(dx, 0),
                child: inner,
              );
            },
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: 0,
              maxWidth: double.infinity,
              child: Text(
                widget.text,
                style: effectiveStyle,
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ),
        ),
      );
    }

    return _MarqueeMeasureBox(
      intrinsicWidth: textWidth,
      intrinsicHeight: textHeight,
      onWidthMeasured: (maxW) {
        if ((maxW - _measuredMaxWidth).abs() > 0.5 ||
            (textWidth - _textWidth).abs() > 0.5) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _onAvailableWidth(maxW, textWidth, reduceMotion);
          });
        }
      },
      child: child,
    );
  }
}

class _MarqueeMeasureBox extends SingleChildRenderObjectWidget {
  final double intrinsicWidth;
  final double intrinsicHeight;
  final ValueChanged<double> onWidthMeasured;

  const _MarqueeMeasureBox({
    required this.intrinsicWidth,
    required this.intrinsicHeight,
    required this.onWidthMeasured,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderMarqueeMeasureBox(
      intrinsicWidth: intrinsicWidth,
      intrinsicHeight: intrinsicHeight,
      onWidthMeasured: onWidthMeasured,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderMarqueeMeasureBox renderObject,
  ) {
    renderObject
      ..intrinsicWidth = intrinsicWidth
      ..intrinsicHeight = intrinsicHeight
      ..onWidthMeasured = onWidthMeasured;
  }
}

class _RenderMarqueeMeasureBox extends RenderProxyBox {
  double _intrinsicWidth;
  double _intrinsicHeight;
  ValueChanged<double> onWidthMeasured;
  double? _lastReportedWidth;

  _RenderMarqueeMeasureBox({
    required double intrinsicWidth,
    required double intrinsicHeight,
    required this.onWidthMeasured,
  })  : _intrinsicWidth = intrinsicWidth,
        _intrinsicHeight = intrinsicHeight;

  set intrinsicWidth(double value) {
    if (_intrinsicWidth == value) return;
    _intrinsicWidth = value;
    markNeedsLayout();
  }

  set intrinsicHeight(double value) {
    if (_intrinsicHeight == value) return;
    _intrinsicHeight = value;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0.0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _intrinsicWidth.isFinite ? _intrinsicWidth : 0.0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      _intrinsicHeight.isFinite ? _intrinsicHeight : 0.0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _intrinsicHeight.isFinite ? _intrinsicHeight : 0.0;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final w = constraints.maxWidth.isFinite
        ? constraints.constrainWidth(_intrinsicWidth)
        : _intrinsicWidth;
    final h = constraints.constrainHeight(_intrinsicHeight);
    return Size(w.isFinite ? w : 0.0, h.isFinite ? h : 0.0);
  }

  @override
  void performLayout() {
    final maxW = constraints.maxWidth;
    final targetW = maxW.isFinite ? maxW : _intrinsicWidth;
    final childSize = Size(
      constraints.constrainWidth(targetW).clamp(0.0, double.maxFinite),
      constraints.constrainHeight(_intrinsicHeight).clamp(0.0, double.maxFinite),
    );
    if (child != null) {
      final childConstraints = maxW.isFinite
          ? BoxConstraints(
              minWidth: 0,
              maxWidth: maxW,
              minHeight: 0,
              maxHeight: constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : _intrinsicHeight,
            )
          : BoxConstraints.loose(Size(_intrinsicWidth, _intrinsicHeight));
      child!.layout(childConstraints, parentUsesSize: true);
      size = constraints.constrain(
        Size(
          child!.size.width.isFinite ? child!.size.width : childSize.width,
          child!.size.height.isFinite ? child!.size.height : childSize.height,
        ),
      );
    } else {
      size = childSize;
    }

    if (maxW.isFinite &&
        (_lastReportedWidth == null || (_lastReportedWidth! - maxW).abs() > 0.5)) {
      _lastReportedWidth = maxW;
      onWidthMeasured(maxW);
    }
  }
}
