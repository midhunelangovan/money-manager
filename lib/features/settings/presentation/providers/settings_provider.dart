import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import '../../../../core/constants/app_currency.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/tables.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/period_selector.dart';
import '../../../../core/widgets/transaction_type_tabs.dart';

enum DashboardFocusMode {
  primaryAccount('Primary Account'),
  allAccounts('All Accounts'),
  selectedAccount('Selected Account');

  final String displayName;
  const DashboardFocusMode(this.displayName);
}

class SettingsProvider extends ChangeNotifier {
  bool _isLoading = true;
  bool _isOnboardingCompleted = false;
  ThemeMode _themeMode = ThemeMode.system;
  AppAccentColor _accentColor = AppAccentColor.slateBlue;
  AppCurrency _currency = AppCurrency.inr;
  bool _isAppLockEnabled = false;
  String _profileName = 'User';

  String? _primaryAccountId;
  DashboardFocusMode _dashboardFocus = DashboardFocusMode.primaryAccount;
  String? _dashboardSelectedAccountId;
  String? _defaultTransactionAccountId;
  TimePeriod _defaultPeriod = TimePeriod.week;
  LedgerTabType _defaultTransactionType = LedgerTabType.expenses;
  bool _showRecentTransactions = true;
  bool _isMinimalMode = false;

  final AppDatabase? _appDatabase;
  Future<void>? _loadFuture;

  SettingsProvider({AppDatabase? database}) : _appDatabase = database {
    loadSettings();
  }

  bool get isLoading => _isLoading;
  bool get isOnboardingCompleted => _isOnboardingCompleted;
  ThemeMode get themeMode => _themeMode;
  AppAccentColor get accentColor => _accentColor;
  AppCurrency get currency => _currency;
  String get currencyCode => _currency.code;
  String get currencySymbol => _currency.symbol;
  bool get isAppLockEnabled => _isAppLockEnabled;
  String get profileName => _profileName;

  String? get primaryAccountId => _primaryAccountId;
  DashboardFocusMode get dashboardFocus => _dashboardFocus;
  String? get dashboardSelectedAccountId => _dashboardSelectedAccountId;
  String? get defaultTransactionAccountId => _defaultTransactionAccountId;
  TimePeriod get defaultPeriod => _defaultPeriod;
  LedgerTabType get defaultTransactionType => _defaultTransactionType;
  bool get showRecentTransactions => _showRecentTransactions;
  bool get isMinimalMode => _isMinimalMode;

  AppDatabase get _db => _appDatabase ?? AppDatabase.instance;

  Future<void> loadSettings({bool force = false}) {
    if (force || _loadFuture == null) {
      _loadFuture = _performLoadSettings();
    }
    return _loadFuture!;
  }

  Future<void> _performLoadSettings() async {
    try {
      final db = _db;

      final themeStr = await db.getSetting('theme_mode');
      if (themeStr != null) {
        if (themeStr == 'dark') _themeMode = ThemeMode.dark;
        if (themeStr == 'light') _themeMode = ThemeMode.light;
        if (themeStr == 'system') _themeMode = ThemeMode.system;
      }

      _accentColor = AppAccentColor.slateBlue;

      final currencyStr = await db.getSetting('currency_code');
      if (currencyStr != null) {
        final found = AppCurrency.supportedCurrencies.where((c) => c.code == currencyStr).firstOrNull;
        if (found != null) _currency = found;
      }

      final lockStr = await db.getSetting('app_lock_enabled');
      if (lockStr != null) {
        _isAppLockEnabled = lockStr == 'true';
      }

      final profileStr = await db.getSetting('profile_name');
      if (profileStr != null && profileStr.trim().isNotEmpty) {
        _profileName = profileStr.trim();
      }

      final primaryAccStr = await db.getSetting('primary_account_id');
      if (primaryAccStr != null && primaryAccStr.trim().isNotEmpty) {
        _primaryAccountId = primaryAccStr.trim();
      } else {
        _primaryAccountId = null;
      }

      final focusStr = await db.getSetting('dashboard_focus');
      if (focusStr != null) {
        final found = DashboardFocusMode.values.where((f) => f.name == focusStr).firstOrNull;
        if (found != null) _dashboardFocus = found;
      }

      final selectedAccStr = await db.getSetting('dashboard_selected_account_id');
      if (selectedAccStr != null && selectedAccStr.trim().isNotEmpty) {
        _dashboardSelectedAccountId = selectedAccStr;
      } else {
        _dashboardSelectedAccountId = null;
      }

      final defaultTxAccStr = await db.getSetting('default_tx_account_id');
      if (defaultTxAccStr != null) {
        _defaultTransactionAccountId = defaultTxAccStr;
      }

      final defaultPeriodStr = await db.getSetting('default_period');
      if (defaultPeriodStr != null) {
        final found = TimePeriod.values.where((p) => p.name == defaultPeriodStr).firstOrNull;
        if (found != null) _defaultPeriod = found;
      }

      final defaultTypeStr = await db.getSetting('default_tx_type');
      if (defaultTypeStr != null) {
        final found = LedgerTabType.values.where((t) => t.name == defaultTypeStr).firstOrNull;
        if (found != null) _defaultTransactionType = found;
      }

      final showRecentStr = await db.getSetting('show_recent_transactions');
      if (showRecentStr != null) {
        _showRecentTransactions = showRecentStr == 'true';
      } else {
        _showRecentTransactions = true;
      }

      final minimalStr = await db.getSetting('is_minimal_mode');
      if (minimalStr != null) {
        _isMinimalMode = minimalStr == 'true';
      } else {
        _isMinimalMode = false;
      }
      AppColors.isMinimalMode = _isMinimalMode;

      // Reconcile and validate primary & selected account IDs against actual active persisted accounts
      try {
        final database = await db.database;
        final activeAccounts = await database.query(
          DbTables.accounts,
          columns: [DbColumns.id],
          where: '${DbColumns.isArchived} = 0',
          orderBy: '${DbColumns.name} ASC',
        );
        final activeIds = activeAccounts.map((a) => a[DbColumns.id] as String).toSet();

        if (activeIds.isNotEmpty) {
          if (_primaryAccountId == null || !activeIds.contains(_primaryAccountId)) {
            _primaryAccountId = activeIds.first;
            await db.setSetting('primary_account_id', _primaryAccountId!);
          }
          if (_dashboardFocus == DashboardFocusMode.allAccounts) {
            _dashboardSelectedAccountId = null;
          } else if (_dashboardSelectedAccountId != null && !activeIds.contains(_dashboardSelectedAccountId)) {
            _dashboardSelectedAccountId = _primaryAccountId;
            await db.setSetting('dashboard_selected_account_id', _primaryAccountId!);
          }
        }
      } catch (_) {}

      // Check onboarding state
      final onboardStr = await db.getSetting('is_onboarding_completed');
      if (onboardStr != null) {
        _isOnboardingCompleted = onboardStr == 'true';
      } else {
        // Safe check for existing installations: if database already has accounts, transactions, transfers, reminders, or custom profile, skip onboarding
        final database = await db.database;
        final accountCount = Sqflite.firstIntValue(await database.rawQuery('SELECT COUNT(*) FROM accounts')) ?? 0;
        final txCount = Sqflite.firstIntValue(await database.rawQuery('SELECT COUNT(*) FROM transactions')) ?? 0;
        final transferCount = Sqflite.firstIntValue(await database.rawQuery('SELECT COUNT(*) FROM transfers')) ?? 0;
        final reminderCount = Sqflite.firstIntValue(await database.rawQuery('SELECT COUNT(*) FROM reminders')) ?? 0;
        final recurringCount = Sqflite.firstIntValue(await database.rawQuery('SELECT COUNT(*) FROM recurring_transactions')) ?? 0;
        final hasCustomProfile = profileStr != null && profileStr.trim().isNotEmpty && profileStr.trim().toLowerCase() != 'user';

        if (accountCount > 0 || txCount > 0 || transferCount > 0 || reminderCount > 0 || recurringCount > 0 || hasCustomProfile) {
          _isOnboardingCompleted = true;
          await db.setSetting('is_onboarding_completed', 'true');
        } else {
          _isOnboardingCompleted = false;
        }
      }
    } catch (_) {
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void setOnboardingCompleted(bool completed) {
    _isOnboardingCompleted = completed;
    notifyListeners();
    _db.setSetting('is_onboarding_completed', completed ? 'true' : 'false');
  }

  Future<void> setGoogleBackupPromptSkipped(bool skipped) async {
    await _db.setSetting(
      'google_onboarding_prompt_skipped',
      skipped ? 'true' : 'false',
    );
  }

  void setProfileName(String name) {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty && _profileName != trimmed) {
      _profileName = trimmed;
      notifyListeners();
      _db.setSetting('profile_name', trimmed);
    }
  }

  Future<void> setPrimaryAccountId(String? accountId) async {
    _primaryAccountId = accountId;
    notifyListeners();
    await _db.setSetting('primary_account_id', accountId ?? '');
  }

  /// Safely reconciles primary and selected account preferences when an account
  /// is deleted or archived, without overwriting a valid existing preference.
  Future<void> reconcileAfterAccountChange(List<String> activeAccountIds) async {
    if (_primaryAccountId != null && !activeAccountIds.contains(_primaryAccountId)) {
      _primaryAccountId = activeAccountIds.isNotEmpty ? activeAccountIds.first : null;
      await _db.setSetting('primary_account_id', _primaryAccountId ?? '');
    }
    if (_dashboardSelectedAccountId != null &&
        !activeAccountIds.contains(_dashboardSelectedAccountId)) {
      _dashboardSelectedAccountId = _primaryAccountId;
      await _db.setSetting('dashboard_selected_account_id', _dashboardSelectedAccountId ?? '');
    }
    notifyListeners();
  }

  Future<void> setDashboardFocus(DashboardFocusMode focus) async {
    _dashboardFocus = focus;
    notifyListeners();
    await _db.setSetting('dashboard_focus', focus.name);
  }

  Future<void> setDashboardSelectedAccountId(String? accountId) async {
    _dashboardSelectedAccountId = accountId;
    notifyListeners();
    await _db.setSetting('dashboard_selected_account_id', accountId ?? '');
  }

  Future<void> setDefaultTransactionAccountId(String? accountId) async {
    _defaultTransactionAccountId = accountId;
    notifyListeners();
    await _db.setSetting('default_tx_account_id', accountId ?? '');
  }

  void setDefaultPeriod(TimePeriod period) {
    _defaultPeriod = period;
    notifyListeners();
    _db.setSetting('default_period', period.name);
  }

  void setDefaultTransactionType(LedgerTabType type) {
    _defaultTransactionType = type;
    notifyListeners();
    _db.setSetting('default_tx_type', type.name);
  }

  void setThemeMode(ThemeMode mode) {
    if (_themeMode != mode) {
      _themeMode = mode;
      notifyListeners();
      _db.setSetting('theme_mode', mode.name);
    }
  }

  void setAccentColor(AppAccentColor accent) {
    if (_accentColor != accent) {
      _accentColor = accent;
      notifyListeners();
      _db.setSetting('accent_color', accent.name);
    }
  }

  void setCurrency(AppCurrency newCurrency) {
    if (_currency != newCurrency) {
      _currency = newCurrency;
      notifyListeners();
      _db.setSetting('currency_code', newCurrency.code);
    }
  }

  void setAppLockEnabled(bool enabled) {
    if (_isAppLockEnabled != enabled) {
      _isAppLockEnabled = enabled;
      notifyListeners();
      _db.setSetting('app_lock_enabled', enabled ? 'true' : 'false');
    }
  }

  void setShowRecentTransactions(bool show) {
    if (_showRecentTransactions != show) {
      _showRecentTransactions = show;
      notifyListeners();
      _db.setSetting('show_recent_transactions', show ? 'true' : 'false');
    }
  }

  void setMinimalMode(bool enabled) {
    if (_isMinimalMode != enabled) {
      _isMinimalMode = enabled;
      AppColors.isMinimalMode = enabled;
      notifyListeners();
      _db.setSetting('is_minimal_mode', enabled ? 'true' : 'false');
    }
  }
}
