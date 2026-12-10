import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart' hide DatabaseException;
import '../../../../core/constants/app_constants.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_migrations.dart';
import '../../../../core/database/tables.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/utilities/date_formatter.dart';
import '../../../../core/utilities/storage_helper.dart';

import '../../../../core/services/attachment_service.dart';

class BackupMetadata {
  final int backupVersion;
  final String appVersion;
  final int databaseVersion;
  final String createdAt;
  final Map<String, int> recordCounts;
  final String? checksum;

  const BackupMetadata({
    required this.backupVersion,
    required this.appVersion,
    required this.databaseVersion,
    required this.createdAt,
    required this.recordCounts,
    this.checksum,
  });

  Map<String, dynamic> toMap() => {
        'backupVersion': backupVersion,
        'appVersion': appVersion,
        'databaseVersion': databaseVersion,
        'createdAt': createdAt,
        'recordCounts': recordCounts,
        'checksum': checksum,
      };

  factory BackupMetadata.fromMap(Map<String, dynamic> map) {
    return BackupMetadata(
      backupVersion: map['backupVersion'] as int? ?? 1,
      appVersion: map['appVersion'] as String? ?? '1.0.0',
      databaseVersion: map['databaseVersion'] as int? ?? 1,
      createdAt: map['createdAt'] as String? ?? '',
      recordCounts: Map<String, int>.from(map['recordCounts'] as Map? ?? {}),
      checksum: map['checksum'] as String?,
    );
  }
}

class BackupPayload {
  final BackupMetadata metadata;
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> categories;
  final List<Map<String, dynamic>> transactions;
  final List<Map<String, dynamic>> transfers;
  final List<Map<String, dynamic>> recurringTransactions;
  final List<Map<String, dynamic>> reminders;
  final List<Map<String, dynamic>> transactionAuditLogs;
  final Map<String, String>? attachments;

  const BackupPayload({
    required this.metadata,
    required this.accounts,
    required this.categories,
    required this.transactions,
    required this.transfers,
    required this.recurringTransactions,
    this.reminders = const [],
    this.transactionAuditLogs = const [],
    this.attachments,
  });

  Map<String, dynamic> toMap() => {
        'metadata': metadata.toMap(),
        'accounts': accounts,
        'categories': categories,
        'transactions': transactions,
        'transfers': transfers,
        'recurring_transactions': recurringTransactions,
        'reminders': reminders,
        if (transactionAuditLogs.isNotEmpty) 'transaction_audit_logs': transactionAuditLogs,
        if (attachments != null && attachments!.isNotEmpty) 'attachments': attachments,
      };

  factory BackupPayload.fromMap(Map<String, dynamic> map) {
    return BackupPayload(
      metadata: BackupMetadata.fromMap(map['metadata'] as Map<String, dynamic>),
      accounts: List<Map<String, dynamic>>.from(map['accounts'] as List? ?? []),
      categories: List<Map<String, dynamic>>.from(map['categories'] as List? ?? []),
      transactions: List<Map<String, dynamic>>.from(map['transactions'] as List? ?? []),
      transfers: List<Map<String, dynamic>>.from(map['transfers'] as List? ?? []),
      recurringTransactions: List<Map<String, dynamic>>.from(map['recurring_transactions'] as List? ?? []),
      reminders: List<Map<String, dynamic>>.from(map['reminders'] as List? ?? []),
      transactionAuditLogs: List<Map<String, dynamic>>.from(map['transaction_audit_logs'] as List? ?? []),
      attachments: map['attachments'] != null ? Map<String, String>.from(map['attachments'] as Map) : null,
    );
  }
}

class BackupService {
  final AppDatabase appDatabase;

  BackupService({AppDatabase? database})
      : appDatabase = database ?? AppDatabase.instance;

  /// Creates a complete JSON backup payload string of the current database
  Future<BackupPayload> createBackupPayload() async {
    final db = await appDatabase.database;

    final accounts = await db.query(DbTables.accounts);
    final categories = await db.query(DbTables.categories);
    final transactions = await db.query(DbTables.transactions);
    final transfers = await db.query(DbTables.transfers);
    final recurring = await db.query(DbTables.recurringTransactions);
    final reminders = await db.query(DbTables.reminders);
    final auditLogs = await db.query(DbTables.transactionAuditLogs);
    final attachments = await AttachmentService.exportAttachmentsForBackup();

    final recordCounts = {
      'accounts': accounts.length,
      'categories': categories.length,
      'transactions': transactions.length,
      'transfers': transfers.length,
      'recurring_transactions': recurring.length,
      'reminders': reminders.length,
      'attachments': attachments.length,
    };

    final rawDataToHash = jsonEncode({
      'accounts': accounts,
      'categories': categories,
      'transactions': transactions,
      'transfers': transfers,
      'recurring': recurring,
      'reminders': reminders,
    });
    final checksum = sha256.convert(utf8.encode(rawDataToHash)).toString();

    final metadata = BackupMetadata(
      backupVersion: AppConstants.backupSchemaVersion,
      appVersion: AppConstants.appVersion,
      databaseVersion: AppConstants.databaseVersion,
      createdAt: DateTime.now().toIso8601String(),
      recordCounts: recordCounts,
      checksum: checksum,
    );

    return BackupPayload(
      metadata: metadata,
      accounts: accounts,
      categories: categories,
      transactions: transactions,
      transfers: transfers,
      recurringTransactions: recurring,
      reminders: reminders,
      transactionAuditLogs: auditLogs,
      attachments: attachments,
    );
  }

  /// Exports backup payload to a local file in the user's Downloads directory
  Future<File> exportBackupToFile() async {
    try {
      final payload = await createBackupPayload();
      final jsonStr = const JsonEncoder.withIndent('  ').convert(payload.toMap());
      final bytes = utf8.encode(jsonStr);

      // Verify serialized backup passes full validation before publishing
      validateBackupData(jsonStr);

      final now = DateTime.now();
      final fileName = 'MoneyManager_Backup_${DateFormatter.formatBackupStamp(now)}${AppConstants.backupFileExtension}';

      final file = await StorageHelper.saveToPublicDownloads(
        bytes: bytes,
        fileName: fileName,
        mimeType: 'application/octet-stream',
      );

      final db = await appDatabase.database;
      await appDatabase.protection.recordSuccessfulBackup(db);
      return file;
    } on FileSystemException catch (e) {
      appDatabase.protection.recordFailure(
        phase: 'backup',
        summary: 'Storage error while writing backup: ${e.message}',
      );
      throw BackupException('Insufficient storage space or permission error while creating backup: ${e.message}');
    }
  }

  /// Validates a raw backup string before any restoration attempts
  BackupPayload validateBackupData(String jsonString) {
    try {
      final decoded = jsonDecode(jsonString);
      if (decoded is! Map<String, dynamic>) {
        throw const RestoreException('Invalid backup file: root must be a JSON object');
      }

      if (!decoded.containsKey('metadata')) {
        throw const RestoreException('Invalid backup file: missing metadata header');
      }

      final payload = BackupPayload.fromMap(decoded);

      if (payload.metadata.backupVersion > AppConstants.backupSchemaVersion) {
        throw RestoreException(
          'Backup version (${payload.metadata.backupVersion}) is newer than this app version (${AppConstants.backupSchemaVersion}). Please update the app.',
        );
      }

      // Verify SHA-256 checksum when present and formatted as SHA-256 hex
      final declaredChecksum = payload.metadata.checksum;
      if (declaredChecksum != null && RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(declaredChecksum)) {
        final computed = sha256
            .convert(utf8.encode(jsonEncode({
              'accounts': payload.accounts,
              'categories': payload.categories,
              'transactions': payload.transactions,
              'transfers': payload.transfers,
              'recurring': payload.recurringTransactions,
              'reminders': payload.reminders,
            })))
            .toString();
        if (computed.toLowerCase() != declaredChecksum.toLowerCase()) {
          throw const RestoreException('Backup checksum verification failed: file may be corrupted or modified');
        }
      }

      // Check referential consistency in memory before touching SQLite
      final accountIds = payload.accounts.map((a) => a[DbColumns.id] as String).toSet();
      final categoryIds = payload.categories.map((c) => c[DbColumns.id] as String).toSet();

      for (final tx in payload.transactions) {
        final accId = tx[DbColumns.accountId] as String?;
        final catId = tx[DbColumns.categoryId] as String?;
        final amount = tx[DbColumns.amount] as num?;

        if (accId == null || !accountIds.contains(accId)) {
          throw RestoreException('Transaction references non-existent account ID: $accId');
        }
        if (catId == null || !categoryIds.contains(catId)) {
          throw RestoreException('Transaction references non-existent category ID: $catId');
        }
        if (amount == null || amount <= 0) {
          throw const RestoreException('Transaction contains invalid non-positive amount');
        }
      }

      for (final tr in payload.transfers) {
        final fromAcc = tr[DbColumns.fromAccountId] as String?;
        final toAcc = tr[DbColumns.toAccountId] as String?;
        final amount = tr[DbColumns.amount] as num?;

        if (fromAcc == null || !accountIds.contains(fromAcc)) {
          throw RestoreException('Transfer references non-existent source account ID: $fromAcc');
        }
        if (toAcc == null || !accountIds.contains(toAcc)) {
          throw RestoreException('Transfer references non-existent destination account ID: $toAcc');
        }
        if (fromAcc == toAcc) {
          throw const RestoreException('Transfer cannot have same source and destination account');
        }
        if (amount == null || amount <= 0) {
          throw const RestoreException('Transfer contains invalid non-positive amount');
        }
      }

      return payload;
    } catch (e) {
      if (e is RestoreException) rethrow;
      throw RestoreException('Failed to parse backup content: $e');
    }
  }

  /// Stages the payload into an isolated temporary SQLite database and validates
  /// schema, foreign keys, integrity, and record counts before touching the active DB.
  Future<void> _stageAndValidatePayload(BackupPayload payload) async {
    final stagedDb = await openDatabase(
      inMemoryDatabasePath,
      version: AppConstants.databaseVersion,
      singleInstance: false,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: DatabaseMigrations.onCreate,
    );
    try {
      await _populateDatabaseFromPayload(stagedDb, payload);
      final quick = await stagedDb.rawQuery('PRAGMA quick_check');
      final ok = quick.isNotEmpty && quick.first.values.first?.toString() == 'ok';
      if (!ok) {
        throw const RestoreException('Staged restore failed SQLite integrity check');
      }
    } finally {
      await stagedDb.close();
    }
  }

  Future<void> _populateDatabaseFromPayload(Database db, BackupPayload payload) async {
    await db.transaction((txn) async {
      // Temporarily disable foreign keys during batch re-population inside the transaction
      await txn.execute('PRAGMA foreign_keys = OFF');

      try {
        // Clear all existing data
        await txn.delete(DbTables.transactionAuditLogs);
        await txn.delete(DbTables.transactionAuditLogs);
        await txn.delete(DbTables.transactions);
        await txn.delete(DbTables.transfers);
        await txn.delete(DbTables.recurringTransactions);
        await txn.delete(DbTables.reminders);
        await txn.delete(DbTables.categories);
        await txn.delete(DbTables.accounts);

        for (final acc in payload.accounts) {
          await txn.insert(DbTables.accounts, acc);
        }
        for (final cat in payload.categories) {
          await txn.insert(DbTables.categories, cat);
        }
        for (final rem in payload.reminders) {
          await txn.insert(DbTables.reminders, rem);
        }
        for (final rec in payload.recurringTransactions) {
          await txn.insert(DbTables.recurringTransactions, rec);
        }
        for (final tx in payload.transactions) {
          await txn.insert(DbTables.transactions, tx);
        }
        for (final tr in payload.transfers) {
          await txn.insert(DbTables.transfers, tr);
        }
        for (final log in payload.transactionAuditLogs) {
          await txn.insert(DbTables.transactionAuditLogs, log);
        }
        for (final log in payload.transactionAuditLogs) {
          await txn.insert(
            DbTables.transactionAuditLogs,
            log,
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }

        // Re-enable and verify foreign keys
        await txn.execute('PRAGMA foreign_keys = ON');

        final fkCheck = await txn.rawQuery('PRAGMA foreign_key_check');
        if (fkCheck.isNotEmpty) {
          throw RestoreException('Foreign key constraint failed after restore: $fkCheck');
        }

        // Verify restored row counts match payload before committing
        Future<int> countTable(String table) async {
          final res = await txn.rawQuery('SELECT COUNT(*) AS cnt FROM $table');
          return (res.first['cnt'] as int?) ?? 0;
        }

        if (await countTable(DbTables.accounts) != payload.accounts.length ||
            await countTable(DbTables.categories) != payload.categories.length ||
            await countTable(DbTables.transactions) != payload.transactions.length ||
            await countTable(DbTables.transfers) != payload.transfers.length) {
          throw const RestoreException('Post-restore record count verification failed');
        }
      } catch (e) {
        await txn.execute('PRAGMA foreign_keys = ON');
        rethrow;
      }
    });
  }

  /// Restores data atomically using staged validation before switching the active database.
  Future<void> restoreFromPayload(BackupPayload payload) async {
    try {
      await _stageAndValidatePayload(payload);
      await appDatabase.createSafetySnapshot('pre_restore');
      final db = await appDatabase.database;
      await _populateDatabaseFromPayload(db, payload);

      // Update validated baseline counts after successful restore
      await appDatabase.protection.runHealthCheck(db);

      // Restore photo attachments if present in payload
      if (payload.attachments != null && payload.attachments!.isNotEmpty) {
        await AttachmentService.restoreAttachmentsFromBackup(payload.attachments!);
      }
    } catch (e) {
      appDatabase.protection.recordFailure(phase: 'restore', summary: e.toString());
      rethrow;
    }
  }

  /// Restores from a file with safety validation
  Future<void> restoreFromFile(File file) async {
    if (!await file.exists()) {
      throw const RestoreException('Backup file does not exist');
    }

    final content = await file.readAsString();
    final payload = validateBackupData(content);
    await restoreFromPayload(payload);
  }
}
