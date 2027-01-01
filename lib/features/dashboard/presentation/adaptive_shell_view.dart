import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/widgets/create_action_sheet.dart';
import '../../../core/widgets/default_app_prompt.dart';
import '../../file_manager/presentation/file_manager_view.dart';
import '../../settings/presentation/settings_view.dart';
import 'dashboard_view.dart';
import 'tools_hub_view.dart';

/// Adaptive cross-platform shell: NavigationBar on mobile (< 700 dp),
/// NavigationRail on tablet/desktop (>= 700 dp).
class AdaptiveShellView extends StatefulWidget {
  const AdaptiveShellView({super.key});

  @override
  State<AdaptiveShellView> createState() => _AdaptiveShellViewState();
}

class _AdaptiveShellViewState extends State<AdaptiveShellView> {
  // Logical tabs: 0=Home, 1=Files, 2=Tools, 3=Settings (Create opens sheet).
  int _pageIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        DefaultAppPrompt.maybeShowOnce(context);
      }
    });
  }

  void _onNavSelected(int navIndex) {
    if (navIndex == 2) {
      CreateActionSheet.show(context);
      return;
    }
    setState(() {
      _pageIndex = navIndex > 2 ? navIndex - 1 : navIndex;
    });
  }

  int get _selectedNavIndex => _pageIndex >= 2 ? _pageIndex + 1 : _pageIndex;

  @override
  Widget build(BuildContext context) {
    final pages = [
      DashboardView(onNavigateToTab: (idx) => setState(() => _pageIndex = idx)),
      const FileManagerView(),
      const ToolsHubView(),
      const SettingsView(),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 700;
        final isExtended = constraints.maxWidth >= 1100;

        if (isWide) {
          return Scaffold(
            body: SafeArea(
              child: Row(
                children: [
                  NavigationRail(
                    selectedIndex: _selectedNavIndex,
                    extended: isExtended,
                    labelType: isExtended
                        ? NavigationRailLabelType.none
                        : NavigationRailLabelType.all,
                    onDestinationSelected: _onNavSelected,
                    leading: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Column(
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.primary,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.layers_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                              if (isExtended) ...[
                                const SizedBox(width: 10),
                                Text(
                                  'Office360',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    destinations: [
                      NavigationRailDestination(
                        icon: const Icon(Icons.home_outlined),
                        selectedIcon: const Icon(Icons.home_rounded),
                        label: Text('nav_home'.tr),
                      ),
                      NavigationRailDestination(
                        icon: const Icon(Icons.folder_outlined),
                        selectedIcon: const Icon(Icons.folder_rounded),
                        label: Text('nav_files'.tr),
                      ),
                      NavigationRailDestination(
                        icon: Icon(
                          Icons.add_circle_rounded,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        selectedIcon: Icon(
                          Icons.add_circle_rounded,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        label: Text('nav_create'.tr),
                      ),
                      NavigationRailDestination(
                        icon: const Icon(Icons.grid_view_outlined),
                        selectedIcon: const Icon(Icons.grid_view_rounded),
                        label: Text('nav_tools'.tr),
                      ),
                      NavigationRailDestination(
                        icon: const Icon(Icons.settings_outlined),
                        selectedIcon: const Icon(Icons.settings_rounded),
                        label: Text('nav_settings'.tr),
                      ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: IndexedStack(index: _pageIndex, children: pages),
                  ),
                ],
              ),
            ),
          );
        }

        return Scaffold(
          body: SafeArea(
            top: false,
            bottom: false,
            child: IndexedStack(index: _pageIndex, children: pages),
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _selectedNavIndex,
            onDestinationSelected: _onNavSelected,
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.home_outlined),
                selectedIcon: const Icon(Icons.home_rounded),
                label: 'nav_home'.tr,
              ),
              NavigationDestination(
                icon: const Icon(Icons.folder_outlined),
                selectedIcon: const Icon(Icons.folder_rounded),
                label: 'nav_files'.tr,
              ),
              NavigationDestination(
                icon: Container(
                  width: 40,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.add_rounded, color: Colors.white),
                ),
                label: 'nav_create'.tr,
              ),
              NavigationDestination(
                icon: const Icon(Icons.grid_view_outlined),
                selectedIcon: const Icon(Icons.grid_view_rounded),
                label: 'nav_tools'.tr,
              ),
              NavigationDestination(
                icon: const Icon(Icons.settings_outlined),
                selectedIcon: const Icon(Icons.settings_rounded),
                label: 'nav_settings'.tr,
              ),
            ],
          ),
        );
      },
    );
  }
}
