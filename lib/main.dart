import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  runApp(const BratLauncherApp());
}

enum DeviceTier { light, flagship }

class SoftwareItem {
  final String id;
  final String name;
  final String fileName;
  final String category;
  final String sizeText;
  final DeviceTier requiredTier;
  final String noteBody;
  bool savedInNotebook = false;

  SoftwareItem({
    required this.id,
    required this.name,
    required this.fileName,
    required this.category,
    required this.sizeText,
    required this.requiredTier,
    required this.noteBody,
  });
}

class BratLauncherApp extends StatelessWidget {
  const BratLauncherApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'БратЛаунчер',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const LauncherHome(),
    );
  }
}

class LauncherHome extends StatefulWidget {
  const LauncherHome({super.key});

  @override
  State<LauncherHome> createState() => _LauncherHomeState();
}

class _LauncherHomeState extends State<LauncherHome> {
  int _tabIndex = 0;
  bool _isFlagship = false; // false = бюджетник, true = флагман
  SoftwareItem? _openedApp;

  // Сюда добавляй свои программы, которые хочешь скачивать и открывать
  final List<SoftwareItem> _allFiles = [
    SoftwareItem(
      id: 'prog_1',
      name: 'Лёгкая программа 1',
      fileName: 'light_tool_1.pkg',
      category: 'Утилита',
      sizeText: '12 МБ',
      requiredTier: DeviceTier.light,
      noteBody:
          'Программа: Лёгкая программа 1\nФайл: light_tool_1.pkg\nСтатус: Сохранено в блокнот\nРежим: Работает на любом телефоне (включая бюджетные).',
    ),
    SoftwareItem(
      id: 'prog_2',
      name: 'Лёгкая программа 2',
      fileName: 'light_app_2.appimage',
      category: 'Инструмент',
      sizeText: '28 МБ',
      requiredTier: DeviceTier.light,
      noteBody:
          'Программа: Лёгкая программа 2\nФайл: light_app_2.appimage\nСтатус: Сохранено в блокнот\nРежим: Работает на любом телефоне.',
    ),
    SoftwareItem(
      id: 'prog_3',
      name: 'Требовательная программа 1',
      fileName: 'heavy_pro_suite.exe',
      category: 'Профессиональный софт',
      sizeText: '2.4 ГБ',
      requiredTier: DeviceTier.flagship,
      noteBody:
          'Программа: Требовательная программа 1\nФайл: heavy_pro_suite.exe\nСтатус: Сохранено в блокнот\nРежим: Только для флагманских устройств.',
    ),
    SoftwareItem(
      id: 'prog_4',
      name: 'Требовательная программа 2',
      fileName: 'heavy_studio_x64.exe',
      category: 'Графика / Обработка',
      sizeText: '3.1 ГБ',
      requiredTier: DeviceTier.flagship,
      noteBody:
          'Программа: Требовательная программа 2\nФайл: heavy_studio_x64.exe\nСтатус: Сохранено в блокнот\nРежим: Только для флагманских устройств.',
    ),
  ];

  bool _canUse(SoftwareItem item) {
    if (item.requiredTier == DeviceTier.light) return true;
    return _isFlagship;
  }

  Future<void> _downloadToNotebook(SoftwareItem item) async {
    if (!_canUse(item)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item.name} доступна только на флагманах.'),
        ),
      );
      return;
    }

    try {
      final dir = await getApplicationDocumentsDirectory();
      final notebookDir = Directory('${dir.path}/notebook_downloads');
      if (!await notebookDir.exists()) {
        await notebookDir.create(recursive: true);
      }
      final file = File('${notebookDir.path}/${item.fileName}.txt');
      await file.writeAsString(item.noteBody);
    } catch (_) {}

    setState(() {
      item.savedInNotebook = true;
    });

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${item.name} скачана в блокнот!')),
    );
  }

  void _openProgramWindow(SoftwareItem item) {
    setState(() {
      _openedApp = item;
      _tabIndex = 2; // Переключаем на вкладку "Окно"
    });
  }

  @override
  Widget build(BuildContext context) {
    final notebookItems = _allFiles.where((e) => e.savedInNotebook).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('БратЛаунчер'),
        actions: [
          Row(
            children: [
              Text(
                _isFlagship ? 'Флагман' : 'Бюджетник',
                style: const TextStyle(fontSize: 12),
              ),
              Switch(
                value: _isFlagship,
                onChanged: (v) => setState(() => _isFlagship = v),
              ),
            ],
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          _buildFilesTab(),
          _buildNotebookTab(notebookItems),
          _buildWindowTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.folder_open), label: 'Файлы'),
          NavigationDestination(icon: Icon(Icons.book), label: 'Блокнот'),
          NavigationDestination(icon: Icon(Icons.window), label: 'Окно'),
        ],
      ),
    );
  }

  Widget _buildFilesTab() {
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _allFiles.length,
      itemBuilder: (context, index) {
        final item = _allFiles[index];
        final allowed = _canUse(item);
        final isLight = item.requiredTier == DeviceTier.light;

        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        item.name,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                    ),
                    Chip(
                      label: Text(isLight ? 'Для всех' : 'Только флагман'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${item.fileName} • ${item.category} • ${item.sizeText}',
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (item.savedInNotebook)
                      FilledButton.tonal(
                        onPressed: () => _openProgramWindow(item),
                        child: const Text('Открыть'),
                      )
                    else
                      FilledButton(
                        onPressed: allowed ? () => _downloadToNotebook(item) : null,
                        child: Text(
                          allowed ? 'Скачать в блокнот' : 'Не для бюджетника',
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildNotebookTab(List<SoftwareItem> items) {
    if (items.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Блокнот пуст. Выбери файл во вкладке «Файлы» и нажми «Скачать в блокнот».',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            leading: const Icon(Icons.description),
            title: Text(item.name),
            subtitle: Text(item.fileName),
            trailing: const Icon(Icons.play_arrow),
            onTap: () => _openProgramWindow(item),
          ),
        );
      },
    );
  }

  Widget _buildWindowTab() {
    if (_openedApp == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Окно закрыто. Нажми на программу во вкладке «Блокнот», чтобы открыть её.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.blueGrey.shade900,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Окно: ${_openedApp!.name}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _openedApp = null),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.black,
                border: Border.all(color: Colors.blueGrey.shade800),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
              ),
              child: SingleChildScrollView(
                child: Text(
                  _openedApp!.noteBody,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
