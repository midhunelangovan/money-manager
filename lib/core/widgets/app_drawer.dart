import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../features/backup/presentation/providers/backup_provider.dart';
import '../../features/backup/presentation/screens/google_backup_settings_screen.dart';
import '../../features/categories/presentation/screens/categories_screen.dart';
import '../../features/recurring/presentation/screens/recurring_screen.dart';
import '../../features/reminders/presentation/screens/reminders_screen.dart';
import '../../features/reports/presentation/screens/reports_screen.dart';
import '../../features/settings/presentation/providers/settings_provider.dart';
import '../../features/settings/presentation/screens/about_screen.dart';
import '../../features/settings/presentation/screens/settings_screen.dart';
import '../navigation/navigation_service.dart';
import '../theme/app_colors.dart';
import '../utilities/date_formatter.dart';
import 'profile_avatar.dart';

class AppDrawer extends StatelessWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = Theme.of(context).colorScheme.primary;
    final activeTab = MainNavigationService.currentTabNotifier.value;

    final drawerBg = AppColors.surface(isDark);
    final textPrimary = AppColors.textPrimary(isDark);
    final textSecondary = AppColors.textSecondary(isDark);
    final selectedBg = isDark
        ? primaryColor.withValues(alpha: 0.22)
        : primaryColor.withValues(alpha: 0.12);
    final selectedTextColor = isDark ? primaryColor : primaryColor;

    return Drawer(
      backgroundColor: drawerBg,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Compact Header: Initials Avatar + Saved Display Name
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
              child: Row(
                children: [
                  ProfileAvatar(
                    name: settings.profileName,
                    size: 44,
                    fontSize: 16.5,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      settings.profileName,
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: AppColors.divider(isDark), height: 1),

            // 2. Navigation Menu Items (Direct, Uncluttered, Reference-Inspired)
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                children: [
                  _buildMenuItem(
                    context,
                    icon: Icons.dashboard_rounded,
                    label: 'Home',
                    isSelected: activeTab == 0,
                    selectedBg: selectedBg,
                    selectedTextColor: selectedTextColor,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                    onTap: () {
                      Navigator.pop(context);
                      MainNavigationService.navigateToTab(context, 0);
                    },
                  ),
                  _buildMenuItem(
                    context,
                    icon: Icons.receipt_long_rounded,
                    label: 'Transactions',
                    isSelected: activeTab == 1,
                    selectedBg: selectedBg,
                    selectedTextColor: selectedTextColor,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                    onTap: () {
                      Navigator.pop(context);
                      MainNavigationService.navigateToTab(context, 1);
                    },
                  ),
                  _buildMenuItem(
                    context,
                    icon: Icons.account_balance_rounded,
                    label: 'Accounts',
                    isSelected: activeTab == 2,
                    selectedBg: selectedBg,
                    selectedTextColor: selectedTextColor,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                    onTap: () {
                      Navigator.pop(context);
                      MainNavigationService.navigateToTab(context, 2);
                    },
                  ),
                  _buildMenuItem(
                    context,
                    icon: Icons.insert_chart_rounded,
                    label: 'Reports',
                    isSelected: false,
                    selectedBg: selectedBg,
                    selectedTextColor: selectedTextColor,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                    onTap: () {
                      MainNavigationService.openDrawerDestination(
                        context,
                        const ReportsScreen(),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    icon: Icons.category_rounded,
                    label: 'Categories',
                    isSelected: false,
                    selectedBg: selectedBg,
                    selectedTextColor: selectedTextColor,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                    onTap: () {
                      MainNavigationService.openDrawerDestination(
                        context,
                        const CategoriesScreen(),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    icon: Icons.repeat_rounded,
                    label: 'Recurring Payments',
                    isSelected: false,
                    selectedBg: selectedBg,
                    selectedTextColor: selectedTextColor,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                    onTap: () {
                      MainNavigationService.openDrawerDestination(
                        context,
                        const RecurringScreen(),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    icon: Icons.notifications_rounded,
                    label: 'Reminders',
                    isSelected: false,
                    selectedBg: selectedBg,
                    selectedTextColor: selectedTextColor,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                    onTap: () {
                      MainNavigationService.openDrawerDestination(
                        context,
                        const RemindersScreen(),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    icon: Icons.settings_rounded,
                    label: 'Settings',
                    isSelected: false,
                    selectedBg: selectedBg,
                    selectedTextColor: selectedTextColor,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                    onTap: () {
                      MainNavigationService.openDrawerDestination(
                        context,
                        const SettingsScreen(),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    icon: Icons.info_rounded,
                    label: 'About',
                    isSelected: false,
                    selectedBg: selectedBg,
                    selectedTextColor: selectedTextColor,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                    onTap: () {
                      MainNavigationService.openDrawerDestination(
                        context,
                        const AboutScreen(),
                      );
                    },
                  ),
                ],
              ),
            ),
            const _SidebarGoogleBackupStatus(),
          ],
        ),
      ),
    );
  }

  Widget _buildMenuItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required bool isSelected,
    required Color selectedBg,
    required Color selectedTextColor,
    required Color textPrimary,
    required Color textSecondary,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(
        color: isSelected ? selectedBg : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: ListTile(
        leading: Icon(
          icon,
          color: isSelected ? selectedTextColor : textSecondary,
          size: 22,
        ),
        title: Text(
          label,
          style: TextStyle(
            color: isSelected ? selectedTextColor : textPrimary,
            fontSize: 14,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        minLeadingWidth: 28,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        visualDensity: const VisualDensity(horizontal: -2, vertical: -1.5),
        onTap: onTap,
      ),
    );
  }
}

class _SidebarGoogleBackupStatus extends StatelessWidget {
  const _SidebarGoogleBackupStatus();

  @override
  Widget build(BuildContext context) {
    final backupProvider = context.watch<BackupProvider>();
    final cfg = backupProvider.cloudBackupConfig;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = AppColors.textPrimary(isDark);
    final textSecondary = AppColors.textSecondary(isDark);
    final primaryColor = Theme.of(context).colorScheme.primary;
    final isConnected = cfg.isConnected && (cfg.connectedEmail?.isNotEmpty ?? false);

    final String statusTitle = isConnected
        ? 'Google Backup • Connected'
        : 'Google Backup • Not connected';
    final String? emailLine = isConnected ? cfg.connectedEmail : null;
    final String subtitle = isConnected
        ? (cfg.lastBackupAt != null
            ? 'Last backup: ${DateFormatter.formatRelativeDateAndTime(cfg.lastBackupAt!.toLocal())}'
            : 'Never backed up')
        : 'Connect account';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(color: AppColors.divider(isDark), height: 1),
        InkWell(
          onTap: () {
            MainNavigationService.openDrawerDestination(
              context,
              const GoogleBackupSettingsScreen(),
            );
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 14, 14),
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      isConnected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                      size: 20,
                      color: isConnected ? AppColors.income : textSecondary,
                    ),
                    if (isConnected)
                      Positioned(
                        right: -2,
                        bottom: -1,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: AppColors.income,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.surface(isDark),
                              width: 1.2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        statusTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: isConnected ? textPrimary : textSecondary,
                        ),
                      ),
                      if (emailLine != null) ...[
                        const SizedBox(height: 1),
                        Text(
                          emailLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: textSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: isConnected ? FontWeight.w400 : FontWeight.w600,
                          color: isConnected ? textSecondary : primaryColor,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: textSecondary,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
