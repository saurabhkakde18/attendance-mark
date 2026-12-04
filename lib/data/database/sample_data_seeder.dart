import 'package:sqflite/sqflite.dart';

import '../../domain/models/company_settings.dart';
import 'app_database.dart';

/// Initializes default company settings without seeding any dummy employees or fake records.
class SampleDataSeeder {
  SampleDataSeeder._();

  static Future<void> seedIfEmpty(AppDatabase database) async {
    final settingsCount = Sqflite.firstIntValue(
          await database.db.rawQuery('SELECT COUNT(*) FROM company_settings'),
        ) ??
        0;
    if (settingsCount == 0) {
      await database.db.insert(
        'company_settings',
        CompanySettings.defaults().toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }
}
