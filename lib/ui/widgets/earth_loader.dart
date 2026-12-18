// From Uiverse.io by Novaxlo - https://uiverse.io/Novaxlo/rotten-lionfish-4
// MIT License, Copyright (c) Novaxlo (Novaxlo)

import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Native Flutter port of the Uiverse.io Earth Loader by Novaxlo, with an
/// optional [completed] state that transitions into an emerald checkmark when
/// background sync finishes.
class EarthLoader extends StatefulWidget {
  final double size;
  final String label;
  final bool showLabel;
  final bool completed;
  final bool active;
  final Color waterColor;
  final Color landColor;
  final Color successColor;

  const EarthLoader({
    super.key,
    this.size = 120.0,
    this.label = 'Connecting...',
    this.showLabel = true,
    this.completed = false,
    this.active = true,
    this.waterColor = const Color(0xFF3344C1),
    this.landColor = const Color(0xFF7CC133),
    this.successColor = const Color(0xFF22C55E),
  });

  @override
  State<EarthLoader> createState() => _EarthLoaderState();
}

class _EarthLoaderState extends State<EarthLoader>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<int> _repaintTick = ValueNotifier<int>(0);
  double _elapsedSec = 0.0;
  Duration _lastTick = Duration.zero;
  double _completeMix = 0.0;

  // The 4 SVG landmass paths from the source (viewBox 0 0 200 200, translated by 100,100)
  static const List<String> _rawSvgPaths = [
    'M29.4,-17.4C33.1,1.8,27.6,16.1,11.5,31.6C-4.7,47,-31.5,63.6,-43,56C-54.5,48.4,-50.7,16.6,-41,-10.9C-31.3,-38.4,-15.6,-61.5,-1.4,-61C12.8,-60.5,25.7,-36.5,29.4,-17.4Z',
    'M31.7,-55.8C40.3,-50,45.9,-39.9,49.7,-29.8C53.5,-19.8,55.5,-9.9,53.1,-1.4C50.6,7.1,43.6,14.1,41.8,27.6C40.1,41.1,43.4,61.1,37.3,67C31.2,72.9,15.6,64.8,1.5,62.2C-12.5,59.5,-25,62.3,-31.8,56.7C-38.5,51.1,-39.4,37.2,-49.3,26.3C-59.1,15.5,-78,7.7,-77.6,0.2C-77.2,-7.2,-57.4,-14.5,-49.3,-28.4C-41.2,-42.4,-44.7,-63,-38.5,-70.1C-32.2,-77.2,-16.1,-70.8,-2.3,-66.9C11.6,-63,23.1,-61.5,31.7,-55.8Z',
    'M30.6,-49.2C42.5,-46.1,57.1,-43.7,67.6,-35.7C78.1,-27.6,84.6,-13.8,80.3,-2.4C76.1,8.9,61.2,17.8,52.5,29.1C43.8,40.3,41.4,53.9,33.7,64C26,74.1,13,80.6,2.2,76.9C-8.6,73.1,-17.3,59,-30.6,52.1C-43.9,45.3,-61.9,45.7,-74.1,38.2C-86.4,30.7,-92.9,15.4,-88.6,2.5C-84.4,-10.5,-69.4,-20.9,-60.7,-34.6C-52.1,-48.3,-49.8,-65.3,-40.7,-70C-31.6,-74.8,-15.8,-67.4,-3.2,-61.8C9.3,-56.1,18.6,-52.3,30.6,-49.2Z',
    'M39.4,-66C48.6,-62.9,51.9,-47.4,52.9,-34.3C53.8,-21.3,52.4,-10.6,54.4,1.1C56.3,12.9,61.7,25.8,57.5,33.2C53.2,40.5,39.3,42.3,28.2,46C17,49.6,8.5,55.1,1.3,52.8C-5.9,50.5,-11.7,40.5,-23.6,37.2C-35.4,34,-53.3,37.5,-62,32.4C-70.7,27.4,-70.4,13.7,-72.4,-1.1C-74.3,-15.9,-78.6,-31.9,-73.3,-43C-68.1,-54.2,-53.3,-60.5,-39.5,-60.9C-25.7,-61.4,-12.9,-56,1.1,-58C15.1,-59.9,30.2,-69.2,39.4,-66Z',
  ];

  late final List<ui.Path> _blobPaths;
  Size? _cachedSize;
  late ui.Path _cachedInnerClip;
  late ui.Path _cachedTopCrescent;
  late ui.Path _cachedBottomCrescent;

  @override
  void initState() {
    super.initState();
    _blobPaths = _rawSvgPaths.map(_parseBlobPath).toList(growable: false);
    _ticker = createTicker(_onTick);
    if (widget.active) {
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(covariant EarthLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    } else if (!widget.active && _ticker.isActive) {
      _ticker.stop();
    }
    if (widget.completed != oldWidget.completed) {
      _repaintTick.value++;
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : (elapsed - _lastTick).inMicroseconds / 1000000.0;
    // Cap redraw cadence at ~60fps so 120Hz phones keep WebView channel fluid
    if (_lastTick != Duration.zero && dt < 0.015) return;
    _lastTick = elapsed;

    _elapsedSec += dt.clamp(0.0, 0.05);
    final targetMix = widget.completed ? 1.0 : 0.0;
    _completeMix += (targetMix - _completeMix) * math.min(1.0, dt * 8.0);
    _repaintTick.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaintTick.dispose();
    super.dispose();
  }

  void _ensureGeometryCached(Size size) {
    if (_cachedSize == size) return;
    _cachedSize = size;
    final diameter = math.min(size.width, size.height);
    final em = diameter / 7.5;
    final borderWidth = 0.15 * em;
    final center = Offset(size.width / 2, size.height / 2);
    final innerRadius = math.max(1.0, diameter / 2 - borderWidth);
    final innerRect = Rect.fromCircle(center: center, radius: innerRadius);
    _cachedInnerClip = ui.Path()..addOval(innerRect);
    _cachedTopCrescent = ui.Path.combine(
      ui.PathOperation.difference,
      _cachedInnerClip,
      _cachedInnerClip.shift(Offset(0, 0.5 * em)),
    );
    _cachedBottomCrescent = ui.Path.combine(
      ui.PathOperation.difference,
      _cachedInnerClip,
      _cachedInnerClip.shift(Offset(0, -0.5 * em)),
    );
  }

  static ui.Path _parseBlobPath(String d) {
    final path = ui.Path();
    final tokens = RegExp(r'[MCZ]|-?\d+(?:\.\d+)?')
        .allMatches(d)
        .map((m) => m.group(0)!)
        .toList();
    var i = 0;
    while (i < tokens.length) {
      final cmd = tokens[i];
      if (cmd == 'M') {
        final x = double.parse(tokens[i + 1]) + 100.0;
        final y = double.parse(tokens[i + 2]) + 100.0;
        path.moveTo(x, y);
        i += 3;
      } else if (cmd == 'C') {
        i++;
        while (i + 5 < tokens.length &&
            tokens[i] != 'M' &&
            tokens[i] != 'C' &&
            tokens[i] != 'Z') {
          final x1 = double.parse(tokens[i]) + 100.0;
          final y1 = double.parse(tokens[i + 1]) + 100.0;
          final x2 = double.parse(tokens[i + 2]) + 100.0;
          final y2 = double.parse(tokens[i + 3]) + 100.0;
          final x = double.parse(tokens[i + 4]) + 100.0;
          final y = double.parse(tokens[i + 5]) + 100.0;
          path.cubicTo(x1, y1, x2, y2, x, y);
          i += 6;
        }
      } else if (cmd == 'Z') {
        path.close();
        i++;
      } else {
        i++;
      }
    }
    return path;
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final em = widget.size / 7.5;
    _ensureGeometryCached(Size(widget.size, widget.size));

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        RepaintBoundary(
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: CustomPaint(
              painter: _EarthLoaderPainter(
                repaint: _repaintTick,
                blobPaths: _blobPaths,
                innerClipPath: _cachedInnerClip,
                topCrescent: _cachedTopCrescent,
                bottomCrescent: _cachedBottomCrescent,
                readElapsedSec: () => reduceMotion ? 0.0 : _elapsedSec,
                readCompleteMix: () => _completeMix,
                waterColor: widget.waterColor,
                landColor: widget.landColor,
                successColor: widget.successColor,
              ),
            ),
          ),
        ),
        if (widget.showLabel && widget.label.isNotEmpty) ...[
          SizedBox(height: 0.35 * em),
          Text(
            widget.label,
            style: TextStyle(
              color: Colors.white,
              fontSize: 1.25 * em,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ],
    );
  }
}

class _EarthKeyframe {
  final double t;
  final double leftEm;
  final double opacity;
  final double skewDeg;
  final double rotateDeg;

  const _EarthKeyframe(
    this.t,
    this.leftEm,
    this.opacity,
    this.skewDeg,
    this.rotateDeg,
  );
}

class _EarthLoaderPainter extends CustomPainter {
  final List<ui.Path> blobPaths;
  final ui.Path innerClipPath;
  final ui.Path topCrescent;
  final ui.Path bottomCrescent;
  final double Function() readElapsedSec;
  final double Function() readCompleteMix;
  final Color waterColor;
  final Color landColor;
  final Color successColor;

  _EarthLoaderPainter({
    required Listenable repaint,
    required this.blobPaths,
    required this.innerClipPath,
    required this.topCrescent,
    required this.bottomCrescent,
    required this.readElapsedSec,
    required this.readCompleteMix,
    required this.waterColor,
    required this.landColor,
    required this.successColor,
  }) : super(repaint: repaint);

  static const List<_EarthKeyframe> _round1 = [
    _EarthKeyframe(0.00, -2.0, 1.0, 0.0, 0.0),
    _EarthKeyframe(0.30, -6.0, 1.0, -25.0, 25.0),
    _EarthKeyframe(0.31, -6.0, 0.0, -25.0, 25.0),
    _EarthKeyframe(0.35, 7.0, 0.0, 25.0, -25.0),
    _EarthKeyframe(0.45, 7.0, 1.0, 25.0, -25.0),
    _EarthKeyframe(1.00, -2.0, 1.0, 0.0, 0.0),
  ];

  static const List<_EarthKeyframe> _round2 = [
    _EarthKeyframe(0.00, 5.0, 1.0, 0.0, 0.0),
    _EarthKeyframe(0.75, -7.0, 1.0, -25.0, 25.0),
    _EarthKeyframe(0.76, -7.0, 0.0, -25.0, 25.0),
    _EarthKeyframe(0.77, 8.0, 0.0, 25.0, -25.0),
    _EarthKeyframe(0.80, 8.0, 1.0, 25.0, -25.0),
    _EarthKeyframe(1.00, 5.0, 1.0, 0.0, 0.0),
  ];

  static _EarthKeyframe _sample(List<_EarthKeyframe> frames, double p) {
    final t = p % 1.0;
    for (var i = 0; i < frames.length - 1; i++) {
      final a = frames[i];
      final b = frames[i + 1];
      if (t >= a.t && t <= b.t) {
        final span = b.t - a.t;
        final u = span <= 0 ? 0.0 : (t - a.t) / span;
        return _EarthKeyframe(
          t,
          ui.lerpDouble(a.leftEm, b.leftEm, u)!,
          ui.lerpDouble(a.opacity, b.opacity, u)!,
          ui.lerpDouble(a.skewDeg, b.skewDeg, u)!,
          ui.lerpDouble(a.rotateDeg, b.rotateDeg, u)!,
        );
      }
    }
    return frames.first;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final elapsedSec = readElapsedSec();
    final completeMix = readCompleteMix();

    final diameter = math.min(size.width, size.height);
    final em = diameter / 7.5;
    final borderWidth = 0.15 * em;
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = diameter / 2;
    final innerRadius = math.max(1.0, outerRadius - borderWidth);
    final innerRect = Rect.fromCircle(center: center, radius: innerRadius);

    // entrance startround: 0..0.75s bright flash, 0.75..1.0s settle to normal
    double flashOverlay = 0.0;
    if (elapsedSec < 0.75) {
      flashOverlay = 0.78;
    } else if (elapsedSec < 1.0) {
      flashOverlay = 0.78 * (1.0 - (elapsedSec - 0.75) / 0.25);
    }

    final sphereBg = Color.lerp(waterColor, successColor, completeMix)!;

    canvas.save();
    canvas.clipPath(innerClipPath);

    // 1. Ocean background (morphs to emerald on completion)
    canvas.drawRect(innerRect, Paint()..color = sphereBg);

    // 2. Four animated continents (fade smoothly when morphing to checkmark)
    final landAlpha = (1.0 - completeMix).clamp(0.0, 1.0);
    if (landAlpha > 0.01) {
      final blobSize = 7.0 * em;
      final svgScale = blobSize / 200.0;

      final specs = [
        (
          path: blobPaths[0],
          frames: _round1,
          delay: 0.75,
          topPx: innerRect.bottom + 2.0 * em - blobSize,
        ),
        (
          path: blobPaths[1],
          frames: _round1,
          delay: 0.0,
          topPx: innerRect.top - 3.0 * em,
        ),
        (
          path: blobPaths[2],
          frames: _round2,
          delay: 0.0,
          topPx: innerRect.top - 2.5 * em,
        ),
        (
          path: blobPaths[3],
          frames: _round2,
          delay: 0.75,
          topPx: innerRect.bottom + 2.2 * em - blobSize,
        ),
      ];

      for (final s in specs) {
        final localSec = math.max(0.0, elapsedSec - s.delay);
        final kf = _sample(s.frames, localSec / 5.0);
        final alpha = (kf.opacity * landAlpha).clamp(0.0, 1.0);
        if (alpha <= 0.01) continue;

        final leftPx = innerRect.left + kf.leftEm * em;
        final cx = leftPx + blobSize / 2;
        final cy = s.topPx + blobSize / 2;

        canvas.save();
        canvas.translate(cx, cy);
        canvas.skew(math.tan(kf.skewDeg * math.pi / 180.0), 0.0);
        canvas.rotate(kf.rotateDeg * math.pi / 180.0);
        canvas.translate(-blobSize / 2, -blobSize / 2);
        canvas.scale(svgScale, svgScale);

        canvas.drawPath(
          s.path,
          Paint()
            ..color = landColor.withValues(alpha: alpha)
            ..style = PaintingStyle.fill,
        );
        canvas.restore();
      }
    }

    // 3. Cached CSS inset shadows
    final shadowFade = 1.0 - (flashOverlay / 0.78) * 0.9;
    if (shadowFade > 0.01) {
      canvas.drawPath(
        topCrescent,
        Paint()..color = Colors.white.withValues(alpha: 0.25 * shadowFade),
      );
      canvas.drawPath(
        bottomCrescent,
        Paint()..color = Colors.black.withValues(alpha: 0.25 * shadowFade),
      );
    }

    // 4. startround initial brightness flash
    if (flashOverlay > 0.01) {
      canvas.drawRect(
        innerRect,
        Paint()..color = Colors.white.withValues(alpha: flashOverlay),
      );
    }

    // 5. Crisp white checkmark draw-in on completion
    if (completeMix > 0.05) {
      final checkPath = ui.Path()
        ..moveTo(center.dx - innerRadius * 0.36, center.dy + innerRadius * 0.02)
        ..lineTo(center.dx - innerRadius * 0.08, center.dy + innerRadius * 0.30)
        ..lineTo(center.dx + innerRadius * 0.40, center.dy - innerRadius * 0.24);
      final metrics = checkPath.computeMetrics().first;
      final drawLen =
          metrics.length * ((completeMix - 0.1) / 0.9).clamp(0.0, 1.0);
      if (drawLen > 0) {
        final partial = metrics.extractPath(0, drawLen);
        canvas.drawPath(
          partial,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.48 * em
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }

    canvas.restore();

    // 6. Outer solid 0.15em white border
    canvas.drawCircle(
      center,
      outerRadius - borderWidth / 2,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth,
    );
  }

  @override
  bool shouldRepaint(covariant _EarthLoaderPainter oldDelegate) =>
      oldDelegate.waterColor != waterColor ||
      oldDelegate.landColor != landColor ||
      oldDelegate.innerClipPath != innerClipPath;
}
