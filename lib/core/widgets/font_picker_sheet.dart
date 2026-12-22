import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../constants/office_fonts.dart';
import '../services/custom_font_service.dart';
import '../utils/formatters.dart';

/// Searchable, categorized font picker bottom sheet displaying live typography
/// previews for every bundled offline Office360 font, plus `.ttf` / `.otf`
/// custom font import and management.
class FontPickerSheet extends StatefulWidget {
  final String selectedFont;
  final String title;
  final List<OfficeFontSpec>? fonts;
  final bool autoSelectOnImport;

  const FontPickerSheet({
    super.key,
    required this.selectedFont,
    this.title = 'Choose Font',
    this.fonts,
    this.autoSelectOnImport = true,
  });

  static Future<String?> show(
    BuildContext context, {
    required String selectedFont,
    String title = 'Choose Font',
    List<OfficeFontSpec>? fonts,
    bool autoSelectOnImport = true,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.80,
        child: FontPickerSheet(
          selectedFont: selectedFont,
          title: title,
          fonts: fonts,
          autoSelectOnImport: autoSelectOnImport,
        ),
      ),
    );
  }

  @override
  State<FontPickerSheet> createState() => _FontPickerSheetState();
}

class _FontPickerSheetState extends State<FontPickerSheet> {
  String _query = '';
  OfficeFontCategory? _category;
  bool _importing = false;

  CustomFontService? get _customFontService =>
      Get.isRegistered<CustomFontService>()
          ? Get.find<CustomFontService>()
          : null;

  Future<void> _importFont() async {
    final service = _customFontService;
    if (service == null) {
      Get.snackbar('Unavailable', 'Font storage service is not initialized.');
      return;
    }
    setState(() => _importing = true);
    try {
      // Use FileType.any because some Android OEM file managers hide .ttf/.otf
      // under custom MIME filters; bytes & extension are validated strictly below.
      final picked = await FilePicker.pickFile(
        type: FileType.any,
        dialogTitle: 'Import Font (.ttf or .otf)',
      );
      if (picked == null || !mounted) return;

      final bytes = await picked.readAsBytes();
      final suggested = CustomFontService.cleanDisplayName(picked.name);
      final nameCtrl = TextEditingController(text: suggested);

      if (!mounted) {
        nameCtrl.dispose();
        return;
      }

      final confirmedName = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Import Custom Font'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'File: ${picked.name} (${Formatters.fileSize(bytes.length)})',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Font Display Name',
                  hintText: 'e.g. My Brand Font',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(
                nameCtrl.text.trim().isEmpty ? suggested : nameCtrl.text.trim(),
              ),
              child: const Text('Import'),
            ),
          ],
        ),
      );
      nameCtrl.dispose();
      if (confirmedName == null || !mounted) return;

      final rec = await service.importFontBytes(
        bytes: bytes,
        originalFileName: picked.name,
        displayName: confirmedName,
      );

      if (!mounted) return;
      Get.snackbar(
        'Font Imported',
        '"${rec.label}" is now ready for Word, Excel, Signatures & PDF export.',
      );

      if (widget.autoSelectOnImport) {
        Navigator.of(context).pop(rec.label);
      } else {
        setState(() => _category = OfficeFontCategory.custom);
      }
    } catch (e) {
      Get.snackbar('Import Failed', e.toString().replaceFirst('FormatException: ', ''));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _confirmDelete(OfficeFontSpec spec) async {
    final service = _customFontService;
    final id = spec.customId;
    if (service == null || id == null) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Imported Font?'),
        content: Text(
          'Delete "${spec.label}" from local storage? Existing documents using it will fall back to the default font.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await service.deleteFont(id);
      if (mounted) {
        setState(() {});
        Get.snackbar('Font Removed', 'Deleted "${spec.label}".');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final service = _customFontService;

    Widget buildBody() {
      final source = widget.fonts ?? OfficeFonts.all;
      final q = _query.trim().toLowerCase();
      final filtered = source.where((f) {
        if (_category != null && f.category != _category) return false;
        if (q.isEmpty) return true;
        return f.label.toLowerCase().contains(q) ||
            f.category.label.toLowerCase().contains(q);
      }).toList();

      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      Text(
                        '${source.length} offline fonts • ${OfficeFonts.customFonts.length} imported',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: _importing ? null : _importFont,
                  icon: _importing
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload_file_rounded, size: 17),
                  label: const Text('Import'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Search fonts or import your own .ttf / .otf...',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () => setState(() => _query = ''),
                      )
                    : null,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          if (widget.fonts == null) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  FilterChip(
                    label: Text('All (${source.length})'),
                    selected: _category == null,
                    onSelected: (_) => setState(() => _category = null),
                  ),
                  const SizedBox(width: 8),
                  ...OfficeFontCategory.values.map((cat) {
                    final count = source.where((f) => f.category == cat).length;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text('${cat.label} ($count)'),
                        selected: _category == cat,
                        onSelected: (sel) =>
                            setState(() => _category = sel ? cat : null),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          const Divider(height: 1),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _category == OfficeFontCategory.custom
                                ? Icons.font_download_outlined
                                : Icons.search_off_rounded,
                            size: 40,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _category == OfficeFontCategory.custom &&
                                    _query.trim().isEmpty
                                ? 'No custom fonts imported yet'
                                : 'No fonts match "$_query"',
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: _importing ? null : _importFont,
                            icon: const Icon(Icons.upload_file_rounded, size: 18),
                            label: const Text('Import .ttf / .otf Font'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (ctx, i) {
                      final spec = filtered[i];
                      final isSelected = spec.label.toLowerCase() ==
                          widget.selectedFont.toLowerCase();
                      return Material(
                        color: isSelected
                            ? scheme.primaryContainer.withValues(alpha: 0.65)
                            : Theme.of(ctx).cardTheme.color,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => Navigator.of(ctx).pop(spec.label),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isSelected
                                    ? scheme.primary
                                    : scheme.outlineVariant
                                        .withValues(alpha: 0.6),
                                width: isSelected ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              spec.label,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: isSelected
                                                    ? scheme.primary
                                                    : scheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: spec.isCustom
                                                  ? scheme.primary
                                                      .withValues(alpha: 0.14)
                                                  : scheme
                                                      .surfaceContainerHighest,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              spec.category.label.toUpperCase(),
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: 0.4,
                                                color: spec.isCustom
                                                    ? scheme.primary
                                                    : scheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        spec.sampleText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: spec.flutterFamily,
                                          fontSize: 20,
                                          height: 1.2,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (spec.isCustom)
                                  IconButton(
                                    tooltip: 'Delete font',
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 20,
                                      color: scheme.error,
                                    ),
                                    onPressed: () => _confirmDelete(spec),
                                  ),
                                if (isSelected)
                                  Icon(
                                    Icons.check_circle_rounded,
                                    color: scheme.primary,
                                    size: 22,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      );
    }

    if (service != null) {
      return Obx(() {
        // Subscribe reactively to custom font additions/deletions.
        service.records.length;
        return buildBody();
      });
    }
    return buildBody();
  }
}
