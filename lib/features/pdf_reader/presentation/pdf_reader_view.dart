import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:printing/printing.dart';
import '../../../app/routes/app_routes.dart';
import '../../../core/models/file_item.dart';
import '../../../core/models/pdf_bookmark.dart';
import '../../../core/processing/pdf_engine.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/services/share_service.dart';
import '../../../core/storage/local_db_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/labeled_tool_button.dart';
import '../../file_manager/controllers/file_manager_controller.dart';
import '../../../core/widgets/marquee_text.dart';

/// High-performance PDF Reader with lazy page rasterization & caching,
/// pinch-to-zoom, vertical/horizontal modes, dark reading mode, bookmarks,
/// reading progress persistence, print & share.
class PdfReaderView extends StatefulWidget {
  const PdfReaderView({super.key});

  @override
  State<PdfReaderView> createState() => _PdfReaderViewState();
}

class _PdfReaderViewState extends State<PdfReaderView> {
  final _db = Get.find<LocalDbService>();
  final _filesCtrl = Get.find<FileManagerController>();

  FileItem? _file;
  Uint8List? _pdfBytes;
  PdfInfo? _info;
  String? _error;
  bool _loading = false;
  bool _darkMode = false;
  bool _horizontalMode = false;
  bool _showThumbnails = false;
  bool _fullscreen = false;

  int _currentPage = 0;
  List<int> _bookmarks = [];
  final Map<int, Uint8List> _pageCache = {};
  final PageController _pageController = PageController();
  bool _rastering = false;
  String? _rasterWarning;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments;
    if (args is Map && args['file'] is FileItem) {
      _loadFileItem(args['file'] as FileItem);
    } else {
      final firstPdf = _filesCtrl.activeFiles.where((f) => f.isPdf).firstOrNull;
      if (firstPdf != null) {
        _loadFileItem(firstPdf);
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadFileItem(FileItem item) async {
    setState(() {
      _loading = true;
      _error = null;
      _rasterWarning = null;
      _file = item;
      _pageCache.clear();
    });
    try {
      final bytes = await _filesCtrl.readFileBytes(item);
      await _openBytes(bytes, item.path, item);
    } catch (e) {
      setState(() {
        _error = 'Failed to open PDF: $e';
        _loading = false;
      });
    }
  }

  Future<void> _pickAndOpenPdf() async {
    final pf = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      dialogTitle: 'Open PDF',
    );
    if (pf == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _pageCache.clear();
    });
    try {
      final bytes = await pf.readAsBytes();
      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: bytes,
        filename: pf.name,
        folder: 'Documents',
      );
      await _openBytes(bytes, saved.path, saved);
    } catch (e) {
      setState(() {
        _error = 'Could not read PDF file: $e';
        _loading = false;
      });
    }
  }

  Future<void> _openBytes(Uint8List bytes, String key, FileItem item) async {
    final info = PdfEngine.inspect(bytes);
    if (info.isEncrypted) {
      setState(() {
        _info = info;
        _pdfBytes = bytes;
        _error =
            'This PDF is password-protected. Full decryption requires a native PDF engine adapter (documented in DEPENDENCY_PLAN.md).';
        _loading = false;
      });
      return;
    }

    final savedState = _db.getPdfState(key);
    final startPage = savedState != null && info.pageCount > 0
        ? savedState.lastPage.clamp(0, info.pageCount - 1)
        : 0;

    setState(() {
      _file = item;
      _pdfBytes = bytes;
      _info = info;
      _currentPage = startPage;
      _darkMode = savedState?.darkMode ?? false;
      _bookmarks = List<int>.from(savedState?.bookmarks ?? const []);
      _loading = false;
    });

    await _rasterizePagesLazily(bytes);
    if (mounted && _pageController.hasClients && startPage > 0) {
      _pageController.jumpToPage(startPage);
    }
  }

  Future<void> _rasterizePagesLazily(Uint8List bytes) async {
    if (_rastering) return;
    _rastering = true;
    try {
      var pageIndex = 0;
      await for (final raster in Printing.raster(bytes, dpi: 120)) {
        if (!mounted || _pdfBytes != bytes) break;
        final png = await raster.toPng();
        setState(() {
          _pageCache[pageIndex] = png;
        });
        pageIndex++;
      }
      if (pageIndex > 0 && mounted) {
        _info = PdfInfo(
          pageCount: pageIndex,
          isEncrypted: _info?.isEncrypted ?? false,
          title: _info?.title,
          author: _info?.author,
          sizeBytes: bytes.length,
        );
        _persistState();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _rasterWarning =
              'Live page rasterization unavailable on this platform ($e). Metadata, bookmarks, print & share remain active.';
        });
      }
    } finally {
      _rastering = false;
    }
  }

  void _persistState() {
    final file = _file;
    if (file == null) return;
    _db.savePdfState(
      PdfState(
        filePath: file.path,
        lastPage: _currentPage,
        totalPages: _info?.pageCount ?? _pageCache.length,
        darkMode: _darkMode,
        bookmarks: _bookmarks,
        updatedAt: DateTime.now(),
      ),
    );
  }

  void _toggleBookmark() {
    setState(() {
      if (_bookmarks.contains(_currentPage)) {
        _bookmarks.remove(_currentPage);
      } else {
        _bookmarks.add(_currentPage);
        _bookmarks.sort();
      }
    });
    _persistState();
  }

  void _goToPage(int index) {
    final total = _totalPages;
    if (total <= 0) return;
    final clamped = index.clamp(0, total - 1);
    setState(() => _currentPage = clamped);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        clamped,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
    _persistState();
  }

  int get _totalPages => _info?.pageCount ?? _pageCache.length;

  @override
  Widget build(BuildContext context) {
    final isBookmarked = _bookmarks.contains(_currentPage);
    final invertFilter = const ColorFilter.matrix(<double>[
      -1, 0, 0, 0, 255,
      0, -1, 0, 0, 255,
      0, 0, -1, 0, 255,
      0, 0, 0, 1, 0,
    ]);

    return Scaffold(
      appBar: _fullscreen
          ? null
          : AppBar(
              title: MarqueeText(
                _file?.name ?? 'PDF Reader',
              ),
              actions: [
                LabeledToolButton(
                  icon: Icons.folder_open_rounded,
                  label: 'Open',
                  onPressed: _pickAndOpenPdf,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                ),
                if (_pdfBytes != null && _error == null) ...[
                  if (_file != null)
                    LabeledToolButton(
                      icon: Icons.edit_document,
                      label: 'Edit',
                      onPressed: () => Get.toNamed(
                        AppRoutes.pdfEditor,
                        arguments: {'file': _file},
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                    ),
                  LabeledToolButton(
                    icon: isBookmarked
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_border_rounded,
                    label: isBookmarked ? 'Saved' : 'Bookmark',
                    isSelected: isBookmarked,
                    onPressed: _toggleBookmark,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  ),
                  LabeledToolButton(
                    icon: _showThumbnails
                        ? Icons.view_carousel_rounded
                        : Icons.view_carousel_outlined,
                    label: 'Pages',
                    isSelected: _showThumbnails,
                    onPressed: () =>
                        setState(() => _showThumbnails = !_showThumbnails),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (action) async {
                      switch (action) {
                        case 'dark':
                          setState(() => _darkMode = !_darkMode);
                          _persistState();
                        case 'orient':
                          setState(() => _horizontalMode = !_horizontalMode);
                        case 'fullscreen':
                          setState(() => _fullscreen = true);
                        case 'bookmarks':
                          _showBookmarksSheet();
                        case 'print':
                          if (_pdfBytes != null) {
                            final allowed =
                                await AdService.confirmAndRunRewarded(
                              context,
                              actionLabel: 'Print PDF',
                            );
                            if (!allowed || !mounted) return;
                            await Printing.layoutPdf(
                              name: _file?.name ?? 'document.pdf',
                              onLayout: (_) async => _pdfBytes!,
                            );
                          }
                        case 'share':
                          if (_file != null) {
                            await ShareService.shareFile(
                              _file!.path,
                              text: _file!.name,
                              context: context,
                            );
                          }
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'dark',
                        child: Text(
                          _darkMode ? 'Light Reading Mode' : 'Dark Reading Mode',
                        ),
                      ),
                      PopupMenuItem(
                        value: 'orient',
                        child: Text(
                          _horizontalMode
                              ? 'Vertical Reading'
                              : 'Horizontal Reading',
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'bookmarks',
                        child: Text('View Bookmarks'),
                      ),
                      const PopupMenuItem(
                        value: 'fullscreen',
                        child: Text('Full-Screen Mode'),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(value: 'print', child: Text('Print PDF')),
                      const PopupMenuItem(value: 'share', child: Text('Share PDF')),
                    ],
                  ),
                ],
              ],
            ),
      body: SafeArea(
        top: _fullscreen,
        bottom: _fullscreen,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _pdfBytes == null
                ? EmptyStateView(
                    icon: Icons.picture_as_pdf_rounded,
                    title: 'No PDF selected',
                    subtitle:
                        'Open any PDF file from your device or workspace to read offline.',
                    actionLabel: 'Open PDF',
                    onAction: _pickAndOpenPdf,
                  )
                : _error != null
                    ? EmptyStateView(
                        icon: Icons.lock_outline_rounded,
                        title: 'Cannot preview PDF',
                        subtitle: _error!,
                        actionLabel: 'Choose Another',
                        onAction: _pickAndOpenPdf,
                      )
                    : GestureDetector(
                        onDoubleTap: _fullscreen
                            ? () => setState(() => _fullscreen = false)
                            : null,
                        child: Column(
                          children: [
                          if (_rasterWarning != null)
                            MaterialBanner(
                              content: Text(
                                _rasterWarning!,
                                style: const TextStyle(fontSize: 12),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      setState(() => _rasterWarning = null),
                                  child: const Text('Dismiss'),
                                ),
                              ],
                            ),
                          // Reading progress bar
                          if (_totalPages > 0)
                            LinearProgressIndicator(
                              value: ((_currentPage + 1) / _totalPages)
                                  .clamp(0.0, 1.0),
                              minHeight: 3,
                            ),
                          Expanded(
                            child: Container(
                              color: _darkMode
                                  ? Colors.black
                                  : Theme.of(context).scaffoldBackgroundColor,
                              child: PageView.builder(
                                controller: _pageController,
                                scrollDirection: _horizontalMode
                                    ? Axis.horizontal
                                    : Axis.vertical,
                                itemCount: _totalPages > 0 ? _totalPages : 1,
                                onPageChanged: (idx) {
                                  setState(() => _currentPage = idx);
                                  _persistState();
                                },
                                itemBuilder: (_, idx) {
                                  final bytes = _pageCache[idx];
                                  if (bytes == null) {
                                    return Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const CircularProgressIndicator(),
                                          const SizedBox(height: 12),
                                          Text('Rendering page ${idx + 1}...'),
                                        ],
                                      ),
                                    );
                                  }
                                  Widget img = Image.memory(
                                    bytes,
                                    fit: BoxFit.contain,
                                  );
                                  if (_darkMode) {
                                    img = ColorFiltered(
                                      colorFilter: invertFilter,
                                      child: img,
                                    );
                                  }
                                  return InteractiveViewer(
                                    minScale: 1.0,
                                    maxScale: 5.0,
                                    child: Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Material(
                                          elevation: 4,
                                          color: Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                          child: img,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          if (_showThumbnails && _pageCache.isNotEmpty)
                            Container(
                              height: 92,
                              color: Theme.of(context).cardTheme.color,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: _totalPages,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 8),
                                itemBuilder: (_, i) {
                                  final thumb = _pageCache[i];
                                  final active = i == _currentPage;
                                  return InkWell(
                                    onTap: () => _goToPage(i),
                                    child: Container(
                                      width: 58,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: active
                                              ? Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                              : Colors.grey.shade400,
                                          width: active ? 2.5 : 1,
                                        ),
                                      ),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (thumb != null)
                                            ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              child: Image.memory(
                                                thumb,
                                                fit: BoxFit.cover,
                                              ),
                                            ),
                                          Positioned(
                                            right: 2,
                                            bottom: 2,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 4,
                                                vertical: 1,
                                              ),
                                              decoration: BoxDecoration(
                                                color: Colors.black54,
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                '${i + 1}',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 9,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          if (!_fullscreen && _totalPages > 0)
                            SafeArea(
                              top: false,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                color: Theme.of(context).cardTheme.color,
                                child: Row(
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.chevron_left_rounded,
                                      ),
                                      onPressed: _currentPage > 0
                                          ? () => _goToPage(_currentPage - 1)
                                          : null,
                                    ),
                                    Text(
                                      'Page ${_currentPage + 1} / $_totalPages',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    if (_totalPages > 1)
                                      Expanded(
                                        child: Slider(
                                          value: _currentPage.toDouble().clamp(
                                                0,
                                                (_totalPages - 1).toDouble(),
                                              ),
                                          min: 0,
                                          max: (_totalPages - 1).toDouble(),
                                          divisions: _totalPages - 1,
                                          onChanged: (v) =>
                                              _goToPage(v.round()),
                                        ),
                                      )
                                    else
                                      const Spacer(),
                                    Text(
                                      Formatters.fileSize(
                                        _info?.sizeBytes ?? 0,
                                      ),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.chevron_right_rounded,
                                      ),
                                      onPressed: _currentPage < _totalPages - 1
                                          ? () => _goToPage(_currentPage + 1)
                                          : null,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
      ),
      floatingActionButton: _fullscreen
          ? FloatingActionButton.small(
              onPressed: () => setState(() => _fullscreen = false),
              child: const Icon(Icons.fullscreen_exit_rounded),
            )
          : (_pdfBytes != null && _error == null && _file != null)
              ? FloatingActionButton.extended(
                  onPressed: () => Get.toNamed(
                    AppRoutes.pdfEditor,
                    arguments: {'file': _file},
                  ),
                  icon: const Icon(Icons.edit_document),
                  label: const Text('Edit PDF'),
                )
              : null,
    );
  }

  void _showBookmarksSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: _bookmarks.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(28),
                child: Text('No bookmarks yet. Tap the bookmark icon on any page.'),
              )
            : ListView(
                shrinkWrap: true,
                children: _bookmarks
                    .map(
                      (p) => ListTile(
                        leading: const Icon(Icons.bookmark_rounded),
                        title: Text('Page ${p + 1}'),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () {
                            setState(() => _bookmarks.remove(p));
                            _persistState();
                            Navigator.pop(ctx);
                          },
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          _goToPage(p);
                        },
                      ),
                    )
                    .toList(),
              ),
      ),
    );
  }
}
