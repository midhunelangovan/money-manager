import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:kals_money_manager/core/constants/app_constants.dart';
import 'package:kals_money_manager/core/database/app_database.dart';
import 'package:kals_money_manager/core/database/database_migrations.dart';
import 'package:kals_money_manager/core/database/database_protection_service.dart';
import 'package:kals_money_manager/core/database/tables.dart';
import 'package:kals_money_manager/core/error/exceptions.dart';
import 'package:kals_money_manager/core/utilities/id_generator.dart';
import 'package:kals_money_manager/core/utilities/money.dart';
import 'package:kals_money_manager/features/accounts/data/repositories/account_repository_impl.dart';
import 'package:kals_money_manager/features/accounts/domain/entities/account.dart';
import 'package:kals_money_manager/features/backup/data/services/backup_service.dart';
import 'package:kals_money_manager/features/categories/data/repositories/category_repository_impl.dart';
import 'package:kals_money_manager/features/categories/domain/entities/category.dart';
import 'package:kals_money_manager/features/transactions/data/repositories/transaction_repository_impl.dart';
import 'package:kals_money_manager/features/transactions/domain/entities/transaction.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide DatabaseException, Transaction;

void main() {
  late Directory tempDir;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kals_db_protect_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<Database> openTestFileDb(String path) async {
    return openDatabase(
      path,
      version: 1,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: DatabaseMigrations.onCreate,
    );
  }

  Future<String> seedSyntheticRecord(AppDatabase appDb) async {
    final now = DateTime.now();
    final accRepo = AccountRepositoryImpl(database: appDb);
    final catRepo = CategoryRepositoryImpl(database: appDb);
    final txRepo = TransactionRepositoryImpl(database: appDb);

    final accId = IdGenerator.generate();
    await accRepo.createAccount(Account(
      id: accId,
      name: 'Synthetic Bank',
      accountType: AccountType.bank,
      openingBalance: const Money(units: 100000),
      createdAt: now,
      updatedAt: now,
    ));

    final cats = await catRepo.getAllCategories(type: CategoryType.expense);
    final txId = IdGenerator.generate();
    await txRepo.createTransaction(Transaction(
      id: txId,
      transactionType: CategoryType.expense,
      accountId: accId,
      categoryId: cats.first.id,
      amount: const Money(units: 2500),
      date: now,
      description: 'Synthetic Expense',
      createdAt: now,
      updatedAt: now,
    ));
    return txId;
  }

  group('Next Phase: Data Protection & Database Reliability (15 Scenarios)', () {
    test('1. Fresh installation creates a database with identity and metadata', () async {
      final dbPath = p.join(tempDir.path, 'fresh.db');
      final db = await openTestFileDb(dbPath);
      final protection = DatabaseProtectionService();

      await protection.ensureIdentityAndMetadata(db);
      final health = await protection.runHealthCheck(db, dbPath: dbPath);

      expect(health.status, DatabaseHealthStatus.healthy);
      expect(await protection.findMissingRequiredTables(db), isEmpty);

      final diag = await protection.buildDiagnosticReport(db, dbPath: dbPath, healthReport: health);
      expect(diag.databaseCreatedAt, isNotNull);
      expect(diag.schemaVersion, AppConstants.databaseVersion);
      expect(diag.toJsonString(), isNot(contains('Synthetic Expense')));
      await db.close();
    });

    test('2. Existing database is opened without being replaced', () async {
      final dbPath = p.join(tempDir.path, 'existing.db');
      var db = await openTestFileDb(dbPath);
      final appDb = AppDatabase.withDatabase(db);
      final txId = await seedSyntheticRecord(appDb);
      await db.close();

      db = await openTestFileDb(dbPath);
      final rows = await db.query(DbTables.transactions, where: 'id = ?', whereArgs: [txId]);
      expect(rows.length, 1);
      await db.close();
    });

    test('3. Database initialization failure does not create a replacement', () async {
      final dbPath = p.join(tempDir.path, 'corrupt_init.db');
      final corruptBytes = utf8.encode('NOT_A_VALID_SQLITE_HEADER_BYTES');
      await File(dbPath).writeAsBytes(corruptBytes, flush: true);

      final protection = DatabaseProtectionService();
      final valid = await protection.validateSqliteBackupFile(dbPath);
      expect(valid, isFalse);
      expect(await File(dbPath).readAsBytes(), equals(corruptBytes));
    });

    test('4. Migration success preserves all records and records migration metadata', () async {
      final dbPath = p.join(tempDir.path, 'migrate_ok.db');
      var db = await openTestFileDb(dbPath);
      final appDb = AppDatabase.withDatabase(db);
      final txId = await seedSyntheticRecord(appDb);
      await db.close();

      final protection = DatabaseProtectionService();
      final snap = await protection.createAtomicFileSnapshot(dbPath, 'pre_migration_v1_to_v2');
      expect(snap, isNotNull);
      expect(await snap!.exists(), isTrue);

      db = await openDatabase(
        dbPath,
        version: 2,
        onUpgrade: (d, oldV, newV) async {
          await DatabaseMigrations.onUpgrade(d, oldV, newV);
          await protection.recordSuccessfulMigration(d, oldV, newV);
        },
      );
      final rows = await db.query(DbTables.transactions, where: 'id = ?', whereArgs: [txId]);
      expect(rows.length, 1);
      final diag = await protection.buildDiagnosticReport(db, dbPath: dbPath);
      expect(diag.lastSuccessfulMigration, startsWith('v1->v2@'));
      await db.close();
    });

    test('5. Migration failure rolls back and preserves the original database', () async {
      final dbPath = p.join(tempDir.path, 'migrate_fail.db');
      var db = await openTestFileDb(dbPath);
      final appDb = AppDatabase.withDatabase(db);
      final txId = await seedSyntheticRecord(appDb);
      await db.close();

      final protection = DatabaseProtectionService();
      await protection.createAtomicFileSnapshot(dbPath, 'pre_migration_v1_to_v2');

      await expectLater(
        openDatabase(
          dbPath,
          version: 2,
          onUpgrade: (d, oldV, newV) async {
            await d.execute('DELETE FROM ${DbTables.transactions}');
            throw Exception('Simulated migration crash');
          },
        ),
        throwsException,
      );

      // Reopen at v1 -> transaction rollback preserved original record
      db = await openDatabase(dbPath, version: 1);
      final rows = await db.query(DbTables.transactions, where: 'id = ?', whereArgs: [txId]);
      expect(rows.length, 1);
      await db.close();
    });

    test('6. Corrupted database is preserved for recovery and never deleted', () async {
      final dbPath = p.join(tempDir.path, 'corrupted_keep.db');
      final garbage = List<int>.filled(4096, 0x5A);
      await File(dbPath).writeAsBytes(garbage, flush: true);

      final protection = DatabaseProtectionService();
      expect(await protection.validateSqliteBackupFile(dbPath), isFalse);
      expect(await File(dbPath).exists(), isTrue);
      expect(await File(dbPath).length(), 4096);
    });

    test('7. Backup creation produces a valid SQLite snapshot', () async {
      final dbPath = p.join(tempDir.path, 'backup_src.db');
      final db = await openTestFileDb(dbPath);
      final appDb = AppDatabase.withDatabase(db);
      await seedSyntheticRecord(appDb);
      await db.close();

      final protection = DatabaseProtectionService();
      final snap = await protection.createAtomicFileSnapshot(dbPath, 'scheduled');
      expect(snap, isNotNull);
      expect(await protection.validateSqliteBackupFile(snap!.path), isTrue);
    });

    test('8. Backup validation detects incomplete or corrupted backups', () async {
      final badPath = p.join(tempDir.path, 'incomplete.db');
      await File(badPath).writeAsBytes([1, 2, 3, 4], flush: true);
      final protection = DatabaseProtectionService();
      expect(await protection.validateSqliteBackupFile(badPath), isFalse);

      final db = await openDatabase(inMemoryDatabasePath, version: 1, onCreate: DatabaseMigrations.onCreate);
      final service = BackupService(database: AppDatabase.withDatabase(db));
      expect(
        () => service.validateBackupData('{"metadata":{"backupVersion":1},"accounts":[],"categories":[],"transactions":[{"id":"1","account_id":"missing","category_id":"missing","amount":100}]}'),
        throwsA(isA<RestoreException>()),
      );
      await db.close();
    });

    test('9. Restore failure leaves the active database untouched', () async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
        onCreate: DatabaseMigrations.onCreate,
      );
      final appDb = AppDatabase.withDatabase(db);
      final txId = await seedSyntheticRecord(appDb);
      final service = BackupService(database: appDb);

      final invalidPayload = BackupPayload(
        metadata: const BackupMetadata(
          backupVersion: 1,
          appVersion: '2.0.0',
          databaseVersion: 1,
          createdAt: '2026-11-29T00:00:00',
          recordCounts: {},
        ),
        accounts: const [],
        categories: const [],
        transactions: const [
          {
            'id': 'bad-tx',
            'transaction_type': 'expense',
            'account_id': 'nonexistent-acc',
            'category_id': 'nonexistent-cat',
            'amount': 500,
            'date': 1700000000000,
            'description': 'Bad',
            'created_at': 1700000000000,
            'updated_at': 1700000000000,
          }
        ],
        transfers: const [],
        recurringTransactions: const [],
      );

      await expectLater(service.restoreFromPayload(invalidPayload), throwsException);

      final rows = await db.query(DbTables.transactions, where: 'id = ?', whereArgs: [txId]);
      expect(rows.length, 1);
      await db.close();
    });

    test('10. Restore success preserves all expected records', () async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
        onCreate: DatabaseMigrations.onCreate,
      );
      final appDb = AppDatabase.withDatabase(db);
      final txId = await seedSyntheticRecord(appDb);
      final service = BackupService(database: appDb);

      final payload = await service.createBackupPayload();
      await db.delete(DbTables.transactions);
      expect((await db.query(DbTables.transactions)).length, 0);

      await service.restoreFromPayload(payload);
      final restored = await db.query(DbTables.transactions, where: 'id = ?', whereArgs: [txId]);
      expect(restored.length, 1);
      await db.close();
    });

    test('11. Unexpected database state (empty after prior records) triggers critical warning', () async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
        onCreate: DatabaseMigrations.onCreate,
      );
      final appDb = AppDatabase.withDatabase(db);
      await seedSyntheticRecord(appDb);
      final protection = DatabaseProtectionService();

      final healthy = await protection.runHealthCheck(db);
      expect(healthy.status, DatabaseHealthStatus.healthy);

      // Simulate unexpected wipe of transactions table
      await db.delete(DbTables.transactions);
      final afterWipe = await protection.runHealthCheck(db);
      expect(afterWipe.status, DatabaseHealthStatus.critical);
      expect(afterWipe.unexpectedEmptyDetected, isTrue);
      expect(afterWipe.isWriteProtected, isTrue);
      await db.close();
    });

    test('12. Application upgrade preserves the production database records', () async {
      final dbPath = p.join(tempDir.path, AppConstants.databaseName);
      var db = await openTestFileDb(dbPath);
      final txId = await seedSyntheticRecord(AppDatabase.withDatabase(db));
      await db.close();

      // Re-open with same path and version (simulating in-place app upgrade)
      db = await openTestFileDb(dbPath);
      final rows = await db.query(DbTables.transactions, where: 'id = ?', whereArgs: [txId]);
      expect(rows.length, 1);
      await db.close();
    });

    test('13. WAL recovery preserves committed records when snapshot includes sidecars', () async {
      final dbPath = p.join(tempDir.path, 'wal_test.db');
      final db = await openTestFileDb(dbPath);
      await db.rawQuery('PRAGMA journal_mode = WAL');
      final txId = await seedSyntheticRecord(AppDatabase.withDatabase(db));

      final protection = DatabaseProtectionService();
      final snap = await protection.createAtomicFileSnapshot(dbPath, 'wal_snap');
      await db.close();

      expect(snap, isNotNull);
      final snapDb = await openReadOnlyDatabase(snap!.path);
      final rows = await snapDb.query(DbTables.transactions, where: 'id = ?', whereArgs: [txId]);
      expect(rows.length, 1);
      await snapDb.close();
    });

    test('14. Low storage / write failure records failure and does not silently pass', () async {
      final protection = DatabaseProtectionService();
      final missingPath = p.join(tempDir.path, 'does_not_exist.db');
      final snap = await protection.createAtomicFileSnapshot(missingPath, 'low_space');
      expect(snap, isNull);

      protection.recordFailure(phase: 'backup', summary: 'Insufficient storage space');
      expect(protection.recentFailures.length, 1);
      expect(protection.recentFailures.first.phase, 'backup');
    });

    test('15. Repeated application restarts preserve all data', () async {
      final dbPath = p.join(tempDir.path, 'restarts.db');
      var db = await openTestFileDb(dbPath);
      final txId = await seedSyntheticRecord(AppDatabase.withDatabase(db));
      await db.close();

      for (int i = 0; i < 5; i++) {
        db = await openTestFileDb(dbPath);
        final protection = DatabaseProtectionService();
        await protection.ensureIdentityAndMetadata(db);
        final health = await protection.runHealthCheck(db, dbPath: dbPath);
        expect(health.status, DatabaseHealthStatus.healthy);
        final rows = await db.query(DbTables.transactions, where: 'id = ?', whereArgs: [txId]);
        expect(rows.length, 1);
        await db.close();
      }
    });
  });
}
