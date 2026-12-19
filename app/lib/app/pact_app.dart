import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/local_item_repository.dart';
import '../features/inbox/txt_file_service.dart';
import '../features/shell/pact_shell.dart';
import '../settings/appearance_settings.dart';

class PactThemePalette extends ThemeExtension<PactThemePalette> {
  const PactThemePalette({
    required this.bg,
    required this.sidebar,
    required this.card,
    required this.surfaceHover,
    required this.input,
    required this.accent,
    required this.secondaryAccent,
    required this.accentSoft,
    required this.onAccent,
    required this.border,
    required this.mutedText,
    required this.liveGreen,
  });

  final Color bg;
  final Color sidebar;
  final Color card;
  final Color surfaceHover;
  final Color input;
  final Color accent;
  final Color secondaryAccent;
  final Color accentSoft;
  final Color onAccent;
  final Color border;
  final Color mutedText;
  final Color liveGreen;

  static PactThemePalette resolve(ThemeData theme) =>
      theme.extension<PactThemePalette>() ??
      PactThemePalette.of(
        theme.brightness == Brightness.dark ? PactTheme.dark : PactTheme.light,
        theme.brightness,
      );

  static PactThemePalette of(PactTheme choice, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    if (!dark) {
      return const PactThemePalette(
        bg: Color(0xFFF4F7FB),
        sidebar: Color(0xFFEAF0F7),
        card: Color(0xFFFFFFFF),
        surfaceHover: Color(0xFFF0F5FC),
        input: Color(0xFFFFFFFF),
        accent: Color(0xFF0284C7),
        secondaryAccent: Color(0xFF0284C7),
        accentSoft: Color(0x1F0284C7),
        onAccent: Color(0xFFFFFFFF),
        border: Color(0x170F172A),
        mutedText: Color(0xFF52637A),
        liveGreen: Color(0xFF059669),
      );
    }
    return switch (choice) {
      PactTheme.neon => const PactThemePalette(
        bg: Color(0xFF080511),
        sidebar: Color(0xFF0E081C),
        card: Color(0xFF1B102B),
        surfaceHover: Color(0xFF25173B),
        input: Color(0xFF140C22),
        accent: Color(0xFFDD5CFF),
        secondaryAccent: Color(0xFFDD5CFF),
        accentSoft: Color(0x29DD5CFF),
        onAccent: Color(0xFF1C0524),
        border: Color(0x29DD5CFF),
        mutedText: Color(0xFFB098C9),
        liveGreen: Color(0xFF34D399),
      ),
      PactTheme.forest => const PactThemePalette(
        bg: Color(0xFF08120F),
        sidebar: Color(0xFF0B1814),
        card: Color(0xFF10221B),
        surfaceHover: Color(0xFF173026),
        input: Color(0xFF0D1C16),
        accent: Color(0xFF34D399),
        secondaryAccent: Color(0xFF34D399),
        accentSoft: Color(0x2634D399),
        onAccent: Color(0xFF042016),
        border: Color(0x2434D399),
        mutedText: Color(0xFF8AB4A3),
        liveGreen: Color(0xFF34D399),
      ),
      PactTheme.sunset => const PactThemePalette(
        bg: Color(0xFF170D0B),
        sidebar: Color(0xFF1E110F),
        card: Color(0xFF2A1714),
        surfaceHover: Color(0xFF361E1A),
        input: Color(0xFF221310),
        accent: Color(0xFFFFA45B),
        secondaryAccent: Color(0xFFFFA45B),
        accentSoft: Color(0x29FFA45B),
        onAccent: Color(0xFF2A1006),
        border: Color(0x26FFA45B),
        mutedText: Color(0xFFC79F90),
        liveGreen: Color(0xFF34D399),
      ),
      PactTheme.cyberpunk => const PactThemePalette(
        bg: Color(0xFF030308),
        sidebar: Color(0xFF060612),
        card: Color(0xFF0B0B1E),
        surfaceHover: Color(0xFF13112B),
        input: Color(0xFF070714),
        accent: Color(0xFF00F0FF),
        secondaryAccent: Color(0xFFD946EF),
        accentSoft: Color(0x2400F0FF),
        onAccent: Color(0xFF031018),
        border: Color(0x4AD946EF),
        mutedText: Color(0xFF9DA3CC),
        liveGreen: Color(0xFF00FF9D),
      ),
      _ => const PactThemePalette(
        bg: Color(0xFF06090D),
        sidebar: Color(0xFF090E15),
        card: Color(0xFF0F1624),
        surfaceHover: Color(0xFF151E30),
        input: Color(0xFF0D1420),
        accent: Color(0xFF38BDF8),
        secondaryAccent: Color(0xFF38BDF8),
        accentSoft: Color(0x2438BDF8),
        onAccent: Color(0xFF06131F),
        border: Color(0x17FFFFFF),
        mutedText: Color(0xFF8EA0B5),
        liveGreen: Color(0xFF34D399),
      ),
    };
  }

  @override
  PactThemePalette copyWith({
    Color? bg,
    Color? sidebar,
    Color? card,
    Color? surfaceHover,
    Color? input,
    Color? accent,
    Color? secondaryAccent,
    Color? accentSoft,
    Color? onAccent,
    Color? border,
    Color? mutedText,
    Color? liveGreen,
  }) => PactThemePalette(
    bg: bg ?? this.bg,
    sidebar: sidebar ?? this.sidebar,
    card: card ?? this.card,
    surfaceHover: surfaceHover ?? this.surfaceHover,
    input: input ?? this.input,
    accent: accent ?? this.accent,
    secondaryAccent: secondaryAccent ?? this.secondaryAccent,
    accentSoft: accentSoft ?? this.accentSoft,
    onAccent: onAccent ?? this.onAccent,
    border: border ?? this.border,
    mutedText: mutedText ?? this.mutedText,
    liveGreen: liveGreen ?? this.liveGreen,
  );

  @override
  PactThemePalette lerp(covariant PactThemePalette? other, double t) {
    if (other == null) return this;
    return PactThemePalette(
      bg: Color.lerp(bg, other.bg, t)!,
      sidebar: Color.lerp(sidebar, other.sidebar, t)!,
      card: Color.lerp(card, other.card, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      input: Color.lerp(input, other.input, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      secondaryAccent: Color.lerp(secondaryAccent, other.secondaryAccent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      border: Color.lerp(border, other.border, t)!,
      mutedText: Color.lerp(mutedText, other.mutedText, t)!,
      liveGreen: Color.lerp(liveGreen, other.liveGreen, t)!,
    );
  }
}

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
    final palette = PactThemePalette.of(choice, brightness);
    final isCyber =
        choice == PactTheme.cyberpunk && brightness == Brightness.dark;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: palette.accent,
          brightness: brightness,
        ).copyWith(
          primary: palette.accent,
          onPrimary: palette.onAccent,
          secondary: palette.secondaryAccent,
          onSecondary: isCyber ? const Color(0xFF1F0329) : palette.onAccent,
          surface: palette.bg,
          onSurface: isCyber ? const Color(0xFFE6FAFF) : null,
          surfaceContainerLowest: palette.sidebar,
          surfaceContainerLow: palette.sidebar,
          surfaceContainer: palette.card,
          surfaceContainerHigh: palette.surfaceHover,
          surfaceContainerHighest: palette.card,
          onSurfaceVariant: palette.mutedText,
          outlineVariant: palette.border,
        );

    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      extensions: [palette],
      scaffoldBackgroundColor: palette.bg,
      canvasColor: palette.sidebar,
      dividerTheme: DividerThemeData(color: palette.border, thickness: 1),
      drawerTheme: DrawerThemeData(
        backgroundColor: palette.sidebar,
        surfaceTintColor: Colors.transparent,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: palette.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.sidebar,
        surfaceTintColor: Colors.transparent,
        indicatorColor: palette.accentSoft,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.input,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: palette.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: palette.accent, width: 1.5),
        ),
      ),
      cardTheme: CardThemeData(
        color: palette.card,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: palette.border),
        ),
        margin: const EdgeInsets.symmetric(vertical: 5),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.card,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.card,
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: palette.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: palette.border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: palette.card,
        contentTextStyle: TextStyle(color: scheme.onSurface),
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
          enableFirstRunTour: widget.openRepository == null,
          appearance: appearance,
          txtFiles: widget.txtFiles,
          incomingTextFiles: widget.incomingTextFiles,
        ),
      );
    },
  );
}
