import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../app/routes/app_routes.dart';
import '../../app/themes/app_colors.dart';
import '../../features/file_manager/controllers/file_manager_controller.dart';

/// Quick-action menu opened by the center Create navigation button.
class CreateActionSheet extends StatelessWidget {
  const CreateActionSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const CreateActionSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final coreActions = <_CreateOption>[
      _CreateOption(
        icon: Icons.description_rounded,
        title: 'Word',
        subtitle: 'DOCX & Fonts',
        color: AppColors.wordBlue,
        badge: 'DOCX',
        onTap: () => Get.toNamed(AppRoutes.wordEditor),
      ),
      _CreateOption(
        icon: Icons.table_chart_rounded,
        title: 'Excel',
        subtitle: 'Sheets & Formulas',
        color: AppColors.excelGreen,
        badge: 'XLSX',
        onTap: () => Get.toNamed(AppRoutes.spreadsheetEditor),
      ),
      _CreateOption(
        icon: Icons.picture_as_pdf_rounded,
        title: 'PDF',
        subtitle: 'Edit & Merge',
        color: AppColors.pdfRed,
        badge: 'PDF',
        onTap: () => Get.toNamed(AppRoutes.pdfTools, arguments: {'tab': 0}),
      ),
    ];

    final actions = <_CreateOption>[
      _CreateOption(
        icon: Icons.document_scanner_rounded,
        title: 'Scan Document',
        subtitle: 'Crop, enhance & save PDF',
        color: AppColors.primaryIndigo,
        onTap: () => Get.toNamed(AppRoutes.documentScanner),
      ),
      _CreateOption(
        icon: Icons.edit_document,
        title: 'PDF Editor',
        subtitle: 'Reorder, stamp & rotate',
        color: AppColors.pdfRed,
        onTap: () => Get.toNamed(AppRoutes.pdfEditor),
      ),
      _CreateOption(
        icon: Icons.draw_rounded,
        title: 'E-Signature',
        subtitle: 'Draw, type or clean PNG',
        color: AppColors.pdfRed,
        onTap: () => Get.toNamed(AppRoutes.signature),
      ),
      _CreateOption(
        icon: Icons.swap_horiz_rounded,
        title: 'Convert Files',
        subtitle: 'DOCX, XLSX, CSV & PDF',
        color: AppColors.presentationOrange,
        onTap: () => Get.toNamed(AppRoutes.fileConverter),
      ),
      _CreateOption(
        icon: Icons.add_photo_alternate_rounded,
        title: 'Images to PDF',
        subtitle: 'Convert photos into PDF',
        color: AppColors.pdfRed,
        onTap: () => Get.toNamed(AppRoutes.pdfTools, arguments: {'tab': 3}),
      ),
      _CreateOption(
        icon: Icons.sticky_note_2_rounded,
        title: 'New Note',
        subtitle: 'Offline note & PDF export',
        color: AppColors.notesTeal,
        onTap: () => Get.toNamed(AppRoutes.notes, arguments: {'create': true}),
      ),
      _CreateOption(
        icon: Icons.qr_code_2_rounded,
        title: 'QR / Barcode',
        subtitle: 'URL, Wi-Fi, UPI or Code128',
        color: AppColors.wordBlue,
        onTap: () => Get.toNamed(AppRoutes.qrBarcode),
      ),
      _CreateOption(
        icon: Icons.compress_rounded,
        title: 'Compress Image',
        subtitle: 'Target exact KB size',
        color: AppColors.imagePurple,
        onTap: () => Get.toNamed(AppRoutes.imageTools, arguments: {'tab': 1}),
      ),
      _CreateOption(
        icon: Icons.auto_fix_high_rounded,
        title: 'Remove BG',
        subtitle: 'Colors, landscapes & rooms',
        color: AppColors.imagePurple,
        onTap: () => Get.toNamed(AppRoutes.backgroundRemover),
      ),
      _CreateOption(
        icon: Icons.folder_zip_rounded,
        title: 'Create ZIP',
        subtitle: 'Bundle files securely',
        color: AppColors.archiveYellow,
        onTap: () => Get.toNamed(AppRoutes.archiveTools),
      ),
      _CreateOption(
        icon: Icons.upload_file_rounded,
        title: 'Import File',
        subtitle: 'Add file from device',
        color: AppColors.excelGreen,
        onTap: () {
          if (Get.isRegistered<FileManagerController>()) {
            Get.find<FileManagerController>().importFiles();
          }
        },
      ),
    ];

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            Text(
              'create_title'.tr,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 2),
            Text(
              'create_subtitle'.tr,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                for (var i = 0; i < coreActions.length; i++) ...[
                  Expanded(
                    child: Material(
                      color: coreActions[i].color,
                      borderRadius: BorderRadius.circular(16),
                      elevation: 2,
                      shadowColor: coreActions[i].color.withValues(alpha: 0.35),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          Navigator.of(context).pop();
                          coreActions[i].onTap();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    coreActions[i].icon,
                                    color: Colors.white,
                                    size: 22,
                                  ),
                                  const Spacer(),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.24),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      coreActions[i].badge ?? '',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                coreActions[i].title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              Text(
                                coreActions[i].subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.90),
                                  fontSize: 10.5,
                                  height: 1.15,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (i < coreActions.length - 1) const SizedBox(width: 8),
                ],
              ],
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: actions.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 240,
                mainAxisExtent: 86,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemBuilder: (ctx, i) {
                final item = actions[i];
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    item.onTap();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: item.color.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: item.color.withValues(alpha: 0.18),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: item.color.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(item.icon, color: item.color, size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  height: 1.15,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.15,
                                  color: Theme.of(ctx)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        ),
      ),
    );
  }
}

class _CreateOption {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final String? badge;
  final VoidCallback onTap;

  const _CreateOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    this.badge,
    required this.onTap,
  });
}
