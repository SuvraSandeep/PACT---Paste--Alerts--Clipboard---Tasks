import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/local_item_repository.dart';
import '../features/inbox/txt_file_service.dart';
import '../features/shell/pact_shell.dart';
import '../settings/appearance_settings.dart';

class PactApp extends StatefulWidget {
  const PactApp({
    super.key,
    this.openRepository,
    this.appearanceStore,
    this.txtFiles,
    this.incomingTextFiles,
  });

  final Future<ItemStore> Function()? openRepository;
  final AppearanceStore? appearanceStore;
  final TxtFileService? txtFiles;
  final IncomingTextFiles? incomingTextFiles;

  @override
  State<PactApp> createState() => _PactAppState();
}

class _PactAppState extends State<PactApp> {
  late final AppearanceController appearance = AppearanceController(
    widget.appearanceStore ?? const FileAppearanceStore(),
  );

  @override
  void initState() {
    super.initState();
    unawaited(appearance.load());
  }

  @override
  void dispose() {
    appearance.dispose();
    super.dispose();
  }

  ThemeData _theme(PactTheme choice, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final seed = switch (choice) {
      PactTheme.neon => const Color(0xFFDD5CFF),
      PactTheme.forest => const Color(0xFF34D399),
      PactTheme.sunset => const Color(0xFFFFA45B),
      _ => const Color(0xFF38BDF8),
    };
    final background = dark
        ? choice == PactTheme.neon
              ? const Color(0xFF080511)
              : choice == PactTheme.forest
              ? const Color(0xFF08120F)
              : choice == PactTheme.sunset
              ? const Color(0xFF170D0B)
              : const Color(0xFF06090D)
        : const Color(0xFFF4F7FB);
    final card = dark
        ? choice == PactTheme.neon
              ? const Color(0xFF1B102B)
              : choice == PactTheme.forest
              ? const Color(0xFF10221B)
              : choice == PactTheme.sunset
              ? const Color(0xFF2A1714)
              : const Color(0xFF0F1624)
        : const Color(0xFFFFFFFF);
    final outline = dark
        ? Colors.white.withValues(alpha: 0.09)
        : Colors.black.withValues(alpha: 0.08);
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
    ).copyWith(surface: background, surfaceContainerHighest: card);

    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: background,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        indicatorColor: seed.withValues(alpha: dark ? 0.2 : 0.16),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? const Color(0xFF0D1420) : const Color(0xFFFFFFFF),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: seed, width: 1.5),
        ),
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: outline),
        ),
        margin: const EdgeInsets.symmetric(vertical: 5),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: appearance,
    builder: (context, _) {
      final choice = appearance.settings.theme;
      final mode = switch (choice) {
        PactTheme.system => ThemeMode.system,
        PactTheme.light => ThemeMode.light,
        _ => ThemeMode.dark,
      };
      return MaterialApp(
        title: 'PACT',
        debugShowCheckedModeBanner: false,
        theme: _theme(choice, Brightness.light),
        darkTheme: _theme(choice, Brightness.dark),
        themeMode: mode,
        home: PactShell(
          openRepository: widget.openRepository,
          appearance: appearance,
          txtFiles: widget.txtFiles,
          incomingTextFiles: widget.incomingTextFiles,
        ),
      );
    },
  );
}
