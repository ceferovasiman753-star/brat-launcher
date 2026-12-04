import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  runApp(const AsimanApp());
}

enum RuntimeEngine {
  nativeArmBin,   // ARM64 / Linux shell / бинарники -> прямой запуск встроенным движком
  androidPackage, // .apk -> системная установка на любой Android
  x86Container,   // .exe / .msi / .AppImage / .dmg -> контейнер с проверкой библиотек
}

class StoredProgram {
  final String name;
  final String fileName;
  final String path;
  final int sizeBytes;
  final RuntimeEngine engine;

  StoredProgram({
    required this.name,
    required this.fileName,
    required this.path,
    required this.sizeBytes,
    required this.engine,
  });

  String get sizeLabel {
    final mb = sizeBytes / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} МБ';
    return '${(sizeBytes / 1024).toStringAsFixed(0)} КБ';
  }
}

class AsimanApp extends StatelessWidget {
  const AsimanApp({super.key});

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
      home: const UnifiedScreen(),
    );
  }
}

class UnifiedScreen extends StatefulWidget {
  const UnifiedScreen({super.key});

  @override
  State<UnifiedScreen> createState() => _UnifiedScreenState();
}

class _UnifiedScreenState extends State<UnifiedScreen> {
  int _tab = 0;
  bool _isFlagship = false;
  bool _downloading = false;
  double _progress = 0.0;

  String _cpuArch = 'arm64-v8a';
  int _cpuCores = 8;

  final TextEditingController _urlCtrl = TextEditingController();
  final List<StoredProgram> _library = [];

  StoredProgram? _activeProgram;
  String _consoleLog = '';
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _detectHardware();
    _reloadVault();
  }

  Future<void> _detectHardware() async {
    try {
      final cores = Platform.numberOfProcessors;
      final uname = await Process.run('uname', ['-m']);
      final arch = uname.stdout.toString().trim();
      int memTotalMb = 0;
      final memFile = File('/proc/meminfo');
      if (await memFile.exists()) {
        final lines = await memFile.readAsLines();
        for (final line in lines) {
          if (line.startsWith('MemTotal:')) {
            final parts = line.split(RegExp(r'\s+'));
            if (parts.length >= 2) {
              final kb = int.tryParse(parts[1]) ?? 0;
              memTotalMb = kb ~/ 1024;
            }
            break;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _cpuCores = cores;
        if (arch.isNotEmpty) _cpuArch = arch;
        if (memTotalMb >= 7000) {
          _isFlagship = true;
        }
      });
    } catch (_) {}
  }

  Future<Directory> _vaultDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/asiman_vault');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  RuntimeEngine _classify(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.apk')) return RuntimeEngine.androidPackage;
    if (lower.endsWith('.sh') || lower.endsWith('.bin') || lower.endsWith('.arm64')) {
      return RuntimeEngine.nativeArmBin;
    }
    return RuntimeEngine.x86Container;
  }

  String _engineTitle(RuntimeEngine e) {
    switch (e) {
      case RuntimeEngine.nativeArmBin:
        return 'Встроенный ARM-рантайм';
      case RuntimeEngine.androidPackage:
        return 'Android-пакет';
      case RuntimeEngine.x86Container:
        return 'ПК-контейнер (.exe/.dmg)';
    }
  }

  Future<void> _reloadVault() async {
    try {
      final dir = await _vaultDir();
      final files = dir.listSync().whereType<File>().toList();
      final items = <StoredProgram>[];
      for (final f in files) {
        final name = f.uri.pathSegments.last;
        final len = await f.length();
        items.add(
          StoredProgram(
            name: name,
            fileName: name,
            path: f.path,
            sizeBytes: len,
            engine: _classify(name),
          ),
        );
      }
      if (mounted) {
        setState(() {
          _library
            ..clear()
            ..addAll(items);
        });
      }
    } catch (_) {}
  }

  Future<void> _pickLocalFile() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.any);
    if (res == null || res.files.isEmpty) return;

    final picked = res.files.first;
    if (picked.path == null) return;

    if (picked.size > 250 * 1024 * 1024 && !_isFlagship) {
      _msg('Файл > 250 МБ заблокирован в режиме Бюджетник. Переключи на Флагман.');
      return;
    }

    final dir = await _vaultDir();
    final dest = '${dir.path}/${picked.name}';
    await File(picked.path!).copy(dest);

    final prog = StoredProgram(
      name: picked.name,
      fileName: picked.name,
      path: dest,
      sizeBytes: picked.size,
      engine: _classify(picked.name),
    );

    setState(() {
      _library.removeWhere((e) => e.fileName == prog.fileName);
      _library.insert(0, prog);
    });

    await _runProgram(prog);
  }

  Future<void> _downloadByUrl() async {
    final raw = _urlCtrl.text.trim();
    if (raw.isEmpty) {
      _msg('Вставь прямую ссылку на файл');
      return;
    }

    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme) {
      _msg('Ссылка должна начинаться с https://');
      return;
    }

    setState(() {
      _downloading = true;
      _progress = 0.0;
    });

    final client = http.Client();
    IOSink? sink;
    try {
      final req = http.Request('GET', uri);
      final resp = await client.send(req);

      if (resp.statusCode != 200) {
        throw Exception('Сервер вернул код ${resp.statusCode}');
      }

      final total = resp.contentLength ?? 0;
      if (total > 250 * 1024 * 1024 && !_isFlagship) {
        throw Exception('Файл > 250 МБ — запрещён в режиме Бюджетник');
      }

      final fileName = (uri.pathSegments.isNotEmpty && uri.pathSegments.last.isNotEmpty)
          ? uri.pathSegments.last
          : 'program_${DateTime.now().millisecondsSinceEpoch}.bin';

      final dir = await _vaultDir();
      final outFile = File('${dir.path}/$fileName');
      sink = outFile.openWrite();

      int received = 0;
      await for (final chunk in resp.stream) {
        received += chunk.length;
        if (received > 250 * 1024 * 1024 && !_isFlagship) {
          await sink.close();
          if (await outFile.exists()) await outFile.delete();
          throw Exception('Превышен лимит 250 МБ для бюджетного телефона');
        }
        sink.add(chunk);
        if (total > 0 && mounted) {
          setState(() => _progress = received / total);
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      final prog = StoredProgram(
        name: fileName,
        fileName: fileName,
        path: outFile.path,
        sizeBytes: received,
        engine: _classify(fileName),
      );

      setState(() {
        _downloading = false;
        _urlCtrl.clear();
        _library.removeWhere((e) => e.fileName == prog.fileName);
        _library.insert(0, prog);
      });

      await _runProgram(prog);
    } catch (e) {
      await sink?.close();
      if (mounted) {
        setState(() => _downloading = false);
        _msg('Ошибка загрузки: $e');
      }
    } finally {
      client.close();
    }
  }

  Future<void> _runProgram(StoredProgram prog) async {
    if (prog.engine == RuntimeEngine.androidPackage) {
      final res = await OpenFilex.open(
        prog.path,
        type: 'application/vnd.android.package-archive',
      );
      if (res.type != ResultType.done) {
        _msg('Ошибка открытия пакета: ${res.message}');
      }
      return;
    }

    setState(() {
      _activeProgram = prog;
      _tab = 2;
      _running = true;
      _consoleLog =
          '=== Асиман Runtime Engine ===\n'
          'Архитектура CPU: $_cpuArch (ядер: $_cpuCores)\n'
          'Режим устройства: ${_isFlagship ? "Флагман" : "Бюджетник (оптимизировано)"}\n'
          'Файл: ${prog.name} (${prog.sizeLabel})\n'
          '----------------------------------------\n';
    });

    if (prog.engine == RuntimeEngine.nativeArmBin) {
      try {
        await Process.run('chmod', ['755', prog.path]);
        final isShell = prog.fileName.toLowerCase().endsWith('.sh');
        final proc = isShell
            ? await Process.start('/system/bin/sh', [prog.path])
            : await Process.start(prog.path, []);

        proc.stdout.transform(utf8.decoder).listen((chunk) {
          if (!mounted) return;
          setState(() => _consoleLog += chunk);
        });
        proc.stderr.transform(utf8.decoder).listen((chunk) {
          if (!mounted) return;
          setState(() => _consoleLog += '[ERR] $chunk');
        });

        final exitCode = await proc.exitCode;
        if (!mounted) return;
        setState(() {
          _running = false;
          _consoleLog += '\n[Процесс завершён, код: $exitCode]';
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _running = false;
          _consoleLog += '\n[Ошибка запуска]: $e';
        });
      }
      return;
    }

    try {
      final file = File(prog.path);
      final raf = await file.open();
      final header = await raf.read(4);
      await raf.close();

      final isPe = header.length >= 2 && header[0] == 0x4D && header[1] == 0x5A;
      final isElf = header.length >= 4 &&
          header[0] == 0x7F &&
          header[1] == 0x45 &&
          header[2] == 0x4C &&
          header[3] == 0x46;

      String formatInfo = 'Неизвестный контейнер';
      if (isPe) formatInfo = 'Windows PE Executable (MZ / x86-x64)';
      if (isElf) formatInfo = 'Linux ELF Binary';

      if (!mounted) return;
      setState(() {
        _running = false;
        _consoleLog +=
            'Определён формат: $formatInfo\n\n'
            'Статус среды:\n'
            '• Файл сохранён во внутреннем хранилище приложения.\n'
            '• Встроенный транслятор x86_64 -> $_cpuArch (Wine/Box64 core) не подключён в лёгкой сборке.\n'
            '• Для полноценного запуска графических Windows-программ внутри одного APK требуется подключить нативные библиотеки box64 + wine в папку android/app/src/main/jniLibs/arm64-v8a/.\n\n'
            'Сделано с помощью Асиман • @sparxie1';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _consoleLog += 'Ошибка чтения файла: $e';
      });
    }
  }

  Future<void> _removeProgram(StoredProgram prog) async {
    try {
      final f = File(prog.path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    setState(() {
      _library.removeWhere((e) => e.path == prog.path);
      if (_activeProgram?.path == prog.path) {
        _activeProgram = null;
        _consoleLog = '';
      }
    });
  }

  void _msg(String text) {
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
        index: _tab,
        children: [
          _buildSelectTab(),
          _buildLibraryTab(),
          _buildWindowTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.add_box_outlined), label: 'Выбрать / Скачать'),
          NavigationDestination(icon: Icon(Icons.folder_special_outlined), label: 'Программы'),
          NavigationDestination(icon: Icon(Icons.desktop_windows_outlined), label: 'Окно'),
        ],
      ),
    );
  }

  Widget _buildSelectTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.memory, color: Colors.cyanAccent),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Устройство: $_cpuArch • Ядер: $_cpuCores\nРежим: ${_isFlagship ? "Флагман (без лимита)" : "Бюджетник (оптимизация ОЗУ)"}',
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
                  'Выбрать файл с телефона',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Выбери любой файл с устройства — добавится в библиотеку и откроется в окне.',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _pickLocalFile,
                    icon: const Icon(Icons.file_open),
                    label: const Text('Выбрать файл и открыть'),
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
                  'Скачать файл по ссылке',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Потоковая загрузка напрямую в хранилище приложения без нагрузки на ОЗУ.',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _urlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Прямая ссылка (https://...)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                if (_downloading) ...[
                  LinearProgressIndicator(value: _progress > 0 ? _progress : null),
                  const SizedBox(height: 6),
                  Text(
                    _progress > 0
                        ? 'Загрузка: ${(_progress * 100).toStringAsFixed(0)}%'
                        : 'Загрузка...',
                  ),
                ] else
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _downloadByUrl,
                      icon: const Icon(Icons.download),
                      label: const Text('Скачать и открыть'),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        const Center(
          child: Text(
            'Сделано с помощью Асиман • Telegram: @sparxie1',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _buildLibraryTab() {
    if (_library.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Пока пусто. Выбери или скачай файл на первой вкладке.\n\nСделано с помощью Асиман • @sparxie1',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _library.length,
      itemBuilder: (context, i) {
        final item = _library[i];
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${_engineTitle(item.engine)} • ${item.sizeLabel}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.tonal(
                  onPressed: () => _runProgram(item),
                  child: const Text('Открыть'),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _removeProgram(item),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildWindowTab() {
    if (_activeProgram == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Окно пустое. Нажми «Открыть» на любой программе во вкладке «Программы».\n\nСделано с помощью Асиман • @sparxie1',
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
                    'Окно: ${_activeProgram!.name}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_running)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() {
                    _activeProgram = null;
                    _consoleLog = '';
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
                  _consoleLog,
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
