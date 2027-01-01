import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import '../../../core/models/file_item.dart';
import '../../../core/services/hash_service.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

/// Text Utilities: word/char/sentence/reading-time counters, case transforms,
/// duplicate/whitespace cleanup, sort, JSON format/validate, Base64, URL encode,
/// SHA-256/MD5/SHA-1 hashes, and cryptographically seeded password generator.
class TextToolsView extends StatefulWidget {
  const TextToolsView({super.key});

  @override
  State<TextToolsView> createState() => _TextToolsViewState();
}

class _TextToolsViewState extends State<TextToolsView> {
  final _inputCtrl = TextEditingController();
  final _filesCtrl = Get.find<FileManagerController>();
  String? _status;
  double _passwordLength = 16;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments;
    if (args is Map && args['file'] is FileItem) {
      _loadFile(args['file'] as FileItem);
    }
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadFile(FileItem item) async {
    final bytes = await _filesCtrl.readFileBytes(item);
    setState(() {
      _inputCtrl.text = utf8.decode(bytes, allowMalformed: true);
      _status = 'Loaded ${item.name}';
    });
  }

  void _apply(String next, String msg) {
    setState(() {
      _inputCtrl.text = next;
      _status = msg;
    });
  }

  String _generatePassword(int len) {
    const chars =
        'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#\$%&*_-';
    final rng = math.Random.secure();
    return List.generate(len, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  @override
  Widget build(BuildContext context) {
    final text = _inputCtrl.text;
    final words = text.trim().isEmpty
        ? 0
        : text.trim().split(RegExp(r'\s+')).length;
    final sentences = text.trim().isEmpty
        ? 0
        : text
            .split(RegExp(r'[.!?]+'))
            .where((s) => s.trim().isNotEmpty)
            .length;
    final readMins = (words / 200).ceil();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Text Utilities'),
        actions: [
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _inputCtrl.text));
              Get.snackbar('Copied', 'Text copied to clipboard.');
            },
          ),
          IconButton(
            tooltip: 'Clear',
            icon: const Icon(Icons.clear_all_rounded),
            onPressed: () => _apply('', 'Cleared'),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
        children: [
          // Stats bar
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              child: Row(
                children: [
                  Expanded(child: _stat('Words', '$words')),
                  Expanded(child: _stat('Chars', '${text.length}')),
                  Expanded(child: _stat('Sentences', '$sentences')),
                  Expanded(child: _stat('Read Time', '${readMins}m')),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _inputCtrl,
            minLines: 6,
            maxLines: 14,
            decoration: const InputDecoration(
              hintText: 'Paste or type text, JSON, or Base64 here...',
              alignLabelWithHint: true,
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (_status != null) ...[
            const SizedBox(height: 8),
            Text(
              _status!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                label: const Text('UPPERCASE'),
                onPressed: () => _apply(text.toUpperCase(), 'Converted to uppercase'),
              ),
              ActionChip(
                label: const Text('lowercase'),
                onPressed: () => _apply(text.toLowerCase(), 'Converted to lowercase'),
              ),
              ActionChip(
                label: const Text('Title Case'),
                onPressed: () {
                  final titled = text
                      .split(' ')
                      .map(
                        (w) => w.isEmpty
                            ? w
                            : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}',
                      )
                      .join(' ');
                  _apply(titled, 'Converted to Title Case');
                },
              ),
              ActionChip(
                label: const Text('Trim Extra Spaces'),
                onPressed: () => _apply(
                  text.replaceAll(RegExp(r'[ \t]+'), ' ').trim(),
                  'Removed extra spaces',
                ),
              ),
              ActionChip(
                label: const Text('Remove Dup Lines'),
                onPressed: () {
                  final unique = text.split('\n').toSet().join('\n');
                  _apply(unique, 'Removed duplicate lines');
                },
              ),
              ActionChip(
                label: const Text('Sort Lines A-Z'),
                onPressed: () {
                  final lines = text.split('\n')..sort();
                  _apply(lines.join('\n'), 'Sorted lines ascending');
                },
              ),
              ActionChip(
                label: const Text('Format JSON'),
                onPressed: () {
                  try {
                    final parsed = jsonDecode(text);
                    _apply(
                      const JsonEncoder.withIndent('  ').convert(parsed),
                      'Valid JSON formatted',
                    );
                  } catch (e) {
                    setState(() => _status = 'Invalid JSON: $e');
                  }
                },
              ),
              ActionChip(
                label: const Text('Base64 Encode'),
                onPressed: () => _apply(
                  base64Encode(utf8.encode(text)),
                  'Encoded to Base64',
                ),
              ),
              ActionChip(
                label: const Text('Base64 Decode'),
                onPressed: () {
                  try {
                    _apply(
                      utf8.decode(base64Decode(text.trim())),
                      'Decoded from Base64',
                    );
                  } catch (e) {
                    setState(() => _status = 'Invalid Base64: $e');
                  }
                },
              ),
              ActionChip(
                label: const Text('URL Encode'),
                onPressed: () => _apply(
                  Uri.encodeComponent(text),
                  'URL encoded',
                ),
              ),
              ActionChip(
                label: const Text('SHA-256'),
                onPressed: () => _apply(
                  HashService.sha256Text(text),
                  'Generated SHA-256 hash',
                ),
              ),
              ActionChip(
                label: const Text('MD5'),
                onPressed: () => _apply(
                  HashService.md5Text(text),
                  'Generated MD5 hash',
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Password Generator (${_passwordLength.round()} chars)',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Slider(
                    value: _passwordLength,
                    min: 8,
                    max: 32,
                    divisions: 24,
                    onChanged: (v) => setState(() => _passwordLength = v),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _apply(
                      _generatePassword(_passwordLength.round()),
                      'Generated secure random password',
                    ),
                    icon: const Icon(Icons.key_rounded, size: 18),
                    label: const Text('Generate Password'),
                  ),
                ],
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value) => Column(
        children: [
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          Text(label, style: const TextStyle(fontSize: 11.5)),
        ],
      );
}
