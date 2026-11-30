import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' hide DatabaseException;
import '../constants/app_constants.dart';
import '../utilities/app_logger.dart';
import '../utilities/date_formatter.dart';
import '../utilities/id_generator.dart';
import '../utilities/storage_helper.dart';
import 'tables.dart';

enum DatabaseHealthStatus {
  healthy,
  warning,
  critical,
}

class DatabaseFailureEntry {
  final String timestamp;
  final String phase;
  final String summary;

  const DatabaseFailureEntry({
    required this.timestamp,
    required this.phase,
    required this.summary,
  });

  Map<String, dynamic> toMap() => {
        'timestamp': timestamp,
        'phase': phase,
        'summary': summary,
      };

  factory DatabaseFailureEntry.fromMap(Map<String, dynamic> map) {
    return DatabaseFailureEntry(
      timestamp: map['timestamp']?.toString() ?? '',
      phase: map['phase']?.toString() ?? 'unknown',
      summary: map['summary']?.toString() ?? '',
    );
  }
}

class DatabaseHealthReport {
  final DatabaseHealthStatus status;
  final String userMessage;
  final Map<String, int> tableCounts;
  final List<String> findings;
  final bool unexpectedEmptyDetected;
  final bool isWriteProtected;
  final DateTime checkedAt;

  const DatabaseHealthReport({
    required this.status,
    required this.userMessage,
    required this.tableCounts,
    required this.findings,
    required this.unexpectedEmptyDetected,
    required this.isWriteProtected,
    required this.checkedAt,
  });
}

class DatabaseDiagnosticReport {
  final String appVersion;
  final int schemaVersion;
  final String databaseFilename;
  final int? databaseSizeBytes;
  final String? databaseCreatedAt;
  final String? lastSuccessfulMigration;
  final String? lastSuccessfulBackup;
  final DatabaseHealthStatus healthStatus;
  final Map<String, int> tableRecordCounts;
  final List<DatabaseFailureEntry> recentFailures;
  final DateTime generatedAt;

  const DatabaseDiagnosticReport({
    required this.appVersion,
    required this.schemaVersion,
    required this.databaseFilename,
    required this.databaseSizeBytes,
    required this.databaseCreatedAt,
    required this.lastSuccessfulMigration,
    required this.lastSuccessfulBackup,
    required this.healthStatus,
    required this.tableRecordCounts,
    required this.recentFailures,
    required this.generatedAt,
  });

  Map<String, dynamic> toMap() => {
        'generatedAt': generatedAt.toIso8601String(),
        'appVersion': appVersion,
        'databaseSchemaVersion': schemaVersion,
        'databaseFilename': databaseFilename,
        'databaseSizeBytes': databaseSizeBytes,
        'databaseCreatedAt': databaseCreatedAt,
        'lastSuccessfulMigration': lastSuccessfulMigration,
        'lastSuccessfulBackup': lastSuccessfulBackup,
        'healthStatus': healthStatus.name,
        'tableRecordCounts': tableRecordCounts,
        'recentFailures': recentFailures.map((f) => f.toMap()).toList(),
      };

  String toJsonString() => const JsonEncoder.withIndent('  ').convert(toMap());
}

/// Centralized database protection, health monitoring, and privacy-safe diagnostics.
class DatabaseProtectionService {
  static const List<String> requiredTables = [
    DbTables.accounts,
    DbTables.categories,
    DbTables.transactions,
    DbTables.transfers,
    DbTables.recurringTransactions,
    DbTables.reminders,
    'app_settings',
  ];

  static const String _keyDbIdentity = 'db_identity_uuid';
  static const String _keyDbCreatedAt = 'db_created_at';
  static const String _keySchemaVersion = 'db_schema_version';
  static const String _keyLastMigration = 'db_last_successful_migration';
  static const String _keyLastBackup = 'db_last_successful_backup';
  static const String _keyLastTxCount = 'last_known_tx_count';
  static const String _keyLastAccountCount = 'last_known_account_count';
  static const String _keyLastDbSize = 'last_known_db_size';

  final List<DatabaseFailureEntry> _recentFailures = [];

  List<DatabaseFailureEntry> get recentFailures => List.unmodifiable(_recentFailures);

  void recordFailure({required String phase, required String summary}) {
    final sanitized = _sanitizeSummary(summary);
    _recentFailures.add(
      DatabaseFailureEntry(
        timestamp: DateTime.now().toIso8601String(),
        phase: phase,
        summary: sanitized,
      ),
    );
    if (_recentFailures.length > 20) {
      _recentFailures.removeAt(0);
    }
    AppLogger.log('KALS_DB_PROTECTION', '[$phase] $sanitized');
  }

  String _sanitizeSummary(String raw) {
    final firstLine = raw.split('\n').first.trim();
    if (firstLine.length > 180) {
      return '${firstLine.substring(0, 177)}...';
    }
    return firstLine;
  }

  /// Ensures stable database identity and creation metadata exist without overwriting existing values.
  Future<void> ensureIdentityAndMetadata(Database db) async {
    final existingId = await _getSetting(db, _keyDbIdentity);
    if (existingId == null || existingId.isEmpty) {
      await _setSetting(db, _keyDbIdentity, IdGenerator.uuid());
    }
    final existingCreatedAt = await _getSetting(db, _keyDbCreatedAt);
    if (existingCreatedAt == null || existingCreatedAt.isEmpty) {
      await _setSetting(db, _keyDbCreatedAt, DateTime.now().toIso8601String());
    }
    await _setSetting(db, _keySchemaVersion, AppConstants.databaseVersion.toString());
  }

  Future<void> recordSuccessfulMigration(Database db, int fromVersion, int toVersion) async {
    await _setSetting(
      db,
      _keyLastMigration,
      'v$fromVersion->v$toVersion@${DateTime.now().toIso8601String()}',
    );
    await _setSetting(db, _keySchemaVersion, toVersion.toString());
  }

  Future<void> recordSuccessfulBackup(Database db) async {
    await _setSetting(db, _keyLastBackup, DateTime.now().toIso8601String());
  }

  /// Returns missing required table names, if any.
  Future<List<String>> findMissingRequiredTables(Database db) async {
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    final existing = rows
        .map((r) => r['name']?.toString() ?? '')
        .where((n) => n.isNotEmpty)
        .toSet();
    return requiredTables.where((t) => !existing.contains(t)).toList();
  }

  /// Atomically copies an on-disk SQLite database (plus WAL/SHM sidecars if present)
  /// to `<dbPath>.<label>.bak` via a temporary file rename.
  Future<File?> createAtomicFileSnapshot(String dbPath, String label) async {
    final source = File(dbPath);
    if (!await source.exists() || await source.length() == 0) {
      return null;
    }

    final safeLabel = label.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final targetPath = '$dbPath.$safeLabel.bak';
    final tempPath = '$targetPath.tmp';

    final tempFile = File(tempPath);
    await source.copy(tempPath);
    if (!await tempFile.exists() || await tempFile.length() == 0) {
      throw const FileSystemException('Snapshot verification failed: empty temporary file');
    }

    final targetFile = File(targetPath);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    final published = await tempFile.rename(targetPath);

    for (final suffix in const ['-wal', '-shm']) {
      final sidecar = File('$dbPath$suffix');
      if (await sidecar.exists()) {
        final sidecarTmp = '$targetPath$suffix.tmp';
        await sidecar.copy(sidecarTmp);
        final sidecarTarget = File('$targetPath$suffix');
        if (await sidecarTarget.exists()) {
          await sidecarTarget.delete();
        }
        await File(sidecarTmp).rename('$targetPath$suffix');
      }
    }

    return published;
  }

  /// Validates an on-disk SQLite backup file by opening it read-only and running PRAGMA quick_check.
  Future<bool> validateSqliteBackupFile(String backupPath) async {
    Database? db;
    try {
      final file = File(backupPath);
      if (!await file.exists() || await file.length() == 0) {
        return false;
      }
      db = await openReadOnlyDatabase(backupPath);
      final quick = await db.rawQuery('PRAGMA quick_check');
      final ok = quick.isNotEmpty && quick.first.values.first?.toString() == 'ok';
      if (!ok) return false;
      final missing = await findMissingRequiredTables(db);
      return missing.isEmpty;
    } catch (e) {
      recordFailure(phase: 'backup_validation', summary: e.toString());
      return false;
    } finally {
      await db?.close();
    }
  }

  /// Runs a lightweight startup/maintenance health check against the active database.
  Future<DatabaseHealthReport> runHealthCheck(Database db, {String? dbPath}) async {
    final findings = <String>[];
    var status = DatabaseHealthStatus.healthy;
    var unexpectedEmpty = false;
    var writeProtected = false;

    final missingTables = await findMissingRequiredTables(db);
    if (missingTables.isNotEmpty) {
      status = DatabaseHealthStatus.critical;
      writeProtected = true;
      findings.add('Missing required tables: ${missingTables.join(', ')}');
    }

    try {
      final quick = await db.rawQuery('PRAGMA quick_check');
      final quickRes = quick.isNotEmpty ? quick.first.values.first?.toString() : null;
      if (quickRes != 'ok') {
        status = DatabaseHealthStatus.critical;
        writeProtected = true;
        findings.add('SQLite quick_check failed: $quickRes');
      }
    } catch (e) {
      status = DatabaseHealthStatus.critical;
      writeProtected = true;
      findings.add('Database readability error');
      recordFailure(phase: 'health_check', summary: e.toString());
    }

    final counts = await collectTableCounts(db);

    if (missingTables.isEmpty) {
      try {
        final fkCheck = await db.rawQuery('PRAGMA foreign_key_check');
        if (fkCheck.isNotEmpty) {
          if (status == DatabaseHealthStatus.healthy) {
            status = DatabaseHealthStatus.warning;
          }
          findings.add('Foreign key reference mismatch detected (${fkCheck.length} rows)');
        }
      } catch (e) {
        if (status == DatabaseHealthStatus.healthy) {
          status = DatabaseHealthStatus.warning;
        }
        findings.add('Foreign key check could not complete');
      }

      try {
        final invalidTx = await db.rawQuery(
          'SELECT COUNT(*) AS cnt FROM ${DbTables.transactions} WHERE ${DbColumns.amount} <= 0',
        );
        final invalidTr = await db.rawQuery(
          'SELECT COUNT(*) AS cnt FROM ${DbTables.transfers} WHERE ${DbColumns.amount} <= 0 OR ${DbColumns.fromAccountId} = ${DbColumns.toAccountId}',
        );
        final invalidTxCnt = (invalidTx.first['cnt'] as num?)?.toInt() ?? 0;
        final invalidTrCnt = (invalidTr.first['cnt'] as num?)?.toInt() ?? 0;
        if (invalidTxCnt > 0 || invalidTrCnt > 0) {
          if (status == DatabaseHealthStatus.healthy) {
            status = DatabaseHealthStatus.warning;
          }
          findings.add('Invalid transaction or transfer amount/account relationship detected');
        }
      } catch (_) {}
    }

    // Compare against previously validated counts
    final prevTx = int.tryParse(await _getSetting(db, _keyLastTxCount) ?? '') ?? 0;
    final prevAcc = int.tryParse(await _getSetting(db, _keyLastAccountCount) ?? '') ?? 0;
    final currentTx = counts[DbTables.transactions] ?? 0;
    final currentAcc = counts[DbTables.accounts] ?? 0;

    if ((prevTx > 0 && currentTx == 0) || (prevAcc > 0 && currentAcc == 0)) {
      unexpectedEmpty = true;
      writeProtected = true;
      status = DatabaseHealthStatus.critical;
      findings.add('Unexpected empty database detected (previous tx=$prevTx, accounts=$prevAcc)');
    } else {
      if (currentTx > 0) {
        await _setSetting(db, _keyLastTxCount, currentTx.toString());
      }
      if (currentAcc > 0) {
        await _setSetting(db, _keyLastAccountCount, currentAcc.toString());
      }
    }

    if (dbPath != null) {
      try {
        final f = File(dbPath);
        if (await f.exists()) {
          final size = await f.length();
          final prevSize = int.tryParse(await _getSetting(db, _keyLastDbSize) ?? '') ?? 0;
          if (prevSize > 16384 && size < (prevSize * 0.25)) {
            if (status == DatabaseHealthStatus.healthy) {
              status = DatabaseHealthStatus.warning;
            }
            findings.add('Unexpected database size drop ($prevSize -> $size bytes)');
          }
          if (currentTx > 0) {
            await _setSetting(db, _keyLastDbSize, size.toString());
          }
        }
      } catch (_) {}
    }

    final userMessage = switch (status) {
      DatabaseHealthStatus.healthy => 'Database is healthy.',
      DatabaseHealthStatus.warning => 'Database migration requires attention.',
      DatabaseHealthStatus.critical => unexpectedEmpty
          ? 'Unexpected database detected. Database recovery is available.'
          : 'Database integrity check failed. Database recovery is available.',
    };

    return DatabaseHealthReport(
      status: status,
      userMessage: userMessage,
      tableCounts: counts,
      findings: findings,
      unexpectedEmptyDetected: unexpectedEmpty,
      isWriteProtected: writeProtected,
      checkedAt: DateTime.now(),
    );
  }

  Future<Map<String, int>> collectTableCounts(Database db) async {
    final result = <String, int>{};
    for (final table in const [
      DbTables.accounts,
      DbTables.categories,
      DbTables.transactions,
      DbTables.transfers,
      DbTables.recurringTransactions,
      DbTables.reminders,
    ]) {
      try {
        final res = await db.rawQuery('SELECT COUNT(*) AS cnt FROM $table');
        result[table] = (res.first['cnt'] as num?)?.toInt() ?? 0;
      } catch (_) {
        result[table] = -1;
      }
    }
    return result;
  }

  /// Builds a privacy-safe diagnostic report (no transaction descriptions, names, or balances).
  Future<DatabaseDiagnosticReport> buildDiagnosticReport(
    Database db, {
    String? dbPath,
    DatabaseHealthReport? healthReport,
  }) async {
    final health = healthReport ?? await runHealthCheck(db, dbPath: dbPath);
    int? sizeBytes;
    if (dbPath != null) {
      try {
        final f = File(dbPath);
        if (await f.exists()) {
          sizeBytes = await f.length();
        }
      } catch (_) {}
    }

    final userVersionRes = await db.rawQuery('PRAGMA user_version');
    final schemaVersion = (userVersionRes.first['user_version'] as num?)?.toInt() ??
        AppConstants.databaseVersion;

    return DatabaseDiagnosticReport(
      appVersion: AppConstants.appVersion,
      schemaVersion: schemaVersion,
      databaseFilename: dbPath != null ? p.basename(dbPath) : AppConstants.databaseName,
      databaseSizeBytes: sizeBytes,
      databaseCreatedAt: await _getSetting(db, _keyDbCreatedAt),
      lastSuccessfulMigration: await _getSetting(db, _keyLastMigration),
      lastSuccessfulBackup: await _getSetting(db, _keyLastBackup),
      healthStatus: health.status,
      tableRecordCounts: health.tableCounts,
      recentFailures: recentFailures,
      generatedAt: DateTime.now(),
    );
  }

  Future<File> exportDiagnosticReport(Database db, {String? dbPath}) async {
    final report = await buildDiagnosticReport(db, dbPath: dbPath);
    final stamp = DateFormatter.formatBackupStamp(DateTime.now());
    final fileName = 'Kals_Diagnostics_$stamp.json';
    return StorageHelper.saveToPublicDownloads(
      bytes: utf8.encode(report.toJsonString()),
      fileName: fileName,
      mimeType: 'application/json',
    );
  }

  Future<String?> _getSetting(Database db, String key) async {
    try {
      final res = await db.query(
        'app_settings',
        where: 'key = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (res.isNotEmpty) {
        return res.first['value']?.toString();
      }
    } catch (_) {}
    return null;
  }

  Future<void> _setSetting(Database db, String key, String value) async {
    try {
      await db.insert(
        'app_settings',
        {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }
}
