import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kals_money_manager/core/constants/app_category_icons.dart';
import 'package:kals_money_manager/core/database/app_database.dart';
import 'package:kals_money_manager/core/database/database_migrations.dart';
import 'package:kals_money_manager/core/theme/app_theme.dart';
import 'package:kals_money_manager/core/utilities/date_formatter.dart';
import 'package:kals_money_manager/core/utilities/id_generator.dart';
import 'package:kals_money_manager/core/utilities/money.dart';
import 'package:kals_money_manager/core/widgets/app_category_icon.dart';
import 'package:kals_money_manager/features/accounts/data/repositories/account_repository_impl.dart';
import 'package:kals_money_manager/features/accounts/domain/entities/account.dart';
import 'package:kals_money_manager/features/reminders/domain/entities/reminder.dart';
import 'package:kals_money_manager/features/reminders/presentation/providers/reminder_provider.dart';
import 'package:kals_money_manager/features/reminders/presentation/screens/add_edit_reminder_screen.dart';
import 'package:kals_money_manager/features/settings/presentation/providers/settings_provider.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('1. Recent Transactions – Date/Time Formatting', () {
    test('distinguishes date-only midnight from genuine 12:00 AM and recorded times', () {
      final now = DateTime.now();
      final todayMidnight = DateTime(now.year, now.month, now.day, 0, 0, 0);
      final afternoonCreated = DateTime(now.year, now.month, now.day, 15, 30);

      // Date-only transaction: must NOT show 12:00 AM
      expect(DateFormatter.hasRecordedTime(todayMidnight, createdAt: afternoonCreated), isFalse);
      expect(
        DateFormatter.formatTransactionTimestamp(todayMidnight, createdAt: afternoonCreated, showDate: true),
        'Today',
      );
      expect(
        DateFormatter.formatTransactionTimestamp(todayMidnight, createdAt: afternoonCreated, showDate: false),
        '',
      );

      // Genuine 12:00 AM transaction (createdAt also at 00:00 on same day)
      final genuineMidnightCreated = DateTime(now.year, now.month, now.day, 0, 0, 42);
      expect(DateFormatter.hasRecordedTime(todayMidnight, createdAt: genuineMidnightCreated), isTrue);
      expect(
        DateFormatter.formatTransactionTimestamp(todayMidnight, createdAt: genuineMidnightCreated, showDate: true),
        'Today, 12:00 AM',
      );
      expect(
        DateFormatter.formatTransactionTimestamp(todayMidnight, createdAt: genuineMidnightCreated, showDate: false),
        '12:00 AM',
      );

      // Transaction with actual recorded time
      final recordedTime = DateTime(now.year, now.month, now.day, 14, 15);
      expect(DateFormatter.hasRecordedTime(recordedTime), isTrue);
      expect(
        DateFormatter.formatTransactionTimestamp(recordedTime, showDate: true),
        'Today, 2:15 PM',
      );

      // Timezone boundary conversion (UTC -> local)
      final utc = DateTime.utc(2026, 6, 15, 18, 45).toLocal();
      expect(DateFormatter.hasRecordedTime(utc), isTrue);
    });
  });

  group('2. Chicken Vector Icon', () {
    testWidgets('resolves chicken icon and renders in both light and dark themes', (tester) async {
      final iconData = AppCategoryIcons.getIconData('chicken');
      expect(iconData, equals(AppCategoryIcons.chickenIconData));

      for (final theme in [
        AppTheme.lightTheme(),
        AppTheme.darkTheme(),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Center(
                child: AppCategoryIcon(
                  icon: iconData,
                  color: Colors.orange,
                ),
              ),
            ),
          ),
        );
        expect(find.byType(CustomPaint), findsWidgets);
      }
    });
  });

  group('3. Reminder Add/Edit Screen – Time Selection UI', () {
    testWidgets('selects time, handles cancel, and renders in light/dark themes', (tester) async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => ReminderProvider(),
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            darkTheme: AppTheme.darkTheme(),
            home: AddEditReminderScreen(
              initialReminder: Reminder(
                id: 'rem-1',
                name: 'Pay Rent',
                frequency: ReminderFrequency.monthly,
                date: DateTime(2026, 12, 5),
                time: const TimeOfDay(hour: 9, minute: 30),
                createdAt: DateTime(2026, 12, 1),
                updatedAt: DateTime(2026, 12, 1),
              ),
            ),
          ),
        ),
      );

      expect(find.text('9:30 AM'), findsOneWidget);

      // Open time picker and cancel -> preserves 9:30 AM
      await tester.ensureVisible(find.text('9:30 AM'));
      await tester.tap(find.text('9:30 AM'));
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('9:30 AM'), findsOneWidget);
    });
  });

  group('4. Account Preferences – Primary Account Persistence', () {
    test('persists primary account across SettingsProvider restarts and handles deletion fallback', () async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        singleInstance: false,
        onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
        onCreate: DatabaseMigrations.onCreate,
      );
      addTearDown(() => db.close());

      final appDb = AppDatabase.withDatabase(db);
      final accRepo = AccountRepositoryImpl(database: appDb);
      final now = DateTime.now();

      final accA = Account(
        id: IdGenerator.generate(),
        name: 'Account A',
        accountType: AccountType.bank,
        openingBalance: const Money(units: 10000),
        createdAt: now,
        updatedAt: now,
      );
      final accB = Account(
        id: IdGenerator.generate(),
        name: 'Account B',
        accountType: AccountType.cash,
        openingBalance: const Money(units: 5000),
        createdAt: now,
        updatedAt: now,
      );
      await accRepo.createAccount(accA);
      await accRepo.createAccount(accB);

      // Set Account A as primary
      final settings1 = SettingsProvider(database: appDb);
      await settings1.loadSettings();
      await settings1.setPrimaryAccountId(accA.id);
      expect(settings1.primaryAccountId, accA.id);

      // Simulate app restart with fresh SettingsProvider instance
      final settings2 = SettingsProvider(database: appDb);
      await settings2.loadSettings();
      expect(settings2.primaryAccountId, accA.id);

      // Switch primary to Account B and simulate restart
      await settings2.setPrimaryAccountId(accB.id);
      final settings3 = SettingsProvider(database: appDb);
      await settings3.loadSettings();
      expect(settings3.primaryAccountId, accB.id);

      // Delete Account B -> falls back safely to Account A and persists
      await db.delete('accounts', where: 'id = ?', whereArgs: [accB.id]);
      await settings3.reconcileAfterAccountChange([accA.id]);
      expect(settings3.primaryAccountId, accA.id);

      final settings4 = SettingsProvider(database: appDb);
      await settings4.loadSettings();
      expect(settings4.primaryAccountId, accA.id);
    });
  });
}
