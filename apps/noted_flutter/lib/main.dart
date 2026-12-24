import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/l10n/app_localizations.dart';
import 'package:noted_flutter/state/app_settings.dart';
import 'package:noted_flutter/state/workspace_controller.dart';
import 'package:noted_flutter/stylus/flutter_pointer_stylus_adapter.dart';
import 'package:noted_flutter/stylus/native_stylus_channel_bridge.dart';
import 'package:noted_flutter/theme/noted_theme.dart';
import 'package:noted_flutter/ui/app_shell.dart';

void main() {
  runApp(const NotedApp());
}

class NotedApp extends StatefulWidget {
  const NotedApp({
    super.key,
    this.repository,
    this.settingsStore,
  });

  final LocalLibraryRepository? repository;
  final AppSettingsStore? settingsStore;

  @override
  State<NotedApp> createState() => _NotedAppState();
}

class _NotedAppState extends State<NotedApp> with WidgetsBindingObserver {
  late final WorkspaceController _controller;
  late final FlutterPointerStylusAdapter _stylusAdapter;
  late final NativeStylusChannelBridge _stylusBridge;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = WorkspaceController(
      repository: widget.repository,
      settingsStore: widget.settingsStore,
    );
    _stylusAdapter = FlutterPointerStylusAdapter();
    _stylusBridge = NativeStylusChannelBridge(fallback: _stylusAdapter);
    unawaited(_stylusBridge.tryAttach());
    HardwareKeyboard.instance.addHandler(_handleHardwareKeyEvent);
  }

  bool _isTextFieldFocused() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _handleHardwareKeyEvent(KeyEvent event) {
    if (_isTextFieldFocused()) return false;
    if (event is KeyDownEvent) {
      final keyboard = HardwareKeyboard.instance;
      final isCtrlOrMeta =
          keyboard.isControlPressed || keyboard.isMetaPressed;
      final key = event.logicalKey;

      if (isCtrlOrMeta) {
        if (key == LogicalKeyboardKey.keyZ) {
          if (keyboard.isShiftPressed) {
            _controller.redo();
          } else {
            _controller.undo();
          }
          return true;
        }
        if (key == LogicalKeyboardKey.keyY) {
          _controller.redo();
          return true;
        }
        if (key == LogicalKeyboardKey.keyS) {
          unawaited(_controller.saveActiveNoteToArchive());
          return true;
        }
      } else if (_controller.activeSession?.hasSelection ?? false) {
        if (key == LogicalKeyboardKey.delete ||
            key == LogicalKeyboardKey.backspace) {
          _controller.deleteSelection();
          return true;
        }
        if (key == LogicalKeyboardKey.escape) {
          _controller.clearSelection();
          return true;
        }
      }
    }
    return _stylusAdapter.handleHardwareKeyEvent(event);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      unawaited(_controller.flushAllPendingSaves());
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKeyEvent);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_stylusBridge.dispose());
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (BuildContext context, _) {
        return MaterialApp(
          onGenerateTitle: (BuildContext ctx) => AppLocalizations.of(ctx).appTitle,
          debugShowCheckedModeBanner: false,
          theme: NotedTheme.light(),
          darkTheme: NotedTheme.dark(),
          themeMode: _controller.themeMode,
          locale: _controller.locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: AppShell(
            controller: _controller,
            stylusAdapter: _stylusAdapter,
            stylusBridge: _stylusBridge,
          ),
        );
      },
    );
  }
}
