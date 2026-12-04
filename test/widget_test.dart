import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:attendence_mark/app.dart';
import 'package:attendence_mark/app_services.dart';
import 'package:attendence_mark/data/database/app_database.dart';

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 60; i++) {
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
  }
}

void main() {
  sqfliteFfiInit();

  testWidgets(
    'Clean app: first-run Admin setup (no email/phone), manual profile edit, punch IN/OUT, and 5-tab navigation',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      late AppDatabase db;
      late AppServices services;

      await tester.runAsync(() async {
        db = await AppDatabase.openWithFactory(databaseFactoryFfi);
        services = await AppServices.initialize(
          customDatabase: db,
          seedSampleData: true,
        );
      });

      await tester.pumpWidget(AttendenceMarkApp(services: services));
      final setupBtn = find.byKey(const Key('setup_admin_button'));
      await _pumpUntilFound(tester, setupBtn);

      // Fresh app starts with First-Time Admin Setup (no dummy data, no email/phone)
      expect(find.text('First-Time Admin Setup'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Full Name'),
        'Admin User',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password (min 6 characters)'),
        'admin123',
      );
      await tester.ensureVisible(setupBtn);
      await tester.tap(setupBtn);

      // Home dashboard renders with MARK IN button
      final punchBtn = find.byKey(const Key('home_punch_button'));
      await _pumpUntilFound(tester, punchBtn);
      expect(punchBtn, findsOneWidget);
      expect(find.text('MARK IN'), findsOneWidget);

      // Tap MARK IN -> transitions to MARK OUT and starts live timer
      await tester.tap(punchBtn);
      await _pumpUntilFound(tester, find.text('MARK OUT'));
      expect(find.text('MARK OUT'), findsOneWidget);

      // Tap MARK OUT -> closes session and stops timer
      await tester.tap(punchBtn);
      await _pumpUntilFound(tester, find.text('MARK IN'));
      expect(find.text('MARK IN'), findsOneWidget);

      // Navigate across bottom tabs: Attendance, Calendar, Salary, Profile
      await tester.tap(find.text('Attendance'));
      await _pumpUntilFound(tester, find.text('Attendance & Leaves'));

      await tester.tap(find.text('Calendar'));
      await _pumpUntilFound(tester, find.text('Attendance Calendar'));

      await tester.tap(find.text('Salary'));
      await _pumpUntilFound(tester, find.text('Salary & Payslips'));

      await tester.tap(find.text('Profile'));
      await _pumpUntilFound(tester, find.text('Profile & Settings'));

      // Manually enter Address & Email in Profile & Settings
      final editBtn = find.byKey(const Key('profile_edit_details_btn'));
      await tester.ensureVisible(editBtn);
      await tester.tap(editBtn);
      await _pumpUntilFound(tester, find.byKey(const Key('profile_edit_email')));

      await tester.enterText(
        find.byKey(const Key('profile_edit_email')),
        'owner@mybiz.com',
      );
      await tester.enterText(
        find.byKey(const Key('profile_edit_address')),
        '45 Main Street, Pune',
      );
      await tester.ensureVisible(find.byKey(const Key('profile_save_button')));
      await tester.tap(find.byKey(const Key('profile_save_button')));
      await _pumpUntilFound(tester, find.text('owner@mybiz.com'));
      expect(find.text('45 Main Street, Pune'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(() async {
        services.dispose();
        await db.close();
      });
    },
  );
}
