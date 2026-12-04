import 'package:flutter/material.dart';
import '../constants/app_category_icons.dart';
import '../theme/app_colors.dart';

/// Lightweight vector glyph renderer supporting both Material [IconData]
/// and custom zero-asset vector symbols (such as the chicken icon).
class AppCategoryGlyph extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color color;

  const AppCategoryGlyph({
    super.key,
    required this.icon,
    required this.size,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    if (icon == AppCategoryIcons.chickenIconData) {
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _ChickenIconPainter(color: color),
        ),
      );
    }
    return Icon(icon, size: size, color: color);
  }
}

class _ChickenIconPainter extends CustomPainter {
  final Color color;

  const _ChickenIconPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24.0;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Comb on top of head
    final comb = Path()
      ..moveTo(9.0 * s, 5.2 * s)
      ..cubicTo(8.5 * s, 3.3 * s, 10.6 * s, 3.0 * s, 11.2 * s, 4.4 * s)
      ..cubicTo(11.8 * s, 3.0 * s, 13.8 * s, 3.3 * s, 13.3 * s, 5.1 * s)
      ..cubicTo(14.6 * s, 4.2 * s, 15.8 * s, 5.4 * s, 14.5 * s, 6.6 * s)
      ..close();
    canvas.drawPath(comb, fill);

    // Body + head + tail silhouette
    final body = Path()
      ..moveTo(7.5 * s, 9.2 * s)
      ..cubicTo(7.5 * s, 6.4 * s, 10.2 * s, 5.0 * s, 12.6 * s, 5.6 * s)
      ..cubicTo(14.5 * s, 6.1 * s, 15.2 * s, 8.0 * s, 14.5 * s, 9.8 * s)
      ..cubicTo(16.8 * s, 9.8 * s, 18.8 * s, 8.4 * s, 20.6 * s, 6.8 * s)
      ..cubicTo(20.9 * s, 9.4 * s, 20.1 * s, 11.4 * s, 18.8 * s, 12.7 * s)
      ..cubicTo(19.3 * s, 15.8 * s, 16.5 * s, 18.4 * s, 12.6 * s, 18.4 * s)
      ..cubicTo(8.9 * s, 18.4 * s, 6.6 * s, 16.0 * s, 6.6 * s, 12.6 * s)
      ..cubicTo(6.6 * s, 11.2 * s, 7.0 * s, 10.0 * s, 7.5 * s, 9.2 * s)
      ..close();
    canvas.drawPath(body, stroke);

    // Beak
    final beak = Path()
      ..moveTo(7.4 * s, 8.3 * s)
      ..lineTo(4.3 * s, 9.4 * s)
      ..lineTo(7.1 * s, 10.4 * s)
      ..close();
    canvas.drawPath(beak, fill);

    // Eye
    canvas.drawCircle(Offset(10.0 * s, 8.2 * s), 0.9 * s, fill);

    // Wing curve
    final wing = Path()
      ..moveTo(10.8 * s, 12.2 * s)
      ..cubicTo(12.2 * s, 11.2 * s, 15.2 * s, 11.8 * s, 16.0 * s, 14.0 * s)
      ..cubicTo(14.2 * s, 15.5 * s, 11.4 * s, 15.0 * s, 10.8 * s, 12.2 * s);
    canvas.drawPath(wing, stroke);

    // Legs
    canvas.drawLine(Offset(11.0 * s, 18.4 * s), Offset(10.6 * s, 21.2 * s), stroke);
    canvas.drawLine(Offset(14.2 * s, 18.4 * s), Offset(14.2 * s, 21.2 * s), stroke);
    canvas.drawLine(Offset(9.4 * s, 21.2 * s), Offset(11.8 * s, 21.2 * s), stroke);
    canvas.drawLine(Offset(13.0 * s, 21.2 * s), Offset(15.4 * s, 21.2 * s), stroke);
  }

  @override
  bool shouldRepaint(covariant _ChickenIconPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Reusable, reference-matched category icon component.
///
/// Features circular matte backgrounds, consistent white outlined illustrations,
/// and a distinctive selected state with a thin brand-colored border and a small checkmark.
class AppCategoryIcon extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final double size;
  final double iconSize;
  final bool isSelected;
  final bool showBackground;
  final Color? backgroundColor;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;

  const AppCategoryIcon({
    super.key,
    required this.icon,
    this.color,
    this.size = 50.0,
    this.iconSize = 28.0,
    this.isSelected = false,
    this.showBackground = true,
    this.backgroundColor,
    this.onTap,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isMinimal = AppColors.isMinimalMode;

    final primaryColor = isMinimal
        ? (isDark ? AppColors.minimalDarkPrimary : AppColors.minimalLightPrimary)
        : (isDark ? AppColors.darkPrimary : AppColors.primary);
    final surfaceColor = AppColors.background(isDark);

    final isCircle = borderRadius == null;

    final defaultBg = isMinimal
        ? (showBackground
            ? (isDark ? AppColors.minimalDarkSurfaceElevated : AppColors.minimalLightSurfaceElevated)
            : Colors.transparent)
        : (backgroundColor ??
            (showBackground
                ? AppColors.categoryIconBackground(color, isDark)
                : Colors.transparent));

    final glyphColor = isMinimal
        ? AppColors.categoryIconGlyph(isDark)
        : Colors.white;

    final borderDecoration = isSelected
        ? Border.all(
            color: primaryColor,
            width: 2.0,
          )
        : (isMinimal && showBackground
            ? Border.all(
                color: isDark ? AppColors.minimalDarkBorder : AppColors.minimalLightBorder,
                width: 1.0,
              )
            : null);

    Widget circleContainer = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: defaultBg,
        shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: isCircle ? null : borderRadius,
        border: borderDecoration,
      ),
      child: Center(
        child: AppCategoryGlyph(
          icon: icon,
          size: iconSize,
          color: glyphColor,
        ),
      ),
    );

    Widget content;
    if (isSelected) {
      content = Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          circleContainer,
          Positioned(
            top: -2,
            right: -2,
            child: Container(
              width: 17,
              height: 17,
              decoration: BoxDecoration(
                color: primaryColor,
                shape: BoxShape.circle,
                border: Border.all(
                  color: surfaceColor,
                  width: 1.5,
                ),
              ),
              child: Center(
                child: Icon(
                  Icons.check_rounded,
                  size: 11,
                  color: isMinimal
                      ? (isDark ? AppColors.minimalDarkBackground : Colors.white)
                      : Colors.white,
                ),
              ),
            ),
          ),
        ],
      );
    } else {
      content = circleContainer;
    }

    if (onTap != null) {
      return InkWell(
        onTap: onTap,
        customBorder: isCircle ? const CircleBorder() : null,
        borderRadius: isCircle ? null : borderRadius,
        child: content,
      );
    }

    return content;
  }
}
