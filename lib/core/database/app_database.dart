import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' hide DatabaseException;
import '../constants/app_constants.dart';
import '../error/exceptions.dart';
import '../utilities/app_logger.dart';
import 'database_migrations.dart';
import 'database_protection_service.dart';
import 'tables.dart';

class AppDatabase {
  static AppDatabase? _instance;
  Database? _customDb;
  final DatabaseProtectionService protection = DatabaseProtectionService();

  bool _unexpectedEmptyDatabaseDetected = false;
  bool _isWriteProtected = false;
  String? _initializationError;
  DatabaseHealthReport? _latestHealthReport;

  /// True if the database opened with 0 transactions despite previously recorded transactions.
  bool get unexpectedEmptyDatabaseDetected => _unexpectedEmptyDatabaseDetected;

  /// True if database integrity/health is compromised and risky writes should be halted.
  bool get isWriteProtected => _isWriteProtected;

  /// User-facing initialization failure message if opening the database failed.
  String? get initializationError => _initializationError;

  /// Most recent startup/maintenance health check report.
  DatabaseHealthReport? get latestHealthReport => _latestHealthReport;

  AppDatabase._();

  AppDatabase.withDatabase(Database db) {
    _customDb = db;
  }

  static AppDatabase get instance {
    _instance ??= AppDatabase._();
    return _instance!;
  }

  static void setTestInstance(AppDatabase? testInstance) {
    _instance = testInstance;
  }

  /// Initialize sqflite for mobile / desktop
  static void initializeFfiIfRequired() {}

  static Database? _database;

  Future<Database> get database async {
    if (_customDb != null && _customDb!.isOpen) {
      return _customDb!;
    }
    if (_database != null && _database!.isOpen) {
      return _database!;
    }
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    try {
      initializeFfiIfRequired();
      String dbPath;
      if (Platform.isAndroid || Platform.isIOS) {
        dbPath = await getDatabasesPath();
      } else {
        final docDir = await getApplicationDocumentsDirectory();
        dbPath = docDir.path;
      }

      final fullPath = p.join(dbPath, AppConstants.databaseName);
      final existingFile = File(fullPath);
      final existedNonEmpty = await existingFile.exists() && await existingFile.length() > 0;

      // Preserve a safety snapshot of any existing non-empty database before opening/upgrading
      if (existedNonEmpty) {
        await createSafetySnapshot('pre_open', dbFilePath: fullPath);
      }

      return await openDatabase(
        fullPath,
        version: AppConstants.databaseVersion,
        onConfigure: (db) async {
          // Strictly enforce foreign keys
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: DatabaseMigrations.onCreate,
        onUpgrade: (db, oldVersion, newVersion) async {
          if (existedNonEmpty) {
            await createSafetySnapshot(
              'pre_migration_v${oldVersion}_to_v$newVersion',
              dbFilePath: fullPath,
            );
          }
          try {
            await DatabaseMigrations.onUpgrade(db, oldVersion, newVersion);
            final missing = await protection.findMissingRequiredTables(db);
            if (missing.isNotEmpty) {
              throw DatabaseException(
                'Migration v$oldVersion->v$newVersion left missing tables: ${missing.join(', ')}',
              );
            }
            await protection.recordSuccessfulMigration(db, oldVersion, newVersion);
          } catch (e) {
            protection.recordFailure(
              phase: 'migration',
              summary: 'v$oldVersion->v$newVersion failed: $e',
            );
            rethrow;
          }
        },
        onOpen: (db) async {
          if (existedNonEmpty) {
            final missingCore = await protection.findMissingRequiredTables(db);
            if (missingCore.isNotEmpty) {
              protection.recordFailure(
                phase: 'init',
                summary: 'Existing database missing required tables: ${missingCore.join(', ')}',
              );
              _isWriteProtected = true;
              throw DatabaseException(
                'Existing database is missing required tables (${missingCore.join(', ')}). Preserved for recovery.',
              );
            }
          }

          // Ensure audit log table and indexes exist on existing app databases safely
          await db.execute('''
            CREATE TABLE IF NOT EXISTS ${DbTables.transactionAuditLogs} (
              ${DbColumns.id} TEXT PRIMARY KEY,
              ${DbColumns.transactionId} TEXT NOT NULL,
              ${DbColumns.operation} TEXT NOT NULL,
              ${DbColumns.amount} INTEGER NOT NULL,
              ${DbColumns.accountId} TEXT NOT NULL,
              ${DbColumns.categoryId} TEXT,
              ${DbColumns.date} INTEGER NOT NULL,
              ${DbColumns.description} TEXT NOT NULL,
              ${DbColumns.notes} TEXT,
              ${DbColumns.changedAt} INTEGER NOT NULL
            )
          ''');
          await db.execute('CREATE INDEX IF NOT EXISTS idx_audit_logs_tx ON ${DbTables.transactionAuditLogs} (${DbColumns.transactionId}, ${DbColumns.changedAt} ASC)');

          // Safely ensure receipt_path column exists in transactions and transfers
          try {
            await db.execute('ALTER TABLE ${DbTables.transactions} ADD COLUMN ${DbColumns.receiptPath} TEXT');
          } catch (_) {}
          try {
            await db.execute('ALTER TABLE ${DbTables.transfers} ADD COLUMN ${DbColumns.receiptPath} TEXT');
          } catch (_) {}

          // Safely ensure reminders table exists
          await db.execute('''
            CREATE TABLE IF NOT EXISTS ${DbTables.reminders} (
              ${DbColumns.id} TEXT PRIMARY KEY,
              ${DbColumns.name} TEXT NOT NULL,
              ${DbColumns.frequency} TEXT NOT NULL,
              ${DbColumns.date} TEXT NOT NULL,
              ${DbColumns.time} TEXT NOT NULL,
              ${DbColumns.comment} TEXT,
              ${DbColumns.isEnabled} INTEGER NOT NULL DEFAULT 1,
              ${DbColumns.createdAt} TEXT NOT NULL,
              ${DbColumns.updatedAt} TEXT NOT NULL
            )
          ''');

          // Safely ensure recurring payment reminder columns exist
          try {
            await db.execute('ALTER TABLE ${DbTables.recurringTransactions} ADD COLUMN ${DbColumns.remindMe} INTEGER NOT NULL DEFAULT 0');
          } catch (_) {}
          try {
            await db.execute('ALTER TABLE ${DbTables.recurringTransactions} ADD COLUMN ${DbColumns.reminderLeadDays} INTEGER NOT NULL DEFAULT 0');
          } catch (_) {}

          // Reconcile and safely link any legacy unlinked category strings
          await DatabaseMigrations.reconcileLegacyCategories(db);

          // Store stable identity/metadata and run lightweight startup health check
          await protection.ensureIdentityAndMetadata(db);
          final health = await protection.runHealthCheck(db, dbPath: fullPath);
          _latestHealthReport = health;
          _unexpectedEmptyDatabaseDetected = health.unexpectedEmptyDetected;
          _isWriteProtected = health.isWriteProtected;
          _initializationError = null;
        },
      );
    } catch (e, stack) {
      protection.recordFailure(phase: 'init', summary: e.toString());
      _initializationError = 'Unable to safely open financial database. Your existing file has been preserved for recovery.';
      _isWriteProtected = true;
      throw DatabaseException('Failed to initialize database: $e', stack);
    }
  }

  /// Creates a local file-system safety snapshot of the SQLite database (and WAL/SHM if present).
  Future<void> createSafetySnapshot(String label, {String? dbFilePath}) async {
    if (_customDb != null) return;
    try {
      final path = dbFilePath ?? await getDatabasePath();
      await protection.createAtomicFileSnapshot(path, label);
    } catch (e) {
      AppLogger.log('KALS_DB_SAFETY', 'Non-fatal safety snapshot skipped ($label): $e');
    }
  }

  /// Close and reset the database instance (e.g. before restore)
  Future<void> close() async {
    if (_database != null && _database!.isOpen) {
      await _database!.close();
      _database = null;
    }
  }

  /// Get absolute path to the database file
  Future<String> getDatabasePath() async {
    initializeFfiIfRequired();
    if (Platform.isAndroid || Platform.isIOS) {
      final dbDir = await getDatabasesPath();
      return p.join(dbDir, AppConstants.databaseName);
    } else {
      final docDir = await getApplicationDocumentsDirectory();
      return p.join(docDir.path, AppConstants.databaseName);
    }
  }

  /// Get persistent setting by key
  Future<String?> getSetting(String key) async {
    try {
      final db = await database;
      final res = await db.query('app_settings', where: 'key = ?', whereArgs: [key], limit: 1);
      if (res.isNotEmpty) {
        return res.first['value'] as String?;
      }
    } catch (_) {}
    return null;
  }

  /// Set persistent setting by key
  Future<void> setSetting(String key, String value) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }
}

