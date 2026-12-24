import 'package:flutter/material.dart';
import 'package:noted_core/noted_core.dart';

export 'package:noted_flutter/state/app_settings_store_factory.dart';

/// Persisted user preferences restored cleanly across app launches.
@immutable
class AppSettings {
  AppSettings({
    this.themeMode = ThemeMode.system,
    this.localeCode = 'en',
    this.canvasPaperMode = CanvasPaperMode.followAppTheme,
    this.keepAssetsOnWhitePaper = true,
    this.isSidebarOpen = true,
    this.autoSaveEnabled = true,
    this.longPressWheelEnabled = true,
    this.invertedStylusErases = true,
    this.stylusOnlyDraw = false,
    this.eraserMode = EraserMode.wholeStroke,
    this.eraserRadiusPt = 12.0,
    this.penColorArgb = 0xFF1F2937,
    this.penWidthPt = 2.2,
    this.highlighterColorArgb = 0xFFFDE047,
    this.highlighterWidthPt = 14.0,
    this.defaultPageBackground = PageBackgroundType.ruled,
    this.defaultIsInfinite = false,
    StylusActionConfig? stylusActionConfig,
    this.lastSelectedNotebookId,
    this.lastSelectedNoteId,
  }) : stylusActionConfig = stylusActionConfig ?? StylusActionConfig();

  final ThemeMode themeMode;
  final String localeCode;
  final CanvasPaperMode canvasPaperMode;
  final bool keepAssetsOnWhitePaper;
  final bool isSidebarOpen;
  final bool autoSaveEnabled;
  final bool longPressWheelEnabled;
  final bool invertedStylusErases;
  final bool stylusOnlyDraw;
  final EraserMode eraserMode;
  final double eraserRadiusPt;
  final int penColorArgb;
  final double penWidthPt;
  final int highlighterColorArgb;
  final double highlighterWidthPt;
  final PageBackgroundType defaultPageBackground;
  final bool defaultIsInfinite;
  final StylusActionConfig stylusActionConfig;
  final String? lastSelectedNotebookId;
  final String? lastSelectedNoteId;

  AppSettings copyWith({
    ThemeMode? themeMode,
    String? localeCode,
    CanvasPaperMode? canvasPaperMode,
    bool? keepAssetsOnWhitePaper,
    bool? isSidebarOpen,
    bool? autoSaveEnabled,
    bool? longPressWheelEnabled,
    bool? invertedStylusErases,
    bool? stylusOnlyDraw,
    EraserMode? eraserMode,
    double? eraserRadiusPt,
    int? penColorArgb,
    double? penWidthPt,
    int? highlighterColorArgb,
    double? highlighterWidthPt,
    PageBackgroundType? defaultPageBackground,
    bool? defaultIsInfinite,
    StylusActionConfig? stylusActionConfig,
    Object? lastSelectedNotebookId = _unset,
    Object? lastSelectedNoteId = _unset,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      localeCode: localeCode ?? this.localeCode,
      canvasPaperMode: canvasPaperMode ?? this.canvasPaperMode,
      keepAssetsOnWhitePaper:
          keepAssetsOnWhitePaper ?? this.keepAssetsOnWhitePaper,
      isSidebarOpen: isSidebarOpen ?? this.isSidebarOpen,
      autoSaveEnabled: autoSaveEnabled ?? this.autoSaveEnabled,
      longPressWheelEnabled:
          longPressWheelEnabled ?? this.longPressWheelEnabled,
      invertedStylusErases: invertedStylusErases ?? this.invertedStylusErases,
      stylusOnlyDraw: stylusOnlyDraw ?? this.stylusOnlyDraw,
      eraserMode: eraserMode ?? this.eraserMode,
      eraserRadiusPt: eraserRadiusPt ?? this.eraserRadiusPt,
      penColorArgb: penColorArgb ?? this.penColorArgb,
      penWidthPt: penWidthPt ?? this.penWidthPt,
      highlighterColorArgb: highlighterColorArgb ?? this.highlighterColorArgb,
      highlighterWidthPt: highlighterWidthPt ?? this.highlighterWidthPt,
      defaultPageBackground:
          defaultPageBackground ?? this.defaultPageBackground,
      defaultIsInfinite: defaultIsInfinite ?? this.defaultIsInfinite,
      stylusActionConfig: stylusActionConfig ?? this.stylusActionConfig,
      lastSelectedNotebookId: identical(lastSelectedNotebookId, _unset)
          ? this.lastSelectedNotebookId
          : lastSelectedNotebookId as String?,
      lastSelectedNoteId: identical(lastSelectedNoteId, _unset)
          ? this.lastSelectedNoteId
          : lastSelectedNoteId as String?,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'schemaVersion': 1,
        'themeMode': themeMode.name,
        'localeCode': localeCode,
        'canvasPaperMode': canvasPaperMode.name,
        'keepAssetsOnWhitePaper': keepAssetsOnWhitePaper,
        'isSidebarOpen': isSidebarOpen,
        'autoSaveEnabled': autoSaveEnabled,
        'longPressWheelEnabled': longPressWheelEnabled,
        'invertedStylusErases': invertedStylusErases,
        'stylusOnlyDraw': stylusOnlyDraw,
        'eraserMode': eraserMode.name,
        'eraserRadiusPt': eraserRadiusPt,
        'penColorArgb': penColorArgb,
        'penWidthPt': penWidthPt,
        'highlighterColorArgb': highlighterColorArgb,
        'highlighterWidthPt': highlighterWidthPt,
        'defaultPageBackground': defaultPageBackground.name,
        'defaultIsInfinite': defaultIsInfinite,
        'stylusActionConfig': stylusActionConfig.toJson(),
        'lastSelectedNotebookId': lastSelectedNotebookId,
        'lastSelectedNoteId': lastSelectedNoteId,
      };

  factory AppSettings.fromJson(Map<String, Object?> json) {
    final defaults = AppSettings();
    final rawBg = _enumByName<PageBackgroundType>(
      PageBackgroundType.values,
      json['defaultPageBackground'],
      defaults.defaultPageBackground,
    );
    final safeBg =
        rawBg == PageBackgroundType.asset ? PageBackgroundType.ruled : rawBg;

    final rawActionConfig = json['stylusActionConfig'];
    StylusActionConfig parsedActionConfig = defaults.stylusActionConfig;
    if (rawActionConfig is Map<Object?, Object?>) {
      final map = <String, Object?>{};
      rawActionConfig.forEach((key, value) {
        if (key is String) map[key] = value;
      });
      parsedActionConfig = StylusActionConfig.fromJson(map);
    }

    final rawLocale = json['localeCode'];
    final localeCode =
        rawLocale == 'ar' || rawLocale == 'en' ? rawLocale! as String : 'en';

    return AppSettings(
      themeMode: _enumByName(
        ThemeMode.values,
        json['themeMode'],
        defaults.themeMode,
      ),
      localeCode: localeCode,
      canvasPaperMode: _enumByName(
        CanvasPaperMode.values,
        json['canvasPaperMode'],
        defaults.canvasPaperMode,
      ),
      keepAssetsOnWhitePaper:
          _readBool(json, 'keepAssetsOnWhitePaper', defaults.keepAssetsOnWhitePaper),
      isSidebarOpen: _readBool(json, 'isSidebarOpen', defaults.isSidebarOpen),
      autoSaveEnabled:
          _readBool(json, 'autoSaveEnabled', defaults.autoSaveEnabled),
      longPressWheelEnabled:
          _readBool(json, 'longPressWheelEnabled', defaults.longPressWheelEnabled),
      invertedStylusErases:
          _readBool(json, 'invertedStylusErases', defaults.invertedStylusErases),
      stylusOnlyDraw:
          _readBool(json, 'stylusOnlyDraw', defaults.stylusOnlyDraw),
      eraserMode: _enumByName(
        EraserMode.values,
        json['eraserMode'],
        defaults.eraserMode,
      ),
      eraserRadiusPt:
          _readDouble(json, 'eraserRadiusPt', defaults.eraserRadiusPt)
              .clamp(4.0, 48.0),
      penColorArgb: _readInt(json, 'penColorArgb', defaults.penColorArgb),
      penWidthPt:
          _readDouble(json, 'penWidthPt', defaults.penWidthPt).clamp(0.5, 24.0),
      highlighterColorArgb:
          _readInt(json, 'highlighterColorArgb', defaults.highlighterColorArgb),
      highlighterWidthPt:
          _readDouble(json, 'highlighterWidthPt', defaults.highlighterWidthPt)
              .clamp(4.0, 48.0),
      defaultPageBackground: safeBg,
      defaultIsInfinite:
          _readBool(json, 'defaultIsInfinite', defaults.defaultIsInfinite),
      stylusActionConfig: parsedActionConfig,
      lastSelectedNotebookId: json['lastSelectedNotebookId'] is String
          ? json['lastSelectedNotebookId']! as String
          : null,
      lastSelectedNoteId: json['lastSelectedNoteId'] is String
          ? json['lastSelectedNoteId']! as String
          : null,
    );
  }

  static const Object _unset = Object();

  static T _enumByName<T extends Enum>(
    List<T> values,
    Object? raw,
    T fallback,
  ) {
    if (raw is! String) return fallback;
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return fallback;
  }

  static bool _readBool(Map<String, Object?> json, String key, bool fallback) {
    final v = json[key];
    return v is bool ? v : fallback;
  }

  static int _readInt(Map<String, Object?> json, String key, int fallback) {
    final v = json[key];
    return v is int ? v : fallback;
  }

  static double _readDouble(
    Map<String, Object?> json,
    String key,
    double fallback,
  ) {
    final v = json[key];
    return v is num && v.isFinite ? v.toDouble() : fallback;
  }
}

/// Abstract persistence interface for [AppSettings].
abstract class AppSettingsStore {
  Future<AppSettings?> loadSettings();
  Future<void> saveSettings(AppSettings settings);
}

/// In-memory [AppSettingsStore] used in tests and memory-backed workspaces.
class MemoryAppSettingsStore implements AppSettingsStore {
  AppSettings? _stored;

  @override
  Future<AppSettings?> loadSettings() async => _stored;

  @override
  Future<void> saveSettings(AppSettings settings) async {
    _stored = settings;
  }
}
