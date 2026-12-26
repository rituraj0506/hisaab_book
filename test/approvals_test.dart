// Employee panel, Feature 5: the lender approves or rejects employees' collections.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/approvals/data/approvals_repository_impl.dart';
import 'package:hisabbook/features/approvals/domain/approvals_repository.dart';
import 'package:hisabbook/features/approvals/presentation/pages/approvals_page.dart';
import 'package:hisabbook/features/payments/data/models/payment_models.dart';
import 'package:hisabbook/features/staff/data/collection_receipt.dart';
import 'package:hisabbook/features/staff/data/models/staff_models.dart';

import 'employees_test.dart' show ok;
import 'helpers/fake_adapter.dart';
import 'staff_collect_test.dart' show collection, collectionJson;

/// A small server: Suresh (e1) has two waiting, Bina (e2) one.
class ApprovalServer {
  final all = [
    {...collectionJson(id: 'c1', amount: 2200), 'employeeId': 'e1'},
    {
      ...collectionJson(id: 'c2', receiptNo: 'C-0002', amount: 100),
      'employeeId': 'e1',
    },
    {
      ...collectionJson(id: 'c3', receiptNo: 'C-0003', amount: 500),
      'employeeId': 'e2',
      'employeeName': 'Bina',
    },
  ];
  (int, Map<String, dynamic>)? failDecide;
  (int, Map<String, dynamic>)? failList;
  bool pages = false;

  (int, Map<String, dynamic>) call(RequestOptions o) {
    if (o.method == 'POST') {
      if (failDecide != null) return failDecide!;
      final [_, _, id, action] = o.path.split('/');
      final c = all.firstWhere((c) => c['id'] == id);
      c['status'] = action == 'approve' ? 'approved' : 'rejected';
      if (action == 'reject') c['reason'] = (o.data as Map)['reason'];
      return ok({'collection': c});
    }
    if (failList != null) return failList!;
    final q = o.queryParameters;
    final items = [
      for (final c in all)
        if (c['status'] == q['status'] &&
            (q['employeeId'] == null || c['employeeId'] == q['employeeId']))
          c,
    ];
    final waiting = <String, Map<String, dynamic>>{};
    for (final c in all.where((c) => c['status'] == 'pending')) {
      final w = waiting[c['employeeId'] as String] ??= {
        'employeeId': c['employeeId'],
        'name': c['employeeName'],
        'count': 0,
        'amount': 0,
      };
      w['count'] = (w['count'] as int) + 1;
      w['amount'] = (w['amount'] as num) + (c['amount'] as num);
    }
    final paged = pages && q['cursor'] == null;
    return ok({
      'items': paged
          ? items.take(1).toList()
          : pages
          ? items.skip(1).toList()
          : items,
      'next': paged ? 'c1' : null,
      'waiting': waiting.values.toList(),
    });
  }
}

void main() {
  late FakeAdapter adapter;
  late ApprovalServer server;

  setUp(() => server = ApprovalServer());

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    adapter = FakeAdapter(server.call);
    final client = DioClient(
      storage: SecureStorage(),
      dio: Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter,
    );
    await tester.pumpWidget(
      RepositoryProvider<ApprovalsRepository>(
        create: (_) => ApprovalsRepositoryImpl(client),
        child: MaterialApp(theme: AppTheme.light, home: const ApprovalsPage()),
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

  Iterable<String> posts() =>
      adapter.requests.where((r) => r.method == 'POST').map((r) => r.path);

  testWidgets('more than what is due: marked, only that one', (tester) async {
    server.all[1]['aboveDue'] = 47997;
    await pump(tester);
    expect(find.text('₹47,997 more than what is due now'), findsOneWidget);
    expect(find.textContaining('more than what is due'), findsOneWidget);
  });

  testWidgets(
    'waiting: per employee, approve saves it and it leaves the list',
    (tester) async {
      await pump(tester);
      expect(find.text('Suresh Collector · ₹2,300 (2)'), findsOneWidget);
      expect(find.text('Bina · ₹500 (1)'), findsOneWidget);
      expect(find.text('Approve'), findsNWidgets(3));
      await tap(tester, find.text('Approve').first);
      expect(posts(), ['/collection-requests/c1/approve']);
      expect(
        find.text('₹2,200 from Late Person saved on Loan-7'),
        findsOneWidget,
      );
      expect(find.text('Approve'), findsNWidgets(2));
      expect(find.text('Suresh Collector · ₹100 (1)'), findsOneWidget);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Approved'));
      expect(find.textContaining('C-0001'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
    },
  );

  testWidgets('only one employee, then all again', (tester) async {
    await pump(tester);
    await tap(tester, find.text('Bina · ₹500 (1)'));
    expect(find.text('Approve'), findsOneWidget);
    await tap(tester, find.text('Approve'));
    expect(find.text('Nothing is waiting for approval'), findsOneWidget);
    await tap(tester, find.text('Show all employees'));
    expect(find.text('Approve'), findsNWidgets(2));
  });

  testWidgets('reject: a reason is needed and is sent', (tester) async {
    await pump(tester);
    await tap(tester, find.text('Reject').first);
    final button = find.widgetWithText(FilledButton, 'Reject collection');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.enterText(find.byType(TextField), ' Cash not received ');
    await tester.pumpAndSettle();
    await tap(tester, button);
    expect(posts(), ['/collection-requests/c1/reject']);
    expect(find.text('C-0001 rejected'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Rejected'));
    expect(find.text('Rejected: Cash not received'), findsOneWidget);
  });

  testWidgets('refused by the server: says why, stays, list asked again', (
    tester,
  ) async {
    server.failDecide = (
      409,
      {'success': false, 'message': 'C-0009 on this loan is earlier.'},
    );
    await pump(tester);
    await tap(tester, find.text('Approve').first);
    expect(find.text('C-0009 on this loan is earlier.'), findsOneWidget);
    expect(find.text('Approve'), findsNWidgets(3));
    expect(adapter.requests.where((r) => r.method == 'GET').length, 2);
  });

  testWidgets('no internet: error, Try again', (tester) async {
    server.failList = (500, {'success': false, 'message': 'Server is down'});
    await pump(tester);
    expect(find.text('Server is down'), findsOneWidget);
    server.failList = null;
    await tap(tester, find.text('Try again'));
    expect(find.text('Approve'), findsNWidgets(3));
  });

  testWidgets('Show more adds the next page', (tester) async {
    server.pages = true;
    await pump(tester);
    expect(find.text('Approve'), findsOneWidget);
    await tap(tester, find.text('Show more'));
    expect(find.text('Approve'), findsNWidgets(3));
    expect(find.text('Show more'), findsNothing);
  });

  test('undone: the receipt says it is not valid', () {
    final c = collection(status: 'undone');
    expect(c.status, CollectionStatus.undone);
    expect(c.toText(), contains('*UNDONE by Ramesh Traders.'));
  });

  test('a payment knows who collected it', () {
    final json = {
      'id': 'p1',
      'type': 'payment',
      'date': '2026-12-25',
      'amount': 2200,
    };
    expect(LedgerEntry.fromJson(json).collectedBy, isNull);
    final by = LedgerEntry.fromJson({
      ...json,
      'collectedBy': {'employeeId': 'e1', 'name': 'Suresh', 'receiptNo': 'C-1'},
    }).collectedBy;
    expect(by, (name: 'Suresh', receiptNo: 'C-1'));
  });
}
