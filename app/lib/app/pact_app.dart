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
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF315F72)),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF81C6DA),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: PactShell(openRepository: openRepository),
    );
  }
}
