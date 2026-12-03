import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.isDeveloper});

  final bool isDeveloper;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String _url = '';
  String _token = '';
  List<RemoteFile> _files = [];
  bool _loading = false;
  String? _error;
  bool _busy = false;
  double? _progress;
  String _busyText = '';

  FileApi get _api => FileApi(_url, _token);

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final s = await Settings.load();
    if (!mounted) return;
    setState(() {
      _url = s.url;
      _token = s.token;
    });
    if (_url.isNotEmpty) _refresh();
  }

  Future<void> _refresh() async {
    if (_url.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final files = await _api.list();
      if (!mounted) return;
      setState(() {
        _files = files;
      });
    } catch (e) {
      if (!mounted) return;
      if (_files.isEmpty) {
        setState(() => _error = _msg(e));
      } else {
        _snack(_msg(e));
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _upload() async {
    final result = await FilePicker.platform.pickFiles();
    if (result == null || result.files.isEmpty) return;
    final picked = result.files.single;
    final path = picked.path;
    if (path == null) {
      _snack('تعذّر قراءة الملف');
      return;
    }
    setState(() {
      _busy = true;
      _progress = 0;
      _busyText = 'جارٍ رفع ${picked.name}';
    });
    try {
      await _api.upload(File(path), picked.name, onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      _snack('تم رفع الملف بنجاح ✅');
      await _refresh();
    } catch (e) {
      _snack(_msg(e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _download(RemoteFile f) async {
    setState(() {
      _busy = true;
      _progress = null;
      _busyText = 'جارٍ تنزيل ${f.name}';
    });
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = await _api.download(f.name, dir);
      _snack('تم حفظ الملف ✅');
      await OpenFilex.open(file.path);
    } catch (e) {
      _snack(_msg(e));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openSettings() async {
    final urlCtrl = TextEditingController(text: _url);
    final tokenCtrl = TextEditingController(text: _token);
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إعدادات الخادم'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'رابط الخادم',
                hintText: 'https://example.com',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: tokenCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'الرمز السري'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (save == true) {
      await Settings.save(urlCtrl.text, tokenCtrl.text);
      if (!mounted) return;
      setState(() {
        _url = urlCtrl.text.trim();
        _token = tokenCtrl.text.trim();
      });
      _refresh();
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isDeveloper ? 'ملفاتي - المطور' : 'ملفاتي'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _loading || _url.isEmpty ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'الإعدادات',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      floatingActionButton: widget.isDeveloper && _url.isNotEmpty && !_busy
          ? FloatingActionButton.extended(
              onPressed: _upload,
              icon: const Icon(Icons.upload_file),
              label: const Text('رفع ملف'),
            )
          : null,
      body: Column(
        children: [
          if (_busy) _ProgressBar(text: _busyText, value: _progress),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_url.isEmpty) {
      return _Message(
        icon: Icons.dns_outlined,
        text: 'أضف رابط الخادم للبدء',
        buttonLabel: 'إعداد الخادم',
        onPressed: _openSettings,
      );
    }
    if (_loading && _files.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_files.isEmpty) {
      return _Message(
        icon: _error == null ? Icons.folder_open_outlined : Icons.cloud_off_outlined,
        text: _error ?? 'لا توجد ملفات بعد',
        buttonLabel: 'تحديث',
        onPressed: _refresh,
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
        itemCount: _files.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final f = _files[i];
          return Card(
            child: ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.insert_drive_file_outlined),
              ),
              title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${_formatSize(f.size)} • ${_formatDate(f.modified)}'),
              trailing: IconButton(
                tooltip: 'تنزيل',
                icon: const Icon(Icons.download_outlined),
                onPressed: _busy ? null : () => _download(f),
              ),
              onTap: _busy ? null : () => _download(f),
            ),
          );
        },
      ),
    );
  }
}

String _msg(Object e) => e is ApiException ? e.message : 'حدث خطأ غير متوقع';

String _formatSize(int bytes) {
  if (bytes < 1024) return '$bytes بايت';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} كيلوبايت';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} ميغابايت';
  }
  return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} غيغابايت';
}

String _formatDate(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}/${two(d.month)}/${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.text, this.value});

  final String text;
  final double? value;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: value),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.text,
    this.buttonLabel,
    this.onPressed,
  });

  final IconData icon;
  final String text;
  final String? buttonLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center),
            if (buttonLabel != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onPressed, child: Text(buttonLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
