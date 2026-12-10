import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/services/notification_service.dart';
import '../../data/services/automatic_export_service.dart';
import '../../data/services/backup_service.dart';
import '../../data/services/excel_export_service.dart';
import '../../data/services/google_backup_scheduler.dart';
import '../../data/services/google_backup_service.dart';
import '../../data/services/integrity_service.dart';
import '../../domain/entities/cloud_backup_models.dart';

class BackupProvider extends ChangeNotifier {
  final BackupService backupService;
  final ExcelExportService excelExportService;
  final IntegrityService integrityService;
  final AutomaticExportService? automaticExportService;
  final GoogleBackupService? googleBackupService;
  final NotificationService? notificationService;

  BackupProvider({
    required this.backupService,
    required this.excelExportService,
    required this.integrityService,
    this.automaticExportService,
    this.googleBackupService,
    this.notificationService,
  }) {
    loadAutoExportConfig();
    loadCloudBackupConfig();
  }

  bool _isProcessing = false;
  bool _isCloudProcessing = false;
  String? _statusMessage;
  String? _errorMessage;
  String? _cloudErrorMessage;
  IntegrityReport? _latestIntegrityReport;
  File? _lastExportFile;
  File? _lastBackupFile;
  AutoExportConfig _autoExportConfig = const AutoExportConfig();
  CloudBackupConfig _cloudBackupConfig = const CloudBackupConfig();
  List<CloudBackupSnapshotMetadata> _cloudBackups = const [];
  CloudConflictCheckResult? _cloudConflict;

  bool get isProcessing => _isProcessing;
  bool get isCloudProcessing => _isCloudProcessing;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  String? get cloudErrorMessage => _cloudErrorMessage;
  IntegrityReport? get latestIntegrityReport => _latestIntegrityReport;
  File? get lastExportFile => _lastExportFile;
  File? get lastBackupFile => _lastBackupFile;
  AutoExportConfig get autoExportConfig => _autoExportConfig;
  CloudBackupConfig get cloudBackupConfig => _cloudBackupConfig;
  List<CloudBackupSnapshotMetadata> get cloudBackups => _cloudBackups;
  CloudConflictCheckResult? get cloudConflict => _cloudConflict;

  Future<void> loadCloudBackupConfig() async {
    if (googleBackupService == null) return;
    try {
      _cloudBackupConfig = await googleBackupService!.loadConfig();
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> connectGoogleAccount() async {
    if (googleBackupService == null) return false;
    _isCloudProcessing = true;
    _cloudErrorMessage = null;
    notifyListeners();
    try {
      _cloudBackupConfig = await googleBackupService!.connectGoogleAccount();
      return _cloudBackupConfig.isConnected;
    } catch (e) {
      _cloudErrorMessage = e.toString();
      return false;
    } finally {
      _isCloudProcessing = false;
      notifyListeners();
    }
  }

  Future<bool> switchGoogleAccount() async {
    if (googleBackupService == null) return false;
    final previousEmail = _cloudBackupConfig.connectedEmail;
    _isCloudProcessing = true;
    _cloudErrorMessage = null;
    notifyListeners();
    try {
      _cloudBackupConfig = await googleBackupService!.switchGoogleAccount();
      final switched = _cloudBackupConfig.connectedEmail != null &&
          _cloudBackupConfig.connectedEmail != previousEmail;
      if (switched) {
        _cloudBackups = await googleBackupService!.listCloudBackups();
        _cloudConflict = await googleBackupService!.checkConflictStatus();
      }
      return switched;
    } catch (e) {
      _cloudErrorMessage = e.toString();
      return false;
    } finally {
      _isCloudProcessing = false;
      notifyListeners();
    }
  }

  Future<void> disconnectGoogleAccount() async {
    if (googleBackupService == null) return;
    _isCloudProcessing = true;
    _cloudErrorMessage = null;
    notifyListeners();
    try {
      await GoogleBackupScheduler.cancel();
      _cloudBackupConfig = await googleBackupService!.disconnectGoogleAccount();
      _cloudBackups = const [];
      _cloudConflict = null;
    } catch (e) {
      _cloudErrorMessage = e.toString();
    } finally {
      _isCloudProcessing = false;
      notifyListeners();
    }
  }

  Future<void> updateCloudAutoBackup({
    required bool enabled,
    required CloudBackupFrequency frequency,
    required TimeOfDay preferredTime,
    int? retentionCount,
  }) async {
    if (googleBackupService == null) return;
    await googleBackupService!.saveAutoBackupSettings(
      enabled: enabled,
      frequency: frequency,
      preferredTime: preferredTime,
      retentionCount: retentionCount,
    );
    _cloudBackupConfig = await googleBackupService!.loadConfig();
    await GoogleBackupScheduler.scheduleOrUpdate(_cloudBackupConfig);
    notifyListeners();
  }

  Future<CloudBackupSnapshotMetadata?> runCloudBackupNow() async {
    if (googleBackupService == null) return null;
    _isCloudProcessing = true;
    _cloudErrorMessage = null;
    notifyListeners();
    try {
      final meta = await googleBackupService!.backUpNow();
      _cloudBackupConfig = await googleBackupService!.loadConfig();
      _cloudBackups = await googleBackupService!.listCloudBackups();
      _cloudConflict = await googleBackupService!.checkConflictStatus();
      return meta;
    } catch (e) {
      _cloudErrorMessage = e.toString();
      _cloudBackupConfig = await googleBackupService!.loadConfig();
      return null;
    } finally {
      _isCloudProcessing = false;
      notifyListeners();
    }
  }

  Future<void> refreshCloudBackups() async {
    if (googleBackupService == null) return;
    _isCloudProcessing = true;
    _cloudErrorMessage = null;
    notifyListeners();
    try {
      _cloudBackups = await googleBackupService!.listCloudBackups();
      _cloudConflict = await googleBackupService!.checkConflictStatus();
    } catch (e) {
      _cloudErrorMessage = e.toString();
    } finally {
      _isCloudProcessing = false;
      notifyListeners();
    }
  }

  Future<bool> restoreFromCloudBackup(CloudBackupSnapshotMetadata snapshot) async {
    if (googleBackupService == null) return false;
    _isCloudProcessing = true;
    _cloudErrorMessage = null;
    notifyListeners();
    try {
      await googleBackupService!.restoreFromCloudBackup(snapshot);
      _cloudBackupConfig = await googleBackupService!.loadConfig();
      return true;
    } catch (e) {
      _cloudErrorMessage = e.toString();
      return false;
    } finally {
      _isCloudProcessing = false;
      notifyListeners();
    }
  }

  Future<void> markCloudBackupPendingIfEnabled() async {
    if (googleBackupService == null) return;
    await googleBackupService!.markDatabaseChanged();
    _cloudBackupConfig = await googleBackupService!.loadConfig();
    notifyListeners();
  }

  Future<void> loadAutoExportConfig() async {
    if (automaticExportService != null) {
      try {
        _autoExportConfig = await automaticExportService!.loadConfig();
        notifyListeners();
      } catch (e) {
        if (kDebugMode) {
          debugPrint('BackupProvider: Error loading auto export config: $e');
        }
      }
    }
  }

  Future<void> updateAutoExportConfig(AutoExportConfig config) async {
    _autoExportConfig = config;
    notifyListeners();
    if (automaticExportService != null) {
      try {
        await automaticExportService!.saveConfig(config);
        _autoExportConfig = await automaticExportService!.loadConfig();
        notifyListeners();
      } catch (e) {
        if (kDebugMode) {
          debugPrint('BackupProvider: Error saving auto export config: $e');
        }
      }
    }
  }

  Future<AutoExportResult?> runAutoExportNow() async {
    if (automaticExportService == null) return null;
    _isProcessing = true;
    _errorMessage = null;
    _statusMessage = 'Running export with integrity validation...';
    notifyListeners();

    try {
      final result = await automaticExportService!.executeExport(isManual: true);
      if (result.success && result.file != null) {
        if (_autoExportConfig.format == AutoExportFormat.backup) {
          _lastBackupFile = result.file;
        } else {
          _lastExportFile = result.file;
        }
        _statusMessage = 'Export completed: ${result.file!.path}';
      } else {
        _errorMessage = result.errorMessage ?? 'Export failed';
      }
      await loadAutoExportConfig();
      return result;
    } catch (e) {
      _errorMessage = 'Export failed: $e';
      return null;
    } finally {
      _isProcessing = false;
      notifyListeners();
    }
  }

  Future<File?> createBackupFile({bool notify = false}) async {
    _isProcessing = true;
    _errorMessage = null;
    _statusMessage = 'Creating secure local backup...';
    notifyListeners();

    try {
      final file = await backupService.exportBackupToFile();
      _lastBackupFile = file;
      _statusMessage = 'Backup created at: ${file.path}';
      if (automaticExportService != null) {
        await automaticExportService!.recordManualExport(isBackup: true, file: file);
        await loadAutoExportConfig();
      }
      if (notify) {
        final notif = notificationService ?? NotificationService();
        await notif.showExportNotification(
          title: AppConstants.appName,
          body: 'Your local backup has been created successfully (${file.path.split(Platform.pathSeparator).last}).',
          isSuccess: true,
          filePath: file.path,
        );
      }
      return file;
    } catch (e) {
      _errorMessage = 'Failed to create backup: $e';
      return null;
    } finally {
      _isProcessing = false;
      notifyListeners();
    }
  }

  Future<bool> restoreFromFile(File file) async {
    _isProcessing = true;
    _errorMessage = null;
    _statusMessage = 'Validating and restoring backup...';
    notifyListeners();

    try {
      await backupService.restoreFromFile(file);
      _statusMessage = 'Data restored successfully!';
      return true;
    } catch (e) {
      _errorMessage = 'Restore failed: $e. Existing data was preserved.';
      return false;
    } finally {
      _isProcessing = false;
      notifyListeners();
    }
  }

  Future<File?> exportToExcel({ExcelExportFilter? filter, bool notify = false}) async {
    _isProcessing = true;
    _errorMessage = null;
    _statusMessage = 'Generating Excel report...';
    notifyListeners();

    try {
      final file = await excelExportService.generateExcelWorkbook(filter: filter);
      _lastExportFile = file;
      _statusMessage = 'Excel report exported: ${file.path}';
      if (automaticExportService != null) {
        await automaticExportService!.recordManualExport(isBackup: false, file: file);
        await loadAutoExportConfig();
      }
      if (notify) {
        final notif = notificationService ?? NotificationService();
        await notif.showExportNotification(
          title: AppConstants.appName,
          body: 'Excel export completed: ${file.path.split(Platform.pathSeparator).last} is saved.',
          isSuccess: true,
          filePath: file.path,
        );
      }
      return file;
    } catch (e) {
      _errorMessage = 'Failed to export Excel report: $e';
      return null;
    } finally {
      _isProcessing = false;
      notifyListeners();
    }
  }

  Future<IntegrityReport> runIntegrityCheck() async {
    _isProcessing = true;
    _errorMessage = null;
    _statusMessage = 'Verifying database integrity...';
    notifyListeners();

    try {
      final report = await integrityService.runComprehensiveCheck();
      _latestIntegrityReport = report;
      return report;
    } catch (e) {
      _errorMessage = 'Integrity verification encountered an error: $e';
      rethrow;
    } finally {
      _isProcessing = false;
      notifyListeners();
    }
  }
}
