import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/file_item.dart';
import '../models/note_item.dart';
import '../models/pdf_bookmark.dart';
import '../models/qr_history_item.dart';

/// Offline-first local persistence service using Hive CE boxes (JSON records)
/// and SharedPreferences for lightweight user preferences.
class LocalDbService {
  static const String _filesBoxName = 'files_meta';
  static const String _pdfStateBoxName = 'pdf_state';
  static const String _qrHistoryBoxName = 'qr_history';
  static const String _notesBoxName = 'notes';

  late final SharedPreferences prefs;
  late final Box<String> _filesBox;
  late final Box<String> _pdfStateBox;
  late final Box<String> _qrHistoryBox;
  late final Box<String> _notesBox;

  bool _initialized = false;
  bool get isInitialized => _initialized;

  Future<void> init({String? customDirectoryPath}) async {
    if (_initialized) return;
    prefs = await SharedPreferences.getInstance();

    if (!kIsWeb) {
      String dirPath;
      if (customDirectoryPath != null) {
        dirPath = customDirectoryPath;
      } else {
        final appDir = await getApplicationSupportDirectory();
        dirPath = p.join(appDir.path, 'office360_hive');
      }
      Hive.init(dirPath);
    }

    _filesBox = await Hive.openBox<String>(_filesBoxName);
    _pdfStateBox = await Hive.openBox<String>(_pdfStateBoxName);
    _qrHistoryBox = await Hive.openBox<String>(_qrHistoryBoxName);
    _notesBox = await Hive.openBox<String>(_notesBoxName);
    _initialized = true;
  }

  // --- Files ---
  List<FileItem> getAllFiles() {
    final result = <FileItem>[];
    for (final raw in _filesBox.values) {
      try {
        result.add(FileItem.fromMap(jsonDecode(raw) as Map<String, dynamic>));
      } catch (_) {
        // Ignore corrupted individual record rather than crashing startup.
      }
    }
    return result;
  }

  Future<void> upsertFile(FileItem item) async {
    await _filesBox.put(item.id, jsonEncode(item.toMap()));
  }

  Future<void> deleteFileRecord(String id) async {
    await _filesBox.delete(id);
  }

  // --- PDF State ---
  PdfState? getPdfState(String filePath) {
    final raw = _pdfStateBox.get(filePath);
    if (raw == null) return null;
    try {
      return PdfState.fromMap(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> savePdfState(PdfState state) async {
    await _pdfStateBox.put(state.filePath, jsonEncode(state.toMap()));
  }

  // --- QR History ---
  List<QrHistoryItem> getQrHistory() {
    final items = <QrHistoryItem>[];
    for (final raw in _qrHistoryBox.values) {
      try {
        items.add(
          QrHistoryItem.fromMap(jsonDecode(raw) as Map<String, dynamic>),
        );
      } catch (_) {}
    }
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  Future<void> addQrHistory(QrHistoryItem item) async {
    await _qrHistoryBox.put(item.id, jsonEncode(item.toMap()));
  }

  Future<void> deleteQrHistory(String id) async {
    await _qrHistoryBox.delete(id);
  }

  Future<void> clearQrHistory() async {
    await _qrHistoryBox.clear();
  }

  // --- Notes ---
  List<NoteItem> getAllNotes() {
    final items = <NoteItem>[];
    for (final raw in _notesBox.values) {
      try {
        items.add(NoteItem.fromMap(jsonDecode(raw) as Map<String, dynamic>));
      } catch (_) {}
    }
    items.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return items;
  }

  Future<void> upsertNote(NoteItem note) async {
    await _notesBox.put(note.id, jsonEncode(note.toMap()));
  }

  Future<void> deleteNote(String id) async {
    await _notesBox.delete(id);
  }

  Future<void> close() async {
    if (!_initialized) return;
    await _filesBox.close();
    await _pdfStateBox.close();
    await _qrHistoryBox.close();
    await _notesBox.close();
    _initialized = false;
  }
}
