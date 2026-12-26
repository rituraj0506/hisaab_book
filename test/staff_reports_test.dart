// Employee panel, Feature 9: Download reports for an employee. The lender's page with three
// reports, of the assigned borrowers, without the loan balance and the dealer.
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/auth/data/auth_repository_impl.dart';
import 'package:hisabbook/features/auth/presentation/cubits/auth_cubit.dart';
import 'package:hisabbook/features/reports/data/models/statement_models.dart';
import 'package:hisabbook/features/reports/export/report_tables.dart';
import 'package:hisabbook/features/reports/presentation/pages/report_pdf_page.dart';
import 'package:hisabbook/features/staff/data/staff_repository_impl.dart';
import 'package:hisabbook/features/staff/domain/staff_repository.dart';
import 'package:hisabbook/features/staff/presentation/pages/staff_home_page.dart';
import 'package:pdf/widgets.dart' as pw;

import 'employees_test.dart' show ok;
import 'helpers/fake_adapter.dart';
import 'kamai_test.dart' show sampleStatementJson;
import 'staff_test.dart' show StaffServer;

void main() {
  late FakeAdapter adapter;
  late StaffRepositoryImpl staff;
  late SecureStorage storage;
  late DioClient client;
  (int, Map<String, dynamic>)? fail;

  setUp(() {
    fail = null;
    FlutterSecureStorage.setMockInitialValues({});
    final server = StaffServer();
    server.on = {...server.on, 'downloadReports': true};
    adapter = FakeAdapter((o) {
      if (o.path != '/staff/reports') return server.call(o);
      if (fail != null) return fail!;
      final type = ReportType.values.firstWhere(
        (t) => t.api == o.queryParameters['type'],
      );
      return ok({'statement': sampleStatementJson(type)});
    });
    storage = SecureStorage();
    client = DioClient(
      storage: storage,
      dio: Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter,
    );
    staff = StaffRepositoryImpl(client);
  });

  Map<String, dynamic> asked() => adapter.requests
      .lastWhere((r) => r.path == '/staff/reports')
      .queryParameters;

  void phone(WidgetTester tester, {double letters = 1}) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    tester.platformDispatcher.textScaleFactorTestValue = letters;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  late List<String> shared;
  Future<void> pumpPage(WidgetTester tester) async {
    phone(tester);
    shared = [];
    pw.Font font(String f) => pw.Font.ttf(
      ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync()),
    );
    // No ReportsRepository here: the lender's API must not be needed.
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: ReportPdfPage.staff(
          lender: 'Suresh Kumar',
          lenderMobile: '9876543210',
          staffStatement: staff.statement,
          today: DateTime(2027, 1, 20),
          fonts: () async => (
            regular: font('Roboto-Regular.ttf'),
            bold: font('Roboto-Bold.ttf'),
          ),
          share: (bytes, name, format) async => shared.add(name),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(
      f,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> make(WidgetTester tester) async {
    final before = shared.length;
    await tester.runAsync(() async {
      await tester.tap(find.textContaining('and share'));
      for (var i = 0; i < 50 && shared.length == before; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
  }

  testWidgets('home: the tile opens the page', (tester) async {
    phone(tester, letters: 1.3);
    await tester.pumpWidget(
      RepositoryProvider<StaffRepository>.value(
        value: staff,
        child: BlocProvider(
          create: (_) =>
              AuthCubit(AuthRepositoryImpl(client: client, storage: storage)),
          child: MaterialApp(
            theme: AppTheme.light,
            home: const StaffHomePage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Download reports'));
    expect(find.byType(ReportPdfPage), findsOneWidget);
    expect(find.text('Of the borrowers assigned to you.'), findsOneWidget);
  });

  testWidgets('three reports only, and no "Assigned to" filter', (
    tester,
  ) async {
    await pumpPage(tester);
    for (final t in ReportType.values) {
      expect(
        find.text(t.title, skipOffstage: false),
        ReportType.staff.contains(t) ? findsOneWidget : findsNothing,
        reason: t.title,
      );
    }
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('Assigned to'), findsNothing);
  });

  testWidgets('PDF; dates stop at the end of this month', (tester) async {
    await pumpPage(tester);
    await tap(tester, find.byKey(const ValueKey('report-range-thisYear')));
    await tap(tester, find.byKey(const ValueKey('report-show-unpaid')));
    await make(tester);
    expect(asked(), {
      'type': 'expected',
      'from': '2027-01-01',
      'to': '2027-01-31',
      'show': 'unpaid',
    });
    expect(shared, ['akfinance_expected_2027-01-20.pdf']);
  });

  testWidgets('Excel of the penalty report', (tester) async {
    await pumpPage(tester);
    await tap(tester, find.text('Excel'));
    await tap(tester, find.text(ReportType.penalty.title));
    await make(tester);
    expect(asked(), {'type': 'penalty', 'scope': 'open'});
    expect(shared, ['akfinance_penalty_2027-01-20.xlsx']);
  });

  testWidgets('switched off meanwhile: the server\'s message', (tester) async {
    await pumpPage(tester);
    const text = 'Your lender has not given you this feature.';
    fail = (403, {'success': false, 'code': 'FEATURE_OFF', 'message': text});
    await tester.tap(find.textContaining('and share'));
    await tester.pumpAndSettle();
    expect(find.text(text), findsOneWidget);
    expect(shared, isEmpty);
  });

  test('the lender\'s tables, without the dealer and the balance', () {
    for (final type in ReportType.staff) {
      ReportTables tables(bool employee) => reportTables(
        ReportPdfInput(
          type: type,
          lender: 'Suresh Kumar',
          generatedAt: DateTime(2027, 1, 20),
          forEmployee: employee,
          statement: ReportStatement.fromJson({
            ...sampleStatementJson(type),
            'from': '2027-01-01',
            'to': '2027-01-31',
          }),
        ),
      );
      final own = tables(true);
      final full = tables(false);
      final s = own.sections.single;
      expect(s.headers, [
        for (final h in full.sections.single.headers)
          if (h != 'Assigned to' && h != 'Balance') h,
      ]);
      for (final r in [...s.rows, s.total!]) {
        expect(r, hasLength(s.headers.length));
      }
      final said = [own.note ?? '', for (final x in own.summary) x.$1].join();
      expect(said, isNot(contains('alance')));
      // Money stays under its own header.
      final last = type == ReportType.overdue ? 'Late amount' : 'Left';
      expect(s.headers.last, last);
      expect(s.total!.last, isA<MoneyCell>());
    }
  });
}
