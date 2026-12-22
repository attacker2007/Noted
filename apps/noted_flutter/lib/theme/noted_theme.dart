import 'package:flutter/material.dart';

/// Semantic theme tokens shared across Light and Dark modes.
///
/// Widgets read colors from `Theme.of(context).extension<NotedColors>()` and
/// `Theme.of(context).colorScheme` rather than hardcoding hex values.
@immutable
class NotedColors extends ThemeExtension<NotedColors> {
  const NotedColors({
    required this.sidebarBackground,
    required this.canvasBackdrop,
    required this.paperSurface,
    required this.paperBorder,
    required this.paperGuideLine,
    required this.lightPaperSurface,
    required this.lightPaperBorder,
    required this.lightPaperGuideLine,
    required this.subtleDivider,
    required this.mutedText,
    required this.statusSupported,
    required this.statusUnsupported,
    required this.statusUnknown,
    required this.statusSuccessSurface,
    required this.statusSuccessForeground,
    required this.selectionAccent,
    required this.eraserCursor,
  });

  final Color sidebarBackground;
  final Color canvasBackdrop;
  final Color paperSurface;
  final Color paperBorder;
  final Color paperGuideLine;
  final Color lightPaperSurface;
  final Color lightPaperBorder;
  final Color lightPaperGuideLine;
  final Color subtleDivider;
  final Color mutedText;
  final Color statusSupported;
  final Color statusUnsupported;
  final Color statusUnknown;
  final Color statusSuccessSurface;
  final Color statusSuccessForeground;
  final Color selectionAccent;
  final Color eraserCursor;

  @override
  NotedColors copyWith({
    Color? sidebarBackground,
    Color? canvasBackdrop,
    Color? paperSurface,
    Color? paperBorder,
    Color? paperGuideLine,
    Color? lightPaperSurface,
    Color? lightPaperBorder,
    Color? lightPaperGuideLine,
    Color? subtleDivider,
    Color? mutedText,
    Color? statusSupported,
    Color? statusUnsupported,
    Color? statusUnknown,
    Color? statusSuccessSurface,
    Color? statusSuccessForeground,
    Color? selectionAccent,
    Color? eraserCursor,
  }) {
    return NotedColors(
      sidebarBackground: sidebarBackground ?? this.sidebarBackground,
      canvasBackdrop: canvasBackdrop ?? this.canvasBackdrop,
      paperSurface: paperSurface ?? this.paperSurface,
      paperBorder: paperBorder ?? this.paperBorder,
      paperGuideLine: paperGuideLine ?? this.paperGuideLine,
      lightPaperSurface: lightPaperSurface ?? this.lightPaperSurface,
      lightPaperBorder: lightPaperBorder ?? this.lightPaperBorder,
      lightPaperGuideLine: lightPaperGuideLine ?? this.lightPaperGuideLine,
      subtleDivider: subtleDivider ?? this.subtleDivider,
      mutedText: mutedText ?? this.mutedText,
      statusSupported: statusSupported ?? this.statusSupported,
      statusUnsupported: statusUnsupported ?? this.statusUnsupported,
      statusUnknown: statusUnknown ?? this.statusUnknown,
      statusSuccessSurface: statusSuccessSurface ?? this.statusSuccessSurface,
      statusSuccessForeground:
          statusSuccessForeground ?? this.statusSuccessForeground,
      selectionAccent: selectionAccent ?? this.selectionAccent,
      eraserCursor: eraserCursor ?? this.eraserCursor,
    );
  }

  @override
  NotedColors lerp(ThemeExtension<NotedColors>? other, double t) {
    if (other is! NotedColors) return this;
    return NotedColors(
      sidebarBackground:
          Color.lerp(sidebarBackground, other.sidebarBackground, t)!,
      canvasBackdrop: Color.lerp(canvasBackdrop, other.canvasBackdrop, t)!,
      paperSurface: Color.lerp(paperSurface, other.paperSurface, t)!,
      paperBorder: Color.lerp(paperBorder, other.paperBorder, t)!,
      paperGuideLine: Color.lerp(paperGuideLine, other.paperGuideLine, t)!,
      lightPaperSurface:
          Color.lerp(lightPaperSurface, other.lightPaperSurface, t)!,
      lightPaperBorder:
          Color.lerp(lightPaperBorder, other.lightPaperBorder, t)!,
      lightPaperGuideLine:
          Color.lerp(lightPaperGuideLine, other.lightPaperGuideLine, t)!,
      subtleDivider: Color.lerp(subtleDivider, other.subtleDivider, t)!,
      mutedText: Color.lerp(mutedText, other.mutedText, t)!,
      statusSupported: Color.lerp(statusSupported, other.statusSupported, t)!,
      statusUnsupported:
          Color.lerp(statusUnsupported, other.statusUnsupported, t)!,
      statusUnknown: Color.lerp(statusUnknown, other.statusUnknown, t)!,
      statusSuccessSurface:
          Color.lerp(statusSuccessSurface, other.statusSuccessSurface, t)!,
      statusSuccessForeground: Color.lerp(
        statusSuccessForeground,
        other.statusSuccessForeground,
        t,
      )!,
      selectionAccent: Color.lerp(selectionAccent, other.selectionAccent, t)!,
      eraserCursor: Color.lerp(eraserCursor, other.eraserCursor, t)!,
    );
  }
}

/// Document ink presets (stored verbatim as ARGB ints in `.noted` archives).
class NotedInkPalette {
  NotedInkPalette._();

  static const List<int> penColors = <int>[
    0xFF1F2937, // Graphite
    0xFF2563EB, // Ink Blue
    0xFFB91C1C, // Crimson
    0xFF15803D, // Forest
  ];

  static const List<int> highlighterColors = <int>[
    0xFFFDE047, // Yellow
    0xFF86EFAC, // Mint
    0xFF93C5FD, // Sky
    0xFFF9A8D4, // Rose
  ];

  static const List<double> penWidthsPt = <double>[1.6, 2.4, 4.0];
  static const List<double> highlighterWidthsPt = <double>[10.0, 14.0, 20.0];
}

/// Application theme builders for Light and Dark modes.
class NotedTheme {
  NotedTheme._();

  static const Color _seedColor = Color(0xFF2B5B84);

  static ThemeData light() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _seedColor,
      brightness: Brightness.light,
    );
    const tokens = NotedColors(
      sidebarBackground: Color(0xFFF5F6F8),
      canvasBackdrop: Color(0xFFE9ECF1),
      paperSurface: Color(0xFFFFFFFF),
      paperBorder: Color(0xFFD0D5DD),
      paperGuideLine: Color(0xFFE3E8F0),
      lightPaperSurface: Color(0xFFFFFFFF),
      lightPaperBorder: Color(0xFFD0D5DD),
      lightPaperGuideLine: Color(0xFFE3E8F0),
      subtleDivider: Color(0xFFE1E5EB),
      mutedText: Color(0xFF5D6675),
      statusSupported: Color(0xFF1A7F37),
      statusUnsupported: Color(0xFFB42318),
      statusUnknown: Color(0xFF9A6700),
      statusSuccessSurface: Color(0xFFE6F4EA),
      statusSuccessForeground: Color(0xFF14532D),
      selectionAccent: Color(0xFF2563EB),
      eraserCursor: Color(0xFF6B7280),
    );
    return _buildTheme(colorScheme, tokens);
  }

  static ThemeData dark() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _seedColor,
      brightness: Brightness.dark,
    );
    const tokens = NotedColors(
      sidebarBackground: Color(0xFF181A1F),
      canvasBackdrop: Color(0xFF111317),
      paperSurface: Color(0xFF1C1F26),
      paperBorder: Color(0xFF343A46),
      paperGuideLine: Color(0xFF2B313C),
      lightPaperSurface: Color(0xFFFFFFFF),
      lightPaperBorder: Color(0xFFD0D5DD),
      lightPaperGuideLine: Color(0xFFE3E8F0),
      subtleDivider: Color(0xFF2A2F38),
      mutedText: Color(0xFF9DA7B7),
      statusSupported: Color(0xFF4ADE80),
      statusUnsupported: Color(0xFFF87171),
      statusUnknown: Color(0xFFFBBF24),
      statusSuccessSurface: Color(0xFF163222),
      statusSuccessForeground: Color(0xFF86EFAC),
      selectionAccent: Color(0xFF60A5FA),
      eraserCursor: Color(0xFF9CA3AF),
    );
    return _buildTheme(colorScheme, tokens);
  }

  static ThemeData _buildTheme(ColorScheme colorScheme, NotedColors tokens) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.canvasBackdrop,
      dividerColor: tokens.subtleDivider,
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.sidebarBackground,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      extensions: <ThemeExtension<dynamic>>[tokens],
    );
  }
}

extension NotedThemeContext on BuildContext {
  NotedColors get notedColors => Theme.of(this).extension<NotedColors>()!;
}
