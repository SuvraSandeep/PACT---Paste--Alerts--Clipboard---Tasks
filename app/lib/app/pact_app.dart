import 'package:material_ui/material_ui.dart';

import '../features/shell/pact_shell.dart';
import '../data/local_item_repository.dart';

class PactApp extends StatelessWidget {
  const PactApp({super.key, this.openRepository});

  final Future<ItemStore> Function()? openRepository;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PACT',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF38BDF8)),
        useMaterial3: true,
        cardTheme: const CardThemeData(
          margin: EdgeInsets.symmetric(vertical: 5),
        ),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF38BDF8),
          brightness: Brightness.dark,
        ).copyWith(surface: const Color(0xFF06090D)),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF06090D),
        cardTheme: const CardThemeData(
          color: Color(0xFF131922),
          margin: EdgeInsets.symmetric(vertical: 5),
        ),
      ),
      themeMode: ThemeMode.dark,
      home: PactShell(openRepository: openRepository),
    );
  }
}
