// Step 3 (Flutter) — Loans list and loan details: parsing, "where the loan
// stands" text, list cubit (search, tabs, paging), details cubit and screens.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/routes/app_routes.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/loans/data/loans_repository_impl.dart';
import 'package:hisabbook/features/loans/data/models/loan_draft.dart';
import 'package:hisabbook/features/loans/data/models/loan_preview.dart';
import 'package:hisabbook/features/loans/domain/loans_repository.dart';
import 'package:hisabbook/features/loans/presentation/cubits/loan_details_cubit.dart';
import 'package:hisabbook/features/loans/presentation/cubits/loans_list_cubit.dart';
import 'package:hisabbook/features/loans/presentation/pages/loans_page.dart';
import 'package:hisabbook/features/loans/presentation/widgets/loan_card.dart';

import 'package:hisabbook/features/payments/domain/payments_repository.dart';

import 'helpers/fake_adapter.dart';
import 'helpers/fake_payments_repository.dart';
import 'loan_create_test.dart' show FakeLoansRepository, loanAJson;

/// A saved loan A as GET /loans returns it, with progress fields.
Map<String, dynamic> savedJson({
  String id = 'l1',
  String number = 'Loan-1',
  String name = 'Sandeep',
  String borrowerId = 'b1',
  String status = 'active',
  int overdueCount = 0,
  double overdueAmount = 0,
  int daysOverdue = 0,
  Map<String, dynamic>? nextDue = const {'no': 1, 'dueOn': '2027-01-03', 'amount': 9833.33},
  List<String>? kishtStatuses,
}) {
  final base = loanAJson(id: id, loanNumber: number);
  final kishte = [
    for (final (i, k) in (base['installments'] as List).indexed)
      {
        ...(k as Map<String, dynamic>),
        'paid': 0,
        'due': k['total'],
        'penalty': 0,
        'status': kishtStatuses != null && i < kishtStatuses.length ? kishtStatuses[i] : 'upcoming',
      },
  ];
  return {
    ...base,
    'installments': kishte,
    'status': status,
    'frequency': 'monthly',
    'borrower': {'id': borrowerId, 'name': name, 'mobile': '9876543210'},
    'interest': {'mode': 'rate', 'method': 'flat', 'ratePercent': 18, 'ratePer': 'loan', 'amount': null},
    'totalOutstanding': 118000,
    'principalOutstanding': 100000,
    'paidTotal': 0,
    'percentRepaid': 0,
    'paidCount': 0,
    'overdueCount': overdueCount,
    'overdueAmount': overdueAmount,
    'daysOverdue': daysOverdue,
    'nextDue': nextDue,
  };
}

LoanPreview saved(Map<String, dynamic> json) => LoanPreview.fromJson(json);

/// The Loans tab on fake repositories (loans, and payments for the details page).
Future<FakeLoansRepository> pumpLoansApp(
  WidgetTester tester,
  List<LoanPreview> loans, {
  PaymentsRepository? payments,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final repo = FakeLoansRepository()..saved.addAll(loans);
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<LoansRepository>.value(value: repo),
        RepositoryProvider<PaymentsRepository>.value(
          value: payments ?? FakePaymentsRepository(loanAfter: (_) => loans.first),
        ),
      ],
      child: BlocProvider(
        create: (_) => LoansListCubit(repo)..load(),
        child: MaterialApp(
          theme: AppTheme.light,
          onGenerateRoute: AppRoutes.onGenerateRoute,
          home: const Scaffold(body: LoansPage()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  // -------------------------------------------------------------------------
  group('LoanPreview from a saved loan', () {
    test('reads borrower, progress, next due and kisht status', () {
      final l = saved(savedJson(
        overdueCount: 2,
        overdueAmount: 19666.66,
        daysOverdue: 40,
        kishtStatuses: ['overdue', 'overdue', 'due'],
      ));
      expect(l.borrowerName, 'Sandeep');
      expect(l.status, LoanStatus.active);
      expect(l.isOverdue, isTrue);
      expect(l.overdueAmount, 19666.66);
      expect(l.nextDue, NextDue(no: 1, dueOn: DateTime(2027, 1, 3), amount: 9833.33));
      expect(l.installments[0].status, KishtStatus.overdue);
      expect(l.installments[2].status, KishtStatus.due);
      expect(l.installments[3].status, KishtStatus.upcoming);
      expect(l.frequency, Frequency.monthly);
      expect(l.interestText, '18% on loan amount');
    });

    test('byaj loan: rate and type come from the top level', () {
      final l = LoanPreview.fromJson({
        'kind': 'byaj',
        'principal': 50000,
        'givenOn': '2026-12-03',
        'payout': 50000,
        'ratePercent': 2,
        'ratePeriod': 'month',
        'interestType': 'flat',
        'monthlyInterest': 1000,
        'interestAccrued': 500,
        'totalOutstanding': 50500,
        'overdueCount': 1,
        'nextDue': {'no': null, 'dueOn': '2027-01-03', 'amount': 1000},
      });
      expect(l.interestText, '2% per month');
      expect(l.interestMethod, 'flat');
      expect(l.nextDue!.no, isNull);
      expect(l.interestAccrued, 500);
    });
  });

  // -------------------------------------------------------------------------
  group('where the loan stands (one line)', () {
    test('late kishte: count, amount and days', () {
      final s = LoanStanding.of(saved(savedJson(overdueCount: 2, overdueAmount: 19666.66, daysOverdue: 40)));
      expect(s.text, '2 kishte late · ₹19,666.66 · 40 days');
    });

    test('one late kisht, one day', () {
      final s = LoanStanding.of(saved(savedJson(overdueCount: 1, overdueAmount: 9833.33, daysOverdue: 1)));
      expect(s.text, '1 kisht late · ₹9,833.33 · 1 day');
    });

    test('byaj months late', () {
      final json = savedJson(overdueCount: 2, overdueAmount: 2000, daysOverdue: 35)..['kind'] = 'byaj';
      expect(LoanStanding.of(saved(json)).text, '2 months byaj late · ₹2,000 · 35 days');
    });

    test('next kisht, due today, closed, nothing due', () {
      expect(LoanStanding.of(saved(savedJson())).text, 'Next ₹9,833.33 on 3 Jan');
      final now = DateTime.now();
      final today = LoanDraft.ymd(now);
      expect(
        LoanStanding.of(saved(savedJson(nextDue: {'no': 1, 'dueOn': today, 'amount': 9833.33}))).text,
        'Due today · ₹9,833.33',
      );
      expect(LoanStanding.of(saved(savedJson(status: 'closed'))).text, 'Closed');
      expect(LoanStanding.of(saved(savedJson(nextDue: null))).text, 'Nothing due');
    });

    test('avatar initials skip brackets and symbols', () {
      expect(AppTheme.initials('Ashish (Shamli)'), 'AS');
      expect(AppTheme.initials('INTJAR ( TAIMOOR SHAH SHAMLI )'), 'IT');
      expect(AppTheme.initials('Rakesh Kumar'), 'RK');
      expect(AppTheme.initials('  sandeep  '), 'S');
      expect(AppTheme.initials('(  )'), '?');
    });

    test('kind labels', () {
      expect(loanKindLabel(saved(savedJson())), 'Monthly EMI');
      expect(loanKindLabel(saved(savedJson()..['frequency'] = 'daily')), 'Daily EMI');
      expect(loanKindLabel(saved(savedJson()..['kind'] = 'one_time')), 'One-time');
    });
  });

  // -------------------------------------------------------------------------
  test('LoansRepositoryImpl: list query, counts and details paths', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = FakeAdapter((o) {
      if (o.path == '/loans/counts') {
        return (200, {'success': true, 'data': {'counts': {'active': 3, 'closed': 1}}});
      }
      if (o.path == '/loans') {
        return (200, {'success': true, 'data': {'items': [savedJson()], 'nextCursor': 'c2'}});
      }
      return (200, {'success': true, 'data': {'loan': savedJson()}});
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))..httpClientAdapter = adapter;
    final repo = LoansRepositoryImpl(DioClient(storage: SecureStorage(), dio: dio));

    final page = await repo.listLoans(status: LoanStatus.active, search: '  sand ', borrowerId: 'b1', cursor: 'c1');
    expect(page.items.single.borrowerName, 'Sandeep');
    expect(page.nextCursor, 'c2');
    expect(adapter.requests.last.queryParameters, {
      'limit': 20, 'status': 'active', 'borrowerId': 'b1', 'search': 'sand', 'cursor': 'c1',
    });

    await repo.listLoans(search: '   ');
    expect(adapter.requests.last.queryParameters, {'limit': 20}); // blank search not sent

    expect(await repo.loanCounts(), {LoanStatus.active: 3, LoanStatus.closed: 1, LoanStatus.cancelled: 0});
    expect((await repo.getLoanDetails('l9')).loanNumber, 'Loan-1');
    expect(adapter.requests.last.path, '/loans/l9');
  });

  // -------------------------------------------------------------------------
  group('LoansListCubit', () {
    late FakeLoansRepository repo;
    setUp(() {
      repo = FakeLoansRepository()
        ..saved.addAll([
          saved(savedJson(id: 'l1', number: 'Loan-1', name: 'Sandeep')),
          saved(savedJson(id: 'l2', number: 'Loan-2', name: 'Ashish')),
          saved(savedJson(id: 'l3', number: 'Loan-3', name: 'Old one', status: 'closed')),
        ]);
    });
    LoansListCubit make() => LoansListCubit(repo, searchDelay: const Duration(milliseconds: 20));

    test('loads active loans and the tab counts', () async {
      final c = make();
      await c.load();
      expect(c.state.status, LoansListStatus.success);
      expect(c.state.items.map((l) => l.id), ['l1', 'l2']);
      expect(c.state.counts, {LoanStatus.active: 2, LoanStatus.closed: 1, LoanStatus.cancelled: 0});
      await c.close();
    });

    test('search waits for a pause in typing, then one request', () async {
      final c = make();
      await c.load();
      repo.listCalls.clear();
      c
        ..search('a')
        ..search('as')
        ..search('ash');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(repo.listCalls.map((x) => x.search), ['ash']);
      expect(c.state.items.single.borrowerName, 'Ashish');
      await c.close();
    });

    test('Closed tab', () async {
      final c = make();
      await c.load();
      c.selectTab(LoanStatus.closed);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(c.state.tab, LoanStatus.closed);
      expect(c.state.items.single.id, 'l3');
      await c.close();
    });

    test('paging: more loans load at the end and stop', () async {
      repo.pageSize = 1;
      final c = make();
      await c.load();
      expect(c.state.items, hasLength(1));
      expect(c.state.hasMore, isTrue);
      await c.loadMore();
      expect(c.state.items.map((l) => l.id), ['l1', 'l2']);
      expect(c.state.hasMore, isFalse);
      await c.loadMore(); // nothing more
      expect(c.state.items, hasLength(2));
      await c.close();
    });

    test('a new loan goes on top and the count goes up', () async {
      final c = make();
      await c.load();
      c.added(saved(savedJson(id: 'l9', number: 'Loan-9', name: 'New')));
      expect(c.state.items.first.id, 'l9');
      expect(c.state.counts[LoanStatus.active], 3);
      await c.close();
    });

    test('error message when loading fails', () async {
      repo.failListWith = ApiException('Server is down');
      final c = make();
      await c.load();
      expect(c.state.status, LoansListStatus.failure);
      expect(c.state.errorMessage, 'Server is down');
      await c.close();
    });
  });

  // -------------------------------------------------------------------------
  group('LoanDetailsCubit', () {
    test('shows the list item at once, then the full loan', () async {
      final repo = FakeLoansRepository()..saved.add(saved(savedJson(kishtStatuses: ['overdue'])));
      final listItem = saved(savedJson()..remove('installments'));
      final c = LoanDetailsCubit(repo, listItem);
      expect(c.state.loaded, isFalse);
      expect(c.state.loan.installments, isEmpty);
      await c.load();
      expect(c.state.loaded, isTrue);
      expect(c.state.loan.installments.first.status, KishtStatus.overdue);
      await c.close();
    });

    test('an error keeps what is shown and says why', () async {
      final repo = FakeLoansRepository(); // loan not there → throws
      final c = LoanDetailsCubit(repo, saved(savedJson()));
      await c.load();
      expect(c.state.errorMessage, contains('Could not load'));
      expect(c.state.loan.loanNumber, 'Loan-1');
      await c.close();
    });
  });

  // -------------------------------------------------------------------------
  group('Loans tab and loan details (widgets)', () {
    Future<FakeLoansRepository> pumpLoans(WidgetTester tester, List<LoanPreview> loans) =>
        pumpLoansApp(tester, loans);

    testWidgets('list shows each loan with what is due; tabs show counts', (tester) async {
      await pumpLoans(tester, [
        saved(savedJson(id: 'l1', name: 'Sandeep')),
        saved(savedJson(id: 'l2', number: 'Loan-2', name: 'Ashish', overdueCount: 2, overdueAmount: 19666.66, daysOverdue: 40)),
        saved(savedJson(id: 'l3', number: 'Loan-3', name: 'Done', status: 'closed')),
      ]);
      expect(find.text('2 active'), findsOneWidget);
      expect(find.text('Sandeep'), findsOneWidget);
      expect(find.text('Next ₹9,833.33 on 3 Jan'), findsOneWidget);
      expect(find.text('2 kishte late · ₹19,666.66 · 40 days'), findsOneWidget);
      expect(find.text('Done'), findsNothing); // closed tab

      await tester.tap(find.text('Closed'));
      await tester.pumpAndSettle();
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Sandeep'), findsNothing);
    });

    testWidgets('no loans at all: friendly empty screen with Give loan', (tester) async {
      await pumpLoans(tester, []);
      expect(find.text('No loans yet'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Give loan'), findsOneWidget);
    });

    testWidgets('search with no match says so', (tester) async {
      await pumpLoans(tester, [saved(savedJson())]);
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      expect(find.text('No loan matches "zzz"'), findsOneWidget);
    });

    testWidgets('tap a loan: details with kishte; tap a kisht: its breakup', (tester) async {
      await pumpLoans(tester, [
        saved(savedJson(overdueCount: 1, overdueAmount: 9833.33, daysOverdue: 3, kishtStatuses: ['overdue'])),
      ]);
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();

      expect(find.text('Still to collect'), findsOneWidget);
      expect(find.text('₹1,18,000'), findsOneWidget);
      expect(find.text('1 kisht late · ₹9,833.33 · 3 days'), findsOneWidget);
      expect(find.text('KISHTE (12)'), findsOneWidget);
      expect(find.text('LOAN DETAILS'), findsOneWidget);
      expect(find.text('18% on loan amount'), findsOneWidget);
      expect(find.textContaining('cannot be edited or deleted'), findsOneWidget);

      await tester.tap(find.text('#1'));
      await tester.pumpAndSettle();
      expect(find.text('Kisht 1 of 12'), findsOneWidget);
      expect(find.textContaining('Late by'), findsOneWidget);
      expect(find.textContaining('a penalty of ₹590 is added once'), findsOneWidget);
    });
  });
}
