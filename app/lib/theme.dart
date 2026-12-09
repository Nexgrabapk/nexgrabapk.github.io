import 'package:flutter/material.dart';

class NX {
  /// 'system' | 'light' | 'dark' (Settings se). App is par sun kar dobara banti hai.
  static final mode = ValueNotifier<String>('system');
  static bool dark = true;

  static Color _c(int d, int l) => Color(dark ? d : l);

  // Dark: narm (neon nahi), Light: saaf safed - website jaise hi rang
  static Color get bg => _c(0xFF0F1115, 0xFFF6F7F9);
  static Color get card => _c(0xFF171A21, 0xFFFFFFFF);
  static Color get card2 => _c(0xFF1F232C, 0xFFEEF1F5);
  static Color get line => _c(0xFF2A2F3A, 0xFFE1E5EC);
  static Color get cyan => _c(0xFF22C3E6, 0xFF0B8FB0);
  static Color get violet => _c(0xFF8B5CF6, 0xFF6D4AE0);
  static Color get text => _c(0xFFECEEF3, 0xFF14171F);
  static Color get muted => _c(0xFF9AA1AE, 0xFF5D6574);
  static Color get green => _c(0xFF34D399, 0xFF0F9D6B);
  static Color get red => _c(0xFFF87171, 0xFFD93A3A);
  /// cyan button par likhai
  static Color get onAccent => _c(0xFF06222A, 0xFFFFFFFF);

  static LinearGradient get gradient => LinearGradient(
        colors: [cyan, violet],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );

  static ThemeData theme() {
    final base = dark ? ThemeData.dark(useMaterial3: true) : ThemeData.light(useMaterial3: true);
    final scheme = dark
        ? ColorScheme.dark(primary: cyan, onPrimary: onAccent, secondary: violet, surface: card, onSurface: text, error: red, outline: line)
        : ColorScheme.light(primary: cyan, onPrimary: onAccent, secondary: violet, surface: card, onSurface: text, error: red, outline: line);
    return base.copyWith(
      scaffoldBackgroundColor: bg,
      colorScheme: scheme,
      dividerColor: line,
      dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
      iconTheme: IconThemeData(color: text),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        foregroundColor: text,
        titleTextStyle: TextStyle(color: text, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.2),
      ),
      cardTheme: CardThemeData(color: card, surfaceTintColor: Colors.transparent),
      dialogTheme: DialogThemeData(backgroundColor: card, surfaceTintColor: Colors.transparent),
      popupMenuTheme: PopupMenuThemeData(color: card, surfaceTintColor: Colors.transparent),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        indicatorColor: cyan.withValues(alpha: 0.16),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card2,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        hintStyle: TextStyle(color: muted),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: line)),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: cyan, width: 1.4),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? card2 : const Color(0xFF14171F),
        contentTextStyle: TextStyle(color: dark ? text : Colors.white),
      ),
    );
  }
}

/// Card (light / dark dono) - poori app mein yahi use hota hai.
class NxCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const NxCard({super.key, required this.child, this.padding = const EdgeInsets.all(12)});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: NX.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: NX.line),
      ),
      child: child,
    );
  }
}

/// Gradient button.
class NxButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool busy;
  const NxButton({
    super.key,
    required this.label,
    required this.icon,
    this.onTap,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null && !busy;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: enabled ? onTap : null,
          child: Ink(
            height: 44,
            decoration: BoxDecoration(
              color: NX.cyan, // ek saaf accent rang (website jaisa)
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: busy
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.4, color: NX.onAccent),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, color: NX.onAccent, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          label,
                          style: TextStyle(
                            color: NX.onAccent,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
