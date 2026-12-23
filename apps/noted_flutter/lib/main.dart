import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/l10n/app_localizations.dart';
import 'package:noted_flutter/state/workspace_controller.dart';
import 'package:noted_flutter/stylus/flutter_pointer_stylus_adapter.dart';
import 'package:noted_flutter/theme/noted_theme.dart';
import 'package:noted_flutter/ui/app_shell.dart';

void main() {
  runApp(const NotedApp());
}

class NotedApp extends StatefulWidget {
  const NotedApp({
    super.key,
    this.repository,
  });

  final LocalLibraryRepository? repository;

  @override
  State<NotedApp> createState() => _NotedAppState();
}

class _NotedAppState extends State<NotedApp> {
  late final WorkspaceController _controller;
  late final FlutterPointerStylusAdapter _stylusAdapter;

  @override
  void initState() {
    super.initState();
    _controller = WorkspaceController(repository: widget.repository);
    _stylusAdapter = FlutterPointerStylusAdapter();
  }

  @override
  void dispose() {
    unawaited(_stylusAdapter.dispose());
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
          ),
        );
      },
    );
  }
}
