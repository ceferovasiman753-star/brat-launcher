import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  runApp(const AsimanRunnerApp());
}

enum TargetKind {
  nativeDesktopBin, // .exe / .msi / .bin -> запуск через ядро Асиман Runtime
  armScriptOrElf,   // .sh / ARM64 -> прямой запуск процессором
  androidPackage,   // .apk -> системная установка
}

class WorkspaceProgram {
  final String title;
  final String fileName;
  final String localPath;
  final int sizeBytes;
  final TargetKind kind;

  WorkspaceProgram({
    required this.title,
    required this.fileName,
    required this.localPath,
    required this.sizeBytes,
    required this.kind,
  });

  String get formattedSize {
    final mb = sizeBytes / (1024 * 1024);
    if (mb >= 1.0) return '${mb.toStringAsFixed(1)} МБ';
    return '${(sizeBytes / 1024).toStringAsFixed(0)} КБ';
  }
}

class AsimanRunnerApp extends StatelessWidget {
  const AsimanRunnerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Асиман Runner',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.cyanAccent,
          brightness: Brightness.dark,
        ),
      ),
      home: const AsimanWorkspace(),
    );
  }
}

class AsimanWorkspace extends StatefulWidget {
  const AsimanWorkspace({super.key});

  @override
  State<AsimanWorkspace> createState() => _AsimanWorkspaceState();
}

class _AsimanWorkspaceState extends State<AsimanWorkspace> {
  static const MethodChannel _coreChannel = MethodChannel('asiman.core/runtime');

  int _tabIndex = 0;
  bool _performanceBoost = true;
  bool _isDownloading = false;
  double _downloadProgress = 0.0;

  String _cpuModel = 'ARM64';
  int _coresCount = 8;
  bool _coreReady = false;
  String _nativeLibPath = '';

  final TextEditingController _urlController = TextEditingController();
  final List<WorkspaceProgram> _programs = [];

  WorkspaceProgram? _runningProgram;
  String _sessionLog = '';
  bool _sessionActive = false;

  @override
  void initState() {
    super.initState();
    _initAsimanCore();
    _loadPrograms();
  }

  Future<void> _initAsimanCore() async {
    try {
      final cores = Platform.numberOfProcessors;
      final uname = await Process.run('uname', ['-m']);
      final arch = uname.stdout.toString().trim();

      String libDir = '';
      bool hasCore = false;
      try {
        final info = await _coreChannel.invokeMapMethod<String, dynamic>('getCoreInfo');
        if (info != null) {
          libDir = (info['nativeLibDir'] ?? '').toString();
          hasCore = info['corePresent'] == true;
        }
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _coresCount = cores;
        if (arch.isNotEmpty) _cpuModel = arch;
        _nativeLibPath = libDir;
        _coreReady = hasCore;
      });
    } catch (_) {}
  }

  Future<Directory> _workspaceDir() async {
    final root = await getApplicationDocumentsDirectory();
    final dir = Directory('${root.path}/asiman_workspace');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  TargetKind _resolveKind(String name) {
    final low = name.toLowerCase();
    if (low.endsWith('.apk')) return TargetKind.androidPackage;
    if (low.endsWith('.sh') || low.endsWith('.arm64')) return TargetKind.armScriptOrElf;
    return TargetKind.nativeDesktopBin;
  }

  String _kindBadge(TargetKind kind) {
    switch (kind) {
      case TargetKind.nativeDesktopBin:
        return 'Асиман Core (x86/x64)';
      case TargetKind.armScriptOrElf:
        return 'Асиман Native ARM';
      case TargetKind.androidPackage:
        return 'Пакет установки';
    }
  }

  Future<void> _loadPrograms() async {
    try {
      final dir = await _workspaceDir();
      final files = dir.listSync().whereType<File>().toList();
      final loaded = <WorkspaceProgram>[];
      for (final f in files) {
        final name = f.uri.pathSegments.last;
        final size = await f.length();
        loaded.add(
          WorkspaceProgram(
            title: name,
            fileName: name,
            localPath: f.path,
            sizeBytes: size,
            kind: _resolveKind(name),
          ),
        );
      }
      if (mounted) {
        setState(() {
          _programs
            ..clear()
            ..addAll(loaded);
        });
      }
    } catch (_) {}
  }

  Future<void> _selectFromDevice() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.any);
    if (res == null || res.files.isEmpty) return;

    final file = res.files.first;
    if (file.path == null) return;

    final dir = await _workspaceDir();
    final destPath = '${dir.path}/${file.name}';
    await File(file.path!).copy(destPath);

    final item = WorkspaceProgram(
      title: file.name,
      fileName: file.name,
      localPath: destPath,
      sizeBytes: file.size,
      kind: _resolveKind(file.name),
    );

    setState(() {
      _programs.removeWhere((e) => e.fileName == item.fileName);
      _programs.insert(0, item);
    });

    await _launchProgram(item);
  }

  Future<void> _downloadFromUrl() async {
    final rawUrl = _urlController.text.trim();
    if (rawUrl.isEmpty) {
      _showToast('Вставь прямую ссылку на файл');
      return;
    }

    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !uri.hasScheme) {
      _showToast('Ссылка должна начинаться с https://');
      return;
    }

    setState(() {
      _isDownloading = true;
      _downloadProgress = 0.0;
    });

    final client = http.Client();
    IOSink? sink;
    try {
      final req = http.Request('GET', uri);
      final resp = await client.send(req);

      if (resp.statusCode != 200) {
        throw Exception('Код ответа: ${resp.statusCode}');
      }

      final total = resp.contentLength ?? 0;
      final fileName = (uri.pathSegments.isNotEmpty && uri.pathSegments.last.isNotEmpty)
          ? uri.pathSegments.last
          : 'app_${DateTime.now().millisecondsSinceEpoch}.exe';

      final dir = await _workspaceDir();
      final outFile = File('${dir.path}/$fileName');
      sink = outFile.openWrite();

      int received = 0;
      await for (final chunk in resp.stream) {
        received += chunk.length;
        sink.add(chunk);
        if (total > 0 && mounted) {
          setState(() => _downloadProgress = received / total);
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      final item = WorkspaceProgram(
        title: fileName,
        fileName: fileName,
        localPath: outFile.path,
        sizeBytes: received,
        kind: _resolveKind(fileName),
      );

      setState(() {
        _isDownloading = false;
        _urlController.clear();
        _programs.removeWhere((e) => e.fileName == item.fileName);
        _programs.insert(0, item);
      });

      await _launchProgram(item);
    } catch (e) {
      await sink?.close();
      if (mounted) {
        setState(() => _isDownloading = false);
        _showToast('Ошибка загрузки: $e');
      }
    } finally {
      client.close();
    }
  }

  Future<void> _launchProgram(WorkspaceProgram item) async {
    if (item.kind == TargetKind.androidPackage) {
      await OpenFilex.open(
        item.localPath,
        type: 'application/vnd.android.package-archive',
      );
      return;
    }

    setState(() {
      _runningProgram = item;
      _tabIndex = 2;
      _sessionActive = true;
      _sessionLog =
          '=== Асиман Runner Core ===\n'
          'Сделано с помощью Асиман • @sparxie1\n'
          'Процессор: $_cpuModel ($_coresCount ядер)\n'
          'Ускорение ОЗУ/GPU: ${_performanceBoost ? "Включено" : "Стандарт"}\n'
          'Объект: ${item.title} (${item.formattedSize})\n'
          '----------------------------------------\n';
    });

    if (item.kind == TargetKind.armScriptOrElf) {
      try {
        await Process.run('chmod', ['755', item.localPath]);
        final isShell = item.fileName.toLowerCase().endsWith('.sh');
        final proc = isShell
            ? await Process.start('/system/bin/sh', [item.localPath])
            : await Process.start(item.localPath, []);

        proc.stdout.transform(utf8.decoder).listen((data) {
          if (!mounted) return;
          setState(() => _sessionLog += data);
        });
        proc.stderr.transform(utf8.decoder).listen((data) {
          if (!mounted) return;
          setState(() => _sessionLog += '[ERR] $data');
        });

        final code = await proc.exitCode;
        if (!mounted) return;
        setState(() {
          _sessionActive = false;
          _sessionLog += '\n[Выполнение завершено, код: $code]';
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _sessionActive = false;
          _sessionLog += '\n[Ошибка среды]: $e';
        });
      }
      return;
    }

    // Запуск через встроенное ядро Асиман Core (libasiman_core.so / libasiman_exec.so)
    try {
      final result = await _coreChannel.invokeMapMethod<String, dynamic>(
        'executeBinary',
        {
          'binaryPath': item.localPath,
          'optimizeMemory': _performanceBoost,
        },
      );

      if (!mounted) return;
      final ok = result?['started'] == true;
      final details = (result?['message'] ?? '').toString();

      setState(() {
        _sessionActive = false;
        _sessionLog += ok
            ? 'Ядро Асиман Core запущено.\n$details'
            : '$details\n\nПуть библиотек ядра: $_nativeLibPath';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sessionActive = false;
        _sessionLog += 'Ошибка вызова ядра Асиман Core: $e';
      });
    }
  }

  Future<void> _deleteProgram(WorkspaceProgram item) async {
    try {
      final f = File(item.localPath);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    setState(() {
      _programs.removeWhere((e) => e.localPath == item.localPath);
      if (_runningProgram?.localPath == item.localPath) {
        _runningProgram = null;
        _sessionLog = '';
      }
    });
  }

  void _showToast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Асиман Runner', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            Text(
              'Сделано с помощью Асиман • @sparxie1',
              style: TextStyle(fontSize: 11, color: Colors.cyanAccent),
            ),
          ],
        ),
        actions: [
          Row(
            children: [
              const Text('Турбо', style: TextStyle(fontSize: 12)),
              Switch(
                value: _performanceBoost,
                onChanged: (v) => setState(() => _performanceBoost = v),
              ),
            ],
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          _buildAddTab(),
          _buildProgramsTab(),
          _buildWindowTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.add_circle_outline), label: 'Добавить'),
          NavigationDestination(icon: Icon(Icons.apps), label: 'Программы'),
          NavigationDestination(icon: Icon(Icons.desktop_windows), label: 'Окно'),
        ],
      ),
    );
  }

  Widget _buildAddTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(
                  _coreReady ? Icons.check_circle : Icons.memory,
                  color: _coreReady ? Colors.greenAccent : Colors.cyanAccent,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Асиман Core • CPU: $_cpuModel ($_coresCount ядер)\n'
                    'Модуль трансляции: ${_coreReady ? "Подключён" : "Ожидает пакет ядра при сборке"}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Выбрать программу с устройства',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Выбери файл без ограничений по размеру — он добавится в рабочую среду Асиман.',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _selectFromDevice,
                    icon: const Icon(Icons.folder_open),
                    label: const Text('Выбрать файл и запустить'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Скачать программу по прямой ссылке',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Потоковая загрузка напрямую в хранилище Асиман без нагрузки на оперативную память.',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _urlController,
                  decoration: const InputDecoration(
                    labelText: 'Прямая ссылка (https://...)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                if (_isDownloading) ...[
                  LinearProgressIndicator(value: _downloadProgress > 0 ? _downloadProgress : null),
                  const SizedBox(height: 6),
                  Text(
                    _downloadProgress > 0
                        ? 'Загрузка: ${(_downloadProgress * 100).toStringAsFixed(0)}%'
                        : 'Загрузка...',
                  ),
                ] else
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _downloadFromUrl,
                      icon: const Icon(Icons.download),
                      label: const Text('Скачать и запустить'),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        const Center(
          child: Text(
            'Сделано с помощью Асиман • @sparxie1',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _buildProgramsTab() {
    if (_programs.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Список пуст. Добавь или скачай файл на первой вкладке.\n\nСделано с помощью Асиман • @sparxie1',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _programs.length,
      itemBuilder: (context, idx) {
        final item = _programs[idx];
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${_kindBadge(item.kind)} • ${item.formattedSize}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.tonal(
                  onPressed: () => _launchProgram(item),
                  child: const Text('Открыть'),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _deleteProgram(item),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildWindowTab() {
    if (_runningProgram == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Окно среды Асиман пустое. Нажми «Открыть» на любой программе.\n\nСделано с помощью Асиман • @sparxie1',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.blueGrey.shade900,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Асиман Окно: ${_runningProgram!.title}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_sessionActive)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() {
                    _runningProgram = null;
                    _sessionLog = '';
                  }),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black,
                border: Border.all(color: Colors.blueGrey.shade800),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  _sessionLog,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
