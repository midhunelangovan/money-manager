import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:kals_money_manager/core/constants/app_constants.dart';
import 'package:kals_money_manager/features/backup/data/services/google_drive_backup_client.dart';

void main() {
  group('Mandatory Production In-Place Upgrade Compatibility', () {
    test('preserves production applicationId and signing configuration', () {
      final gradleFile = File('android/app/build.gradle.kts');
      expect(gradleFile.existsSync(), isTrue);
      final content = gradleFile.readAsStringSync();

      expect(content, contains('applicationId = "com.kals.kals_money_manager"'));
      expect(content, isNot(contains('com.kals.kals_money_manager.dev')));
      expect(content, contains('signingConfig = signingConfigs.getByName("debug")'));
    });

    test('maintains monotonic versionCode > 20000 and matching AppConstants.appVersion', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$', multiLine: true)
          .firstMatch(pubspec);
      expect(match, isNotNull);

      final versionName = match!.group(1)!;
      final versionCode = int.parse(match.group(2)!);

      expect(versionName, AppConstants.appVersion);
      expect(versionCode, greaterThan(20000));
    });

    test('preserves production V2 database filename and schema compatibility', () {
      expect(AppConstants.databaseName, 'kals_money_manager_v2.db');
      expect(AppConstants.databaseVersion, 1);
      expect(AppConstants.backupSchemaVersion, 1);
    });

    test('configures Web OAuth serverClientId and drive.appdata scope without client secrets', () {
      expect(GoogleDriveBackupClient.googleServerClientId, isNotEmpty);
      expect(
        GoogleDriveBackupClient.googleServerClientId,
        endsWith('.apps.googleusercontent.com'),
      );
      expect(
        GoogleDriveBackupClient.driveAppDataScope,
        'https://www.googleapis.com/auth/drive.appdata',
      );

      final clientSource = File(
        'lib/features/backup/data/services/google_drive_backup_client.dart',
      ).readAsStringSync();
      expect(clientSource, contains('serverClientId: serverClientId'));
      expect(clientSource, isNot(contains('GOCSPX-')));
      expect(clientSource, isNot(contains('client_secret')));
    });
  });
}
