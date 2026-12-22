import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../app/routes/app_routes.dart';
import '../../app/themes/app_colors.dart';

/// Prominent color-highlighted flagship trio for Word (Blue), Excel (Green),
/// and PDF (Red) displayed on the Home Dashboard and Tools Hub.
class SuiteHighlightStrip extends StatelessWidget {
  final String heading;
  const SuiteHighlightStrip({
    super.key,
    this.heading = 'Core Suite',
  });

  @override
  Widget build(BuildContext context) {
    final cards = [
      _SuiteCardData(
        title: 'Word',
        subtitle: 'Docs, Fonts & DOCX',
        badge: 'DOCX',
        icon: Icons.description_rounded,
        startColor: const Color(0xFF2563EB),
        endColor: const Color(0xFF1D4ED8),
        onTap: () => Get.toNamed(AppRoutes.wordEditor),
      ),
      _SuiteCardData(
        title: 'Excel',
        subtitle: 'Sheets & Formulas',
        badge: 'XLSX',
        icon: Icons.table_chart_rounded,
        startColor: const Color(0xFF16A34A),
        endColor: const Color(0xFF15803D),
        onTap: () => Get.toNamed(AppRoutes.spreadsheetEditor),
      ),
      _SuiteCardData(
        title: 'PDF',
        subtitle: 'Read, Edit & Merge',
        badge: 'PDF',
        icon: Icons.picture_as_pdf_rounded,
        startColor: const Color(0xFFDC2626),
        endColor: const Color(0xFFB91C1C),
        onTap: () => _showPdfQuickSheet(context),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              heading,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'WORD • EXCEL • PDF',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              Expanded(child: _SuiteHeroCard(data: cards[i])),
              if (i < cards.length - 1) const SizedBox(width: 10),
            ],
          ],
        ),
      ],
    );
  }

  static Future<void> _showPdfQuickSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.pdfRed,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.picture_as_pdf_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PDF Studio',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Choose a PDF action',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _PdfOptionTile(
                icon: Icons.menu_book_rounded,
                title: 'PDF Reader',
                subtitle: 'Zoom, bookmarks, search & dark mode',
                onTap: () {
                  Navigator.pop(ctx);
                  Get.toNamed(AppRoutes.pdfReader);
                },
              ),
              _PdfOptionTile(
                icon: Icons.edit_document,
                title: 'PDF Editor',
                subtitle: 'Reorder, delete, blank page, stamp & rotate',
                onTap: () {
                  Navigator.pop(ctx);
                  Get.toNamed(AppRoutes.pdfEditor);
                },
              ),
              _PdfOptionTile(
                icon: Icons.call_merge_rounded,
                title: 'PDF Toolbox',
                subtitle: 'Merge, split, compress, watermark & Image→PDF',
                onTap: () {
                  Navigator.pop(ctx);
                  Get.toNamed(AppRoutes.pdfTools, arguments: {'tab': 0});
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuiteCardData {
  final String title;
  final String subtitle;
  final String badge;
  final IconData icon;
  final Color startColor;
  final Color endColor;
  final VoidCallback onTap;

  const _SuiteCardData({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.icon,
    required this.startColor,
    required this.endColor,
    required this.onTap,
  });
}

class _SuiteHeroCard extends StatelessWidget {
  final _SuiteCardData data;
  const _SuiteHeroCard({required this.data});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [data.startColor, data.endColor],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: data.startColor.withValues(alpha: 0.30),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: data.onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(data.icon, color: Colors.white, size: 19),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        data.badge,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  data.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  data.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.92),
                    fontSize: 10.5,
                    height: 1.15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PdfOptionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _PdfOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: AppColors.pdfRed.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(icon, color: AppColors.pdfRed, size: 20),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}
