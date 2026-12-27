// Employee panel, Feature 6: who collected how much (screen, one person, files).
import 'dart:async';
import 'dart:convert';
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
import 'package:hisabbook/features/reports/data/models/employee_collection_models.dart';
import 'package:hisabbook/features/reports/data/models/statement_models.dart';
import 'package:hisabbook/features/reports/data/reports_repository_impl.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';
import 'package:hisabbook/features/reports/export/report_tables.dart';
import 'package:hisabbook/features/reports/pdf/report_pdf.dart'
    show reportFileName;
import 'package:hisabbook/features/reports/presentation/pages/employee_collections_view.dart';
import 'package:hisabbook/features/reports/presentation/cubits/reports_cubit.dart';
import 'package:hisabbook/features/reports/presentation/pages/report_pdf_page.dart';
import 'package:hisabbook/features/reports/presentation/pages/reports_page.dart';
import 'package:pdf/widgets.dart' as pw;

import 'helpers/fake_adapter.dart';
import 'kamai_test.dart' show FakeReportsRepository, employeeCollectionsJson;

ReportTables tables(String who) => reportTables(
  ReportPdfInput(
    type: ReportType.employees,
    lender: 'Ramesh Traders',
    generatedAt: DateTime(2027, 1, 31),
    employees: EmployeeCollections.fromJson(employeeCollectionsJson(who: who)),
    onePerson: who != 'all',
  ),
);

/// The list loads; the payments for a file never come.
class _SilentServer extends FakeReportsRepository {
  @override
  Future<EmployeeCollections> employeeCollections({
    required DateTime from,
    required DateTime to,
    String? who,
  }) => who == 'all'
      ? Completer<EmployeeCollections>().future
      : super.employeeCollections(from: from, to: to, who: who);
}

void main() {
  late FakeReportsRepository repo;
  late List<(String, ReportFormat, Uint8List)> shared;

  setUp(() {
    repo = FakeReportsRepository();
    shared = [];
  });

  Future<void> pump(
    WidgetTester tester, {
    String? who,
    String? name,
    Future<void>? shareEnds,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final storage = SecureStorage();
    final auth = AuthCubit(
      AuthRepositoryImpl(
        client: DioClient(storage: storage),
        storage: storage,
      ),
    );
    addTearDown(auth.close);
    pw.Font font(String f) => pw.Font.ttf(
      ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync()),
    );
    await tester.pumpWidget(
      RepositoryProvider<ReportsRepository>.value(
        value: repo,
        child: BlocProvider.value(
          value: auth,
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: SafeArea(
                child: EmployeeCollectionsView(
                  who: who,
                  name: name,
                  share: (bytes, file, format) {
                    shared.add((file, format, bytes));
                    return shareEnds ?? Future.value();
                  },
                  fonts: () async => (
                    regular: font('Roboto-Regular.ttf'),
                    bold: font('Roboto-Bold.ttf'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('everybody: totals, each person, the lender as "You"', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('₹3,600.50'), findsOneWidget);
    expect(find.text('Received · 3 payments'), findsOneWidget);
    expect(find.text('₹300 more is waiting for approval'), findsOneWidget);
    expect(find.text('Suresh Kumar'), findsOneWidget);
    expect(find.text('₹1,600.50'), findsOneWidget);
    expect(find.text('Cash ₹1,100.50 · UPI ₹500'), findsOneWidget);
    expect(find.text('Waiting ₹300'), findsOneWidget);
    expect(find.text('0 payments · Login off'), findsOneWidget);
    expect(find.text('Rejected ₹700'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    expect(repo.employeeCalls.single.$3, isNull);
  });

  testWidgets('other dates; a tap opens that person with the same dates', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, find.text('Today'));
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    expect(repo.employeeCalls.last, (today, today, null));
    await tap(tester, find.text('Suresh Kumar'));
    expect(repo.employeeCalls.last, (today, today, 'e1'));
    expect(find.text('Borrower r1'), findsOneWidget);
    expect(find.textContaining('C-0001'), findsOneWidget);
    expect(find.text('Waiting for approval'), findsOneWidget);
    expect(find.text('Borrower r5'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.text('You'));
    expect(repo.employeeCalls.last.$3, 'self');
    expect(find.textContaining('R-0003'), findsOneWidget);
  });

  testWidgets('rejected: the reason is shown', (tester) async {
    await pump(tester, who: 'e2', name: 'Bina');
    expect(find.text('Rejected: Cash not received'), findsOneWidget);
  });

  testWidgets('could not load: message, then Try again', (tester) async {
    repo.employeesFailWith = ApiException('Server is down');
    await pump(tester);
    expect(find.text('Server is down'), findsOneWidget);
    await tap(tester, find.text('Try again'));
    expect(find.text('Suresh Kumar'), findsOneWidget);
  });

  testWidgets('new dates that fail never leave the old amounts', (
    tester,
  ) async {
    await pump(tester);
    repo.employeesFailWith = ApiException('Server is down');
    await tap(tester, find.text('Last month'));
    expect(find.text('₹3,600.50'), findsNothing);
    expect(find.text('Server is down'), findsOneWidget);
  });

  testWidgets('files: everybody with every payment; one person only theirs', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, find.byKey(const ValueKey('employees-excel')));
    expect(repo.employeeCalls.last.$3, 'all');
    expect(shared.single.$1, startsWith('akfinance_employees_2'));
    expect(shared.single.$1, endsWith('.xlsx'));
    await tester.pumpWidget(const SizedBox());
    await pump(tester, who: 'e1', name: 'Suresh Kumar');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('employees-pdf')));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();
    // Made from what is on the screen: not asked for again.
    expect(repo.employeeCalls.where((c) => c.$3 == 'e1'), hasLength(1));
    expect(shared.last.$1, startsWith('akfinance_employees_suresh-kumar_2'));
    expect(latin1.decode(shared.last.$3.sublist(0, 4)), '%PDF');
  });

  testWidgets('the server never answers: a message, not "Making…" for ever', (
    tester,
  ) async {
    repo = _SilentServer();
    await pump(tester);
    await tap(tester, find.byKey(const ValueKey('employees-pdf')));
    expect(find.text('Making…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();
    expect(find.text('Making…'), findsNothing);
    expect(
      find.text('Server is taking too long. Please try again.'),
      findsOneWidget,
    );
    expect(shared, isEmpty);
  });

  testWidgets('the share sheet stays open: the buttons work again', (
    tester,
  ) async {
    await pump(tester, shareEnds: Completer<void>().future);
    await tap(tester, find.byKey(const ValueKey('employees-excel')));
    expect(shared, hasLength(1));
    expect(find.text('Making…'), findsNothing);
    await tap(tester, find.byKey(const ValueKey('employees-excel')));
    expect(shared, hasLength(2));
  });

  testWidgets('Reports tab: Employees', (tester) async {
    tester.view.physicalSize = const Size(320 * 3, 700 * 3); // a small phone
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepositoryProvider<ReportsRepository>.value(
        value: repo,
        child: BlocProvider(
          create: (_) => ReportsCubit(repo)..load(),
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: ReportsPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Employees'));
    expect(find.text('Received · 3 payments'), findsOneWidget);
  });

  testWidgets('Download reports: this report asks for every payment', (
    tester,
  ) async {
    await tester.pumpWidget(
      RepositoryProvider<ReportsRepository>.value(
        value: repo,
        child: MaterialApp(
          theme: AppTheme.light,
          home: ReportPdfPage(
            lender: 'Ramesh Traders',
            initialType: ReportType.employees,
            today: DateTime(2027, 1, 20),
            share: (bytes, file, format) async =>
                shared.add((file, format, bytes)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Excel'));
    await tap(tester, find.textContaining('and share'));
    expect(repo.employeeCalls.single, (
      DateTime(2027),
      DateTime(2027, 1, 31),
      'all',
    ));
    expect(shared.single.$1, 'akfinance_employees_2027-01-20.xlsx');
  });

  test('tables: per person, then payments; waiting money is never added', () {
    final t = tables('all');
    expect(t.period, '1 Jan 2027 to 31 Jan 2027');
    String line(List<ReportCell> r) => r.map(cellText).join('|');
    expect(t.sections.first.rows.map(line), [
      'Suresh Kumar|2|₹1,600.50|₹1,100.50|₹500|₹0|₹0|₹300|₹0',
      'Bina|0|₹0|₹0|₹0|₹0|₹0|₹0|₹700',
      'Ramesh Traders|1|₹2,000|₹0|₹0|₹2,000|₹0|₹0|₹0',
    ]);
    expect(
      line(t.sections.first.total!),
      'Total|3|₹3,600.50|₹1,100.50|₹500|₹2,000|₹0|₹300|₹700',
    );
    expect(t.sections.skip(1).map((s) => s.heading), [
      'Received',
      'Waiting for approval',
      'Rejected',
    ]);
    expect(cellText(t.sections[1].total!.last), '₹3,600.50');
    for (final s in t.sections) {
      for (final r in [...s.rows, ?s.total]) {
        expect(r.length, s.headers.length);
      }
    }
    final one = tables('e1');
    expect(one.period, '1 Jan 2027 to 31 Jan 2027 · Suresh Kumar');
    expect(one.sections.first.total, isNull);
    expect(tables('self').period, endsWith('· Ramesh Traders'));
  });

  test('file name of a person', () {
    String name(String? p) =>
        reportFileName(ReportType.employees, DateTime(2027, 1, 5), person: p);
    expect(name(null), 'akfinance_employees_2027-01-05.pdf');
    expect(name(' Suresh  K. '), 'akfinance_employees_suresh-k_2027-01-05.pdf');
    expect(name('सुरेश'), 'akfinance_employees_2027-01-05.pdf');
  });

  test('GET /reports/employees: dates and who', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = FakeAdapter(
      (o) => (
        200,
        {
          'success': true,
          'data': {'report': employeeCollectionsJson()},
        },
      ),
    );
    final api = ReportsRepositoryImpl(
      DioClient(
        storage: SecureStorage(),
        dio: Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
          ..httpClientAdapter = adapter,
      ),
    );
    final (from, to) = (DateTime(2027, 1, 1), DateTime(2027, 1, 31));
    final r = await api.employeeCollections(from: from, to: to);
    expect(r.people.map((p) => p.received.amount), [1600.5, 0, 2000]);
    await api.employeeCollections(from: from, to: to, who: 'self');
    expect(adapter.paths, ['/reports/employees', '/reports/employees']);
    expect(adapter.requests.map((q) => q.queryParameters).toList(), [
      {'from': '2027-01-01', 'to': '2027-01-31'},
      {'from': '2027-01-01', 'to': '2027-01-31', 'who': 'self'},
    ]);
  });
}
