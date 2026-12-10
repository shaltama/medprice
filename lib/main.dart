import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'ai/chat_controller.dart';
import 'data/import_service.dart';
import 'data/rag_index_service.dart';
import 'data/record_repository.dart';
import 'data/settings_store.dart';
import 'ui/pages/bootstrap_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final settings = SettingsStore();
  await settings.load();

  final repo = RecordRepository();
  final rag = RagIndexService();
  final importer = ImportService(repo: repo, rag: rag);
  final chat = ChatController(
    repo: repo,
    rag: rag,
    settingsStore: settings,
  )..useWeb = settings.value.webSearchEnabled;

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        Provider.value(value: repo),
        Provider.value(value: rag),
        Provider.value(value: importer),
        ChangeNotifierProvider.value(value: chat),
      ],
      child: const MedPriceApp(),
    ),
  );
}

class MedPriceApp extends StatelessWidget {
  const MedPriceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '医械智研',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const BootstrapScreen(),
    );
  }
}
