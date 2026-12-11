// Look and feel: warm sand paper, deep green and terracotta (colours of an Odisha market),
// a serif for headings and amounts, flat panels with thin lines instead of floating cards,
// one dominant action per screen. A dark version is used when the phone is in dark mode.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const Color kGreen = Color(0xFF2F5D50);
const Color kClay = Color(0xFFC1633A);
const Color kTurmeric = Color(0xFFE3A72F);
const Color kSand = Color(0xFFF6EFE3);
const Color kPaper = Color(0xFFFFFBF4);
const Color kLine = Color(0xFFE3D8C6);
const Color kInk = Color(0xFF2A2622);
const Color kSeed = kGreen; // older name used by a few widgets
const String kSerif = 'serif'; // system serif: no font file to ship, works offline

bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
Color lineColor(BuildContext c) => isDark(c) ? const Color(0xFF3A362F) : kLine;
Color paperColor(BuildContext c) => isDark(c) ? const Color(0xFF26231F) : kPaper;
Color mutedColor(BuildContext c) => isDark(c) ? const Color(0xFFB9AE9B) : const Color(0xFF6E665A);
Color greenOn(BuildContext c) => isDark(c) ? const Color(0xFF8CBFA9) : kGreen;
Color clayOn(BuildContext c) => isDark(c) ? const Color(0xFFE08A64) : kClay;

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final bg = dark ? const Color(0xFF1C1A17) : kSand;
  final scheme = ColorScheme.fromSeed(seedColor: kGreen, brightness: b).copyWith(
    primary: dark ? const Color(0xFF8CBFA9) : kGreen,
    onPrimary: dark ? const Color(0xFF10221B) : Colors.white,
    secondary: dark ? const Color(0xFFE08A64) : kClay,
    onSecondary: dark ? const Color(0xFF2B1308) : Colors.white,
    surface: bg,
    onSurface: dark ? const Color(0xFFF1E9DA) : kInk,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    dividerColor: dark ? const Color(0xFF3A362F) : kLine,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
          fontFamily: kSerif,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: dark ? const Color(0xFFF1E9DA) : kGreen),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? const Color(0xFF221F1B) : kPaper,
      indicatorColor: dark ? const Color(0xFF38503F) : const Color(0xFFDDE8DC),
      height: 66,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );
}

/// Text field look used everywhere.
InputDecoration field(BuildContext c, String label, {IconData? icon}) {
  final line = lineColor(c);
  OutlineInputBorder border(Color color, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: color, width: w));
  return InputDecoration(
    labelText: label,
    prefixIcon: icon == null ? null : Icon(icon, size: 20),
    filled: true,
    fillColor: paperColor(c),
    border: border(line),
    enabledBorder: border(line),
    focusedBorder: border(greenOn(c), 2),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
  );
}

/// Flat panel with a thin line. Corners are only slightly rounded.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: padding,
        decoration: BoxDecoration(
          color: paperColor(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: lineColor(context)),
        ),
        child: child,
      );
}

/// Small brand mark: a clay square with a rupee sign.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 30});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: kClay, borderRadius: BorderRadius.circular(size * 0.28)),
        child: Text('₹',
            style: TextStyle(
                fontFamily: kSerif,
                color: Colors.white,
                fontSize: size * 0.62,
                fontWeight: FontWeight.w800,
                height: 1.0)),
      );
}

/// Big amount on the page itself, no box around it: label, number, small line.
class AmountHeader extends StatelessWidget {
  const AmountHeader(
      {super.key, required this.label, required this.amount, this.line, this.warning});
  final String label;
  final String amount;
  final String? line;
  final String? warning;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(),
              style: TextStyle(
                  fontSize: 12, letterSpacing: 1.2, color: mutedColor(context),
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(amount,
              style: TextStyle(
                  fontFamily: kSerif,
                  fontSize: 46,
                  fontWeight: FontWeight.w700,
                  color: greenOn(context),
                  height: 1.1)),
          if (line != null)
            Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(line!, style: TextStyle(color: mutedColor(context)))),
          if (warning != null)
            Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(warning!,
                    style: TextStyle(color: clayOn(context), fontWeight: FontWeight.w600))),
          const SizedBox(height: 12),
          Divider(height: 1, color: lineColor(context)),
        ]),
      );
}

/// The one main action of a screen.
class BigButton extends StatelessWidget {
  const BigButton({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Material(
          color: clayOn(context),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
              child: Row(children: [
                Icon(icon, color: Colors.white, size: 30),
                const SizedBox(width: 14),
                Expanded(
                    child: Text(label,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700))),
                const Icon(Icons.arrow_forward, color: Colors.white),
              ]),
            ),
          ),
        ),
      );
}

/// One quiet row: icon, text, chevron.
class RowAction extends StatelessWidget {
  const RowAction({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
          child: Row(children: [
            Icon(icon, color: greenOn(context), size: 22),
            const SizedBox(width: 14),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 15.5))),
            Icon(Icons.chevron_right, color: mutedColor(context)),
          ]),
        ),
      );
}

/// Rows in one bordered panel with thin dividers.
class RowGroup extends StatelessWidget {
  const RowGroup(this.rows, {super.key});
  final List<Widget> rows;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: paperColor(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: lineColor(context)),
        ),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: lineColor(context)),
            rows[i],
          ]
        ]),
      );
}

/// Soft amber reminder that the money is fake.
class SoftBanner extends StatelessWidget {
  const SoftBanner(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
          color: dark ? const Color(0xFF3A3322) : const Color(0xFFFBEBC8),
          borderRadius: BorderRadius.circular(8)),
      child: Row(children: [
        Icon(Icons.info_outline,
            size: 17, color: dark ? const Color(0xFFF3D9A0) : const Color(0xFF7A5200)),
        const SizedBox(width: 8),
        Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 12.5,
                    color: dark ? const Color(0xFFF3D9A0) : const Color(0xFF6B4700)))),
      ]),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8, left: 2),
      child: Text(text,
          style: TextStyle(
              fontFamily: kSerif,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: greenOn(context))));
}

/// Small label for counts and status.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
            color: isDark(context) ? const Color(0xFF2F2C26) : const Color(0xFFEFE6D4),
            borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: const TextStyle(fontSize: 12.5)),
      );
}

/// A market stall drawn in code (striped awning, counter, lamp). No image files needed.
class StallIllustration extends StatelessWidget {
  const StallIllustration({super.key, this.height = 130});
  final double height;
  @override
  Widget build(BuildContext context) => SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _StallPainter(isDark(context))));
}

class _StallPainter extends CustomPainter {
  _StallPainter(this.dark);
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final cx = w / 2;
    final sw = (h * 1.9).clamp(0.0, w - 20); // stall width
    final left = cx - sw / 2;
    final fill = Paint()..style = PaintingStyle.fill;
    // ground line
    fill.color = dark ? const Color(0xFF3A362F) : kLine;
    canvas.drawRect(Rect.fromLTWH(left - 30, h * 0.93, sw + 60, 3), fill);
    // posts
    fill.color = dark ? const Color(0xFFB9AE9B) : const Color(0xFF6E665A);
    canvas.drawRect(Rect.fromLTWH(left + 6, h * 0.30, 4, h * 0.63), fill);
    canvas.drawRect(Rect.fromLTWH(left + sw - 10, h * 0.30, 4, h * 0.63), fill);
    // counter
    fill.color = dark ? const Color(0xFF5A4636) : const Color(0xFFB98B5E);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(left, h * 0.66, sw, h * 0.27), const Radius.circular(4)),
        fill);
    // awning: alternating stripes
    const stripes = 8;
    final sw1 = sw / stripes;
    for (var i = 0; i < stripes; i++) {
      fill.color = i.isEven ? kClay : (dark ? const Color(0xFFEFE2C8) : const Color(0xFFFFF3DA));
      final path = Path()
        ..moveTo(left + i * sw1 + 6, h * 0.08)
        ..lineTo(left + (i + 1) * sw1 + 6, h * 0.08)
        ..lineTo(left + (i + 1) * sw1, h * 0.32)
        ..lineTo(left + i * sw1 - 0, h * 0.32)
        ..close();
      canvas.drawPath(path, fill);
    }
    // scalloped edge
    for (var i = 0; i < stripes; i++) {
      fill.color = i.isEven ? kClay : (dark ? const Color(0xFFEFE2C8) : const Color(0xFFFFF3DA));
      canvas.drawCircle(Offset(left + i * sw1 + sw1 / 2, h * 0.32), sw1 / 2, fill);
    }
    // lamp and coin on the counter
    fill.color = kTurmeric;
    canvas.drawCircle(Offset(left + sw * 0.28, h * 0.60), h * 0.06, fill);
    canvas.drawCircle(Offset(left + sw * 0.72, h * 0.58), h * 0.075, fill);
    final tp = TextPainter(
        text: TextSpan(
            text: '₹',
            style: TextStyle(
                color: const Color(0xFF6B4700),
                fontSize: h * 0.10,
                fontWeight: FontWeight.w800)),
        textDirection: TextDirection.ltr)
      ..layout();
    tp.paint(canvas, Offset(left + sw * 0.72 - tp.width / 2, h * 0.58 - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _StallPainter old) => old.dark != dark;
}

/// Popping check mark for "it worked".
class SuccessMark extends StatelessWidget {
  const SuccessMark({super.key, this.size = 84});
  final double size;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 650),
        curve: Curves.elasticOut,
        builder: (context, t, child) => Transform.scale(scale: t, child: child),
        child: Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(color: kGreen, shape: BoxShape.circle),
          child: Icon(Icons.check_rounded, color: Colors.white, size: size * 0.6),
        ),
      );
}

/// The money moved or the check passed: sound, a buzz and a clear message.
Future<void> celebrate(BuildContext context, String title, {String? line}) {
  HapticFeedback.mediumImpact();
  SystemSound.play(SystemSoundType.click);
  return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 8),
              const SuccessMark(),
              const SizedBox(height: 18),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontFamily: kSerif, fontSize: 20, fontWeight: FontWeight.w700)),
              if (line != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(line, textAlign: TextAlign.center)),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
            ],
          ));
}
