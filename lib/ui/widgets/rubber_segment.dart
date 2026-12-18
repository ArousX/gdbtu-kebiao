import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

class RubberSegmentItem<T> {
  final T value;
  final String label;
  final IconData? icon;

  const RubberSegmentItem({
    required this.value,
    required this.label,
    this.icon,
  });
}

/// Native Flutter port of React Bits `<RubberSegment />`:
/// - Two-phase rubber stretch on tap (dilate across old & new slot -> spring
///   contraction with subtle trailing-edge squash & relax)
/// - Draggable & flickable thumb with rubber-band edge overdrag
/// - Exact dual-layer clipped active-text reveal as the thumb sweeps across labels
class RubberSegment<T> extends StatefulWidget {
  final List<RubberSegmentItem<T>> items;
  final T value;
  final ValueChanged<T> onChanged;
  final Color? trackColor;
  final Color? thumbColor;
  final Color? textColor;
  final Color? activeTextColor;
  final double height;
  final double fontSize;
  final double radius;
  final double inset;
  final double stretch; // 0..100
  final double squash; // px
  final double speed;
  final double glide; // 0..100
  final bool draggable;
  final bool expand;
  final double? width;

  const RubberSegment({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    this.trackColor,
    this.thumbColor,
    this.textColor,
    this.activeTextColor,
    this.height = 36,
    this.fontSize = 13,
    this.radius = 11,
    this.inset = 3,
    this.stretch = 100,
    this.squash = 3,
    this.speed = 1.0,
    this.glide = 75,
    this.draggable = true,
    this.expand = false,
    this.width,
  });

  @override
  State<RubberSegment<T>> createState() => _RubberSegmentState<T>();
}

class _RubberSegmentState<T> extends State<RubberSegment<T>>
    with TickerProviderStateMixin {
  static const double _rubberFactor = 0.55;
  static const double _deadzone = 4.0;
  static const double _flickVelocity = 140.0;

  late final AnimationController _edgeL;
  late final AnimationController _edgeR;

  double _innerWidth = 0;
  int _committedIndex = 0;
  int _gen = 0;
  Timer? _handoffTimer;

  // Drag state
  bool _dragging = false;
  bool _dragOnThumb = false;
  double _dragStartX = 0;
  double _dragOffset = 0;
  double _dragWidth = 0;
  int? _pressedSlot;

  int get _selectedIndex {
    final idx = widget.items.indexWhere((e) => e.value == widget.value);
    return idx < 0 ? 0 : idx;
  }

  @override
  void initState() {
    super.initState();
    _committedIndex = _selectedIndex;
    _edgeL = AnimationController.unbounded(vsync: this)
      ..addListener(_onEdgeTick);
    _edgeR = AnimationController.unbounded(vsync: this)
      ..addListener(_onEdgeTick);
  }

  @override
  void didUpdateWidget(covariant RubberSegment<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final idx = _selectedIndex;
    if (!_dragging && idx != _committedIndex && _innerWidth > 0) {
      final from = _committedIndex;
      _committedIndex = idx;
      _travel(from, idx);
    }
  }

  @override
  void dispose() {
    _handoffTimer?.cancel();
    _edgeL.dispose();
    _edgeR.dispose();
    super.dispose();
  }

  void _onEdgeTick() {
    if (mounted) setState(() {});
  }

  double _slotLeft(int index) {
    if (widget.items.isEmpty || _innerWidth <= 0) return 0;
    return (_innerWidth / widget.items.length) * index;
  }

  double _slotRight(int index) {
    if (widget.items.isEmpty || _innerWidth <= 0) return 0;
    return (_innerWidth / widget.items.length) * (index + 1);
  }

  double _slotCenter(int index) => (_slotLeft(index) + _slotRight(index)) / 2;

  void _jumpTo(int index) {
    _handoffTimer?.cancel();
    _gen++;
    _edgeL.value = _slotLeft(index);
    _edgeR.value = _slotRight(index);
  }

  double _rubberOverdrag(double over, double dim) {
    if (dim <= 0) return 0;
    return (over * dim * _rubberFactor) / (dim + _rubberFactor * over.abs());
  }

  double _projectVelocity(double v) {
    final d = 1.0 - 0.1 * math.pow(0.05, widget.glide / 100.0).toDouble();
    return ((v / 1000.0) * d) / (1.0 - d);
  }

  int _nearestSlot(double centerX) {
    var best = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < widget.items.length; i++) {
      final dist = (_slotCenter(i) - centerX).abs();
      if (dist < bestDist) {
        bestDist = dist;
        best = i;
      }
    }
    return best;
  }

  int _slotAtLocalX(double x) {
    if (widget.items.isEmpty || _innerWidth <= 0) return 0;
    final slotW = _innerWidth / widget.items.length;
    return (x / slotW).floor().clamp(0, widget.items.length - 1);
  }

  Duration _scaledMs(int baseMs) =>
      Duration(milliseconds: math.max(16, (baseMs / widget.speed).round()));

  void _travel(int from, int to) {
    if (_innerWidth <= 0) return;
    _handoffTimer?.cancel();
    _gen++;
    final reduce = MediaQuery.of(context).disableAnimations;
    final bL = _slotLeft(to);
    final bR = _slotRight(to);
    if (reduce) {
      _edgeL.value = bL;
      _edgeR.value = bR;
      return;
    }

    final aL = _slotLeft(from);
    final aR = _slotRight(from);
    final u = (widget.stretch / 100.0).clamp(0.0, 1.0);
    final dilateL = bL + (math.min(aL, bL) - bL) * u;
    final dilateR = bR + (math.max(aR, bR) - bR) * u;

    const easeOut = Cubic(0.23, 1.0, 0.32, 1.0);
    final dilateDur = _scaledMs(190);
    _edgeL.animateTo(dilateL, duration: dilateDur, curve: easeOut);
    _edgeR.animateTo(dilateR, duration: dilateDur, curve: easeOut);

    _handoffTimer = Timer(_scaledMs(150), () {
      if (mounted) _land(to, velocity: 0, flick: false, withSquash: true);
    });
  }

  void _land(
    int to, {
    required double velocity,
    required bool flick,
    required bool withSquash,
  }) {
    final bL = _slotLeft(to);
    final bR = _slotRight(to);
    final g = ++_gen;
    final currentCenter = (_edgeL.value + _edgeR.value) / 2;
    final targetCenter = (bL + bR) / 2;
    final dir = targetCenter >= currentCenter ? 1.0 : -1.0;

    final lead = dir > 0 ? _edgeR : _edgeL;
    final leadTo = dir > 0 ? bR : bL;
    final trail = dir > 0 ? _edgeL : _edgeR;
    final trailTo = dir > 0 ? bL : bR;

    final clampedV = velocity.clamp(-1800.0, 1800.0);
    final leadSpring = SpringDescription.withDampingRatio(
      mass: 1.0,
      stiffness: flick ? 290.0 : 420.0,
      ratio: flick ? 0.78 : 0.96,
    );
    lead.animateWith(SpringSimulation(leadSpring, lead.value, leadTo, clampedV));

    final trailSpring = SpringDescription.withDampingRatio(
      mass: 1.0,
      stiffness: 420.0,
      ratio: 0.96,
    );

    if (!withSquash || widget.squash <= 0) {
      trail.animateWith(
        SpringSimulation(trailSpring, trail.value, trailTo, clampedV),
      );
      return;
    }

    final squashTarget = trailTo + dir * widget.squash;
    trail
        .animateWith(
          SpringSimulation(trailSpring, trail.value, squashTarget, clampedV),
        )
        .whenComplete(() {
      if (!mounted || _gen != g) return;
      final relaxSpring = SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 560.0,
        ratio: 1.0,
      );
      trail.animateWith(
        SpringSimulation(relaxSpring, trail.value, trailTo, 0),
      );
    });
  }

  void _commitIndex(int idx) {
    _committedIndex = idx;
    HapticFeedback.selectionClick();
    if (widget.items[idx].value != widget.value) {
      widget.onChanged(widget.items[idx].value);
    }
  }

  void _onPointerDown(Offset localPos) {
    final x = localPos.dx - widget.inset - 1.0;
    final slot = _slotAtLocalX(x);
    final onThumb =
        widget.draggable && x >= _edgeL.value - 2 && x <= _edgeR.value + 2;
    _dragStartX = x;
    _dragOnThumb = onThumb;
    _dragging = false;
    _dragOffset = x - _edgeL.value;
    _dragWidth = (_edgeR.value - _edgeL.value).abs();

    if (onThumb) {
      _handoffTimer?.cancel();
      _gen++;
      _edgeL.stop();
      _edgeR.stop();
    } else {
      setState(() => _pressedSlot = slot);
    }
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (!_dragOnThumb || _innerWidth <= 0) return;
    final x = details.localPosition.dx - widget.inset - 1.0;
    if (!_dragging) {
      if ((x - _dragStartX).abs() < _deadzone) return;
      _dragging = true;
      _dragOffset = x - _edgeL.value;
      _dragWidth = _slotRight(_committedIndex) - _slotLeft(_committedIndex);
    }

    final reduce = MediaQuery.of(context).disableAnimations;
    final l = x - _dragOffset;
    final maxL = (_innerWidth - _dragWidth).clamp(0.0, _innerWidth);
    if (reduce) {
      final c = l.clamp(0.0, maxL);
      _edgeL.value = c;
      _edgeR.value = c + _dragWidth;
    } else if (l < 0) {
      _edgeL.value = 0;
      _edgeR.value = _dragWidth - _rubberOverdrag(-l, _dragWidth);
    } else if (l > maxL) {
      _edgeR.value = _innerWidth;
      _edgeL.value = maxL + _rubberOverdrag(l - maxL, _dragWidth);
    } else {
      _edgeL.value = l;
      _edgeR.value = l + _dragWidth;
    }
  }

  void _onDragOrTapEnd({double velocity = 0, Offset? tapPosition}) {
    setState(() => _pressedSlot = null);
    if (_dragging) {
      _dragging = false;
      final flick = velocity.abs() > _flickVelocity;
      final center = (_edgeL.value + _edgeR.value) / 2;
      var to = _nearestSlot(center + _projectVelocity(velocity));
      if (flick && to == _committedIndex) {
        to = (to + velocity.sign.toInt()).clamp(0, widget.items.length - 1);
      }
      _commitIndex(to);
      if (MediaQuery.of(context).disableAnimations) {
        _jumpTo(to);
      } else {
        _land(to, velocity: velocity, flick: flick, withSquash: flick);
      }
      return;
    }

    if (tapPosition != null) {
      final x = tapPosition.dx - widget.inset - 1.0;
      final slot = _slotAtLocalX(x);
      if (slot != _committedIndex) {
        final from = _committedIndex;
        _commitIndex(slot);
        _travel(from, slot);
      } else if (_dragOnThumb) {
        _land(_committedIndex, velocity: 0, flick: false, withSquash: false);
      }
    } else if (_dragOnThumb) {
      _land(_committedIndex, velocity: 0, flick: false, withSquash: false);
    }
  }

  Widget _buildLabelRow({required Color color, required double opacity}) {
    return Row(
      children: List.generate(widget.items.length, (i) {
        final item = widget.items[i];
        final isPressed = _pressedSlot == i;
        return Expanded(
          child: AnimatedScale(
            scale: isPressed ? 0.95 : 1.0,
            duration: const Duration(milliseconds: 120),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (item.icon != null) ...[
                      Icon(
                        item.icon,
                        size: widget.fontSize + 2,
                        color: color.withValues(alpha: opacity),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: widget.fontSize,
                          fontWeight: opacity > 0.9
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: color.withValues(alpha: opacity),
                          height: 1.0,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final track = widget.trackColor ??
        (isDark ? const Color(0xFF222733) : const Color(0xFFE7EBF2));
    final thumb = widget.thumbColor ??
        (isDark ? const Color(0xFFFAFAFA) : const Color(0xFF18181B));
    final idleText = widget.textColor ??
        (isDark ? const Color(0xFFFAFAFA) : const Color(0xFF18181B));
    final activeText = widget.activeTextColor ??
        (isDark ? const Color(0xFF18181B) : const Color(0xFFFFFFFF));

    const double borderWidth = 1.0;
    final thumbRadius = math.max(0.0, widget.radius - widget.inset - borderWidth);
    final innerHeight =
        math.max(0.0, widget.height - (widget.inset + borderWidth) * 2);

    final resolvedWidth = widget.expand
        ? double.infinity
        : (widget.width ?? widget.items.length * 58.0 + widget.inset * 2);

    return SizedBox(
      width: resolvedWidth,
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final totalW = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : widget.items.length * 58.0 + widget.inset * 2;
          final nextInnerW =
              math.max(0.0, totalW - (widget.inset + borderWidth) * 2);

          if ((nextInnerW - _innerWidth).abs() > 0.5 && nextInnerW > 0) {
            _innerWidth = nextInnerW;
            _edgeL.value = _slotLeft(_committedIndex);
            _edgeR.value = _slotRight(_committedIndex);
          }

          final l = _edgeL.value.clamp(0.0, _innerWidth);
          final r = _edgeR.value.clamp(l, _innerWidth);

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _onPointerDown(d.localPosition),
            onTapUp: (d) => _onDragOrTapEnd(tapPosition: d.localPosition),
            onTapCancel: () => setState(() => _pressedSlot = null),
            onHorizontalDragStart: (d) => _onPointerDown(d.localPosition),
            onHorizontalDragUpdate: _onHorizontalDragUpdate,
            onHorizontalDragEnd: (d) =>
                _onDragOrTapEnd(velocity: d.primaryVelocity ?? 0),
            onHorizontalDragCancel: () => _onDragOrTapEnd(),
            child: Container(
              width: totalW,
              height: widget.height,
              padding: EdgeInsets.all(widget.inset),
              decoration: BoxDecoration(
                color: track,
                borderRadius: BorderRadius.circular(widget.radius),
                border: Border.all(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.05),
                ),
              ),
              child: Stack(
                children: [
                  // Bottom idle labels (70% opacity)
                  SizedBox(
                    height: innerHeight,
                    child: _buildLabelRow(color: idleText, opacity: 0.72),
                  ),
                  // Clipped rubber thumb + revealed active labels
                  Positioned.fill(
                    child: ClipPath(
                      clipper: _ThumbRRectClipper(
                        left: l,
                        right: r,
                        radius: thumbRadius,
                      ),
                      child: Container(
                        color: thumb,
                        child: _buildLabelRow(color: activeText, opacity: 1.0),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ThumbRRectClipper extends CustomClipper<Path> {
  final double left;
  final double right;
  final double radius;

  _ThumbRRectClipper({
    required this.left,
    required this.right,
    required this.radius,
  });

  @override
  Path getClip(Size size) {
    final rect = Rect.fromLTRB(left, 0, right, size.height);
    return Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
  }

  @override
  bool shouldReclip(covariant _ThumbRRectClipper oldClipper) =>
      oldClipper.left != left ||
      oldClipper.right != right ||
      oldClipper.radius != radius;
}
