import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Loader-виджет: на фоне статичной картинки самолёта
/// маленький самолётик движется по изогнутой пунктирной траектории
/// (от трапа вверх над кабиной — как на третьем макете).
///
/// Использование:
/// ```dart
/// const PlaneLoader(
///   backgroundAsset: 'assets/images/plane_bg.png',
///   planeAsset:      'assets/images/plane_icon.png', )
/// ```
class PlaneLoader extends StatefulWidget {
  /// Путь к фоновой картинке (большой самолёт на закате).
  final String backgroundAsset;

  /// Путь к иконке маленького самолётика (фиолетово-синий).
  final String planeAsset;

  /// Размер маленького самолётика в логических пикселях.
  final double planeSize;

  /// Длительность одного прохода по дуге.
  final Duration duration;

  /// Показывать ли пунктирную линию пути.
  final bool showPath;

  /// Цвет пунктирной линии.
  final Color dashColor;

  /// Радиус скругления углов контейнера.
  final BorderRadius borderRadius;

  const PlaneLoader({
    super.key,
    required this.backgroundAsset,
    required this.planeAsset,
    this.planeSize = 56,
    this.duration = const Duration(milliseconds: 2600),
    this.showPath = true,
    this.dashColor = Colors.white,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
  });

  @override
  State<PlaneLoader> createState() => _PlaneLoaderState();
}

class _PlaneLoaderState extends State<PlaneLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: AspectRatio(
        // Пропорции исходной картинки 1949x2600 ≈ 3:4
        aspectRatio: 3 / 4,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            return Stack(
              children: [
                // 1. Фон
                Positioned.fill(
                  child: Image.asset(
                    widget.backgroundAsset,
                    fit: BoxFit.cover,
                  ),
                ),

                // 2. Пунктирная траектория
                if (widget.showPath)
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _DashedPathPainter(color: widget.dashColor),
                    ),
                  ),

                // 3. Анимированный самолётик
                AnimatedBuilder(
                  animation: _controller,
                  builder: (context, child) {
                    final t = _controller.value;
                    final pos = _PlanePath.pointAt(size, t);
                    final tangent = _PlanePath.tangentAt(size, t);

                    return Positioned(
                      left: pos.dx - widget.planeSize / 2,
                      top: pos.dy - widget.planeSize / 2,
                      width: widget.planeSize,
                      height: widget.planeSize,
                      child: Transform.rotate(
                        // иконка нарисована "носом вверх-вправо" (~ -45°),
                        // компенсируем, чтобы повернуть по касательной к пути
                        angle: tangent + math.pi / 4,
                        child: child,
                      ),
                    );
                  },
                  child: Image.asset(
                    widget.planeAsset,
                    fit: BoxFit.contain,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Описание траектории движения самолётика.
/// Все точки заданы в долях от размера контейнера (0..1),
/// поэтому путь корректно масштабируется.
class _PlanePath {
  // Кубическая Безье-кривая: P0 -> P3 через контрольные точки P1, P2.
  // Подобрано под макет: старт у трапа слева-снизу,
  // плавный изгиб вправо-вверх над кабиной.
  static const Offset _p0 = Offset(0.18, 0.78); // старт (низ у трапа)
  static const Offset _p1 = Offset(0.10, 0.45); // контрольная #1
  static const Offset _p2 = Offset(0.65, 0.65); // контрольная #2
  static const Offset _p3 = Offset(0.55, 0.30); // финиш (над кабиной)

  static Offset _bezier(double t, Offset p0, Offset p1, Offset p2, Offset p3) {
    final u = 1 - t;
    final b0 = u * u * u;
    final b1 = 3 * u * u * t;
    final b2 = 3 * u * t * t;
    final b3 = t * t * t;
    return Offset(
      b0 * p0.dx + b1 * p1.dx + b2 * p2.dx + b3 * p3.dx,
      b0 * p0.dy + b1 * p1.dy + b2 * p2.dy + b3 * p3.dy,
    );
  }

  static Offset _bezierDerivative(
      double t, Offset p0, Offset p1, Offset p2, Offset p3) {
    final u = 1 - t;
    // dB/dt = 3u^2(P1-P0) + 6ut(P2-P1) + 3t^2(P3-P2)
    final a = (p1 - p0) * (3 * u * u);
    final b = (p2 - p1) * (6 * u * t);
    final c = (p3 - p2) * (3 * t * t);
    return a + b + c;
  }

  /// Точка на пути для t∈[0..1] в координатах контейнера.
  static Offset pointAt(Size size, double t) {
    final p = _bezier(t, _p0, _p1, _p2, _p3);
    return Offset(p.dx * size.width, p.dy * size.height);
  }

  /// Угол касательной (в радианах) к пути в точке t.
  static double tangentAt(Size size, double t) {
    final d = _bezierDerivative(t, _p0, _p1, _p2, _p3);
    return math.atan2(d.dy * size.height, d.dx * size.width);
  }

  /// Сгенерировать [Path] для отрисовки.
  static Path buildPath(Size size) {
    final path = Path()
      ..moveTo(_p0.dx * size.width, _p0.dy * size.height)
      ..cubicTo(
        _p1.dx * size.width, _p1.dy * size.height,
        _p2.dx * size.width, _p2.dy * size.height,
        _p3.dx * size.width, _p3.dy * size.height,
      );
    return path;
  }
}

/// Рисует пунктирную линию вдоль траектории самолётика.
class _DashedPathPainter extends CustomPainter {
  final Color color;
  final double dashWidth;
  final double dashGap;
  final double strokeWidth;

  _DashedPathPainter({
    required this.color,
    this.dashWidth = 6,
    this.dashGap = 6,
    this.strokeWidth = 2.2,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    final path = _PlanePath.buildPath(size);

    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final next = distance + dashWidth;
        canvas.drawPath(
          metric.extractPath(distance, next.clamp(0, metric.length)),
          paint,
        );
        distance = next + dashGap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedPathPainter oldDelegate) =>
      oldDelegate.color != color ||
          oldDelegate.dashWidth != dashWidth ||
          oldDelegate.dashGap != dashGap ||
          oldDelegate.strokeWidth != strokeWidth;
}
