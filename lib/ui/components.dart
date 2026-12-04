import 'package:flutter/material.dart';

import '../models/booster_entry.dart';
import 'theme.dart';

class VaultEmblem extends StatelessWidget {
  final double size;
  const VaultEmblem({super.key, this.size = 42});
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'CardVault CV monogram',
    image: true,
    child: SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _EmblemPainter()),
    ),
  );
}

class _EmblemPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    final stroke = Paint()
      ..color = VaultColors.gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(17, 6, 66, 88),
        const Radius.circular(9),
      ),
      stroke,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(22, 11, 56, 78),
        const Radius.circular(5),
      ),
      stroke..strokeWidth = .7,
    );
    canvas.drawArc(
      const Rect.fromLTWH(24, 12, 52, 68),
      3.14,
      3.14,
      false,
      stroke,
    );
    canvas.drawLine(const Offset(50, 7), const Offset(50, 28), stroke);
    final star = Path()
      ..moveTo(50, 20)
      ..quadraticBezierTo(50, 28, 44, 30)
      ..quadraticBezierTo(50, 31, 50, 38)
      ..quadraticBezierTo(50, 31, 56, 30)
      ..quadraticBezierTo(50, 28, 50, 20)
      ..close();
    canvas.drawPath(star, Paint()..color = VaultColors.hoverGold);
    final c = Path()
      ..moveTo(62, 45)
      ..cubicTo(36, 22, 17, 55, 30, 70)
      ..cubicTo(38, 80, 51, 76, 55, 70);
    canvas.drawPath(
      c,
      Paint()
        ..color = VaultColors.gold
        ..strokeWidth = 7
        ..style = PaintingStyle.stroke,
    );
    final v = Path()
      ..moveTo(42, 48)
      ..lineTo(52, 48)
      ..lineTo(64, 76)
      ..lineTo(76, 48)
      ..lineTo(84, 48)
      ..lineTo(64, 89)
      ..close();
    canvas.drawPath(v, Paint()..color = VaultColors.hoverGold);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class VaultBrand extends StatelessWidget {
  final bool large;
  const VaultBrand({super.key, this.large = false});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      VaultEmblem(size: large ? 80 : 40),
      const SizedBox(width: 8),
      Flexible(child: Text('CardVault', style: displayStyle(large ? 40 : 25))),
    ],
  );
}

class VaultPanel extends StatelessWidget {
  final Widget child;
  final String? title, subtitle;
  const VaultPanel({super.key, required this.child, this.title, this.subtitle});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) ...[
              Text(
                title!,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (subtitle != null) ...[
              Text(subtitle!, style: const TextStyle(color: VaultColors.muted)),
              const SizedBox(height: 20),
            ],
            child,
          ],
        ),
      ),
    ),
  );
}

class StatCard extends StatelessWidget {
  final String label, value, detail;
  final IconData icon;
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    required this.detail,
    required this.icon,
  });
  @override
  Widget build(BuildContext context) => VaultPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: VaultColors.gold, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(color: VaultColors.muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          value,
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Text(
          detail,
          style: const TextStyle(fontSize: 12, color: VaultColors.muted),
        ),
      ],
    ),
  );
}

class VaultEmpty extends StatelessWidget {
  final String title, message;
  final Widget? action;
  const VaultEmpty({
    super.key,
    required this.title,
    required this.message,
    this.action,
  });
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: VaultPanel(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              const VaultEmblem(size: 70),
              const SizedBox(height: 20),
              Text(title, style: displayStyle(26), textAlign: TextAlign.center),
              const SizedBox(height: 10),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: VaultColors.muted),
              ),
              if (action != null) ...[const SizedBox(height: 20), action!],
            ],
          ),
        ),
      ),
    ),
  );
}

class RarityCounts extends StatelessWidget {
  final BoosterEntry entry;
  const RarityCounts(this.entry, {super.key});
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 8,
    children: List.generate(
      rarityLabels.length,
      (i) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: VaultColors.rarities[i],
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            '${counterCodes[i]} ${integerText(entry.counts[i])}',
            semanticsLabel: '${rarityLabels[i]} ${entry.counts[i]}',
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    ),
  );
}

void notify(BuildContext context, String text, {bool error = false}) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              error ? Icons.error_outline : Icons.check_circle_outline,
              color: error ? VaultColors.error : VaultColors.success,
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
