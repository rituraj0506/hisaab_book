import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/routes/app_routes.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/auth/data/auth_repository_impl.dart';
import 'package:hisabbook/features/auth/presentation/cubits/auth_cubit.dart';
import 'package:hisabbook/features/borrowers/data/borrowers_repository_impl.dart';
import 'package:hisabbook/features/borrowers/data/models/borrower_form_data.dart';
import 'package:hisabbook/features/borrowers/data/models/borrower_model.dart';
import 'package:hisabbook/features/borrowers/data/models/deleted_borrower_match.dart';
import 'package:hisabbook/features/borrowers/domain/borrowers_repository.dart';
import 'package:hisabbook/features/dashboard/data/dashboard_repository_impl.dart';
import 'package:hisabbook/features/dashboard/domain/dashboard_repository.dart';
import 'package:hisabbook/features/loans/data/loans_repository_impl.dart';
import 'package:hisabbook/features/loans/domain/loans_repository.dart';
import 'package:hisabbook/features/reports/data/reports_repository_impl.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';

import 'helpers/fake_adapter.dart';
import 'helpers/fake_borrower_server.dart';

const validAadhaar = '234567890124';

BorrowerModel borrower({
  String? aadhaar,
  String? pan,
  int activeLoans = 0,
  BorrowerAddress address = const BorrowerAddress(city: 'Rampur'),
}) => BorrowerModel(
  id: 'b1',
  name: 'Rakesh Kumar',
  mobile: '9876543210',
  aadhaar: aadhaar,
  pan: pan,
  address: address,
  loanCount: activeLoans,
);

/// Repository on top of a fake HTTP handler; returns the adapter to inspect.
(BorrowersRepositoryImpl, FakeAdapter) repoWith(
  (int, Map<String, dynamic>) Function(RequestOptions o) handler,
) {
  FlutterSecureStorage.setMockInitialValues({});
  final adapter = FakeAdapter(handler);
  final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
    ..httpClientAdapter = adapter;
  return (
    BorrowersRepositoryImpl(DioClient(storage: SecureStorage(), dio: dio)),
    adapter,
  );
}

/// Full app from Home on top of [server]; returns the adapter to inspect.
Future<FakeAdapter> pumpApp(
  WidgetTester tester,
  FakeBorrowerServer server,
) async {
  FlutterSecureStorage.setMockInitialValues({});
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);

  final storage = SecureStorage();
  final adapter = FakeAdapter(server.handle);
  final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
    ..httpClientAdapter = adapter;
  final client = DioClient(storage: storage, dio: dio);

  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<DashboardRepository>(
          create: (_) => DashboardRepositoryImpl(client),
        ),
        RepositoryProvider<BorrowersRepository>(
          create: (_) => BorrowersRepositoryImpl(client),
        ),
        RepositoryProvider<LoansRepository>(
          create: (_) => LoansRepositoryImpl(client),
        ),
        RepositoryProvider<ReportsRepository>(
          create: (_) => ReportsRepositoryImpl(client),
        ),
      ],
      child: BlocProvider(
        create: (_) =>
            AuthCubit(AuthRepositoryImpl(client: client, storage: storage)),
        child: MaterialApp(
          theme: AppTheme.light,
          initialRoute: AppRoutes.home,
          onGenerateRoute: AppRoutes.onGenerateRoute,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Borrowers').first); // dashboard tile -> tab
  await tester.pumpAndSettle();
  return adapter;
}

Finder field(String label) => find.byWidgetPredicate(
  (w) =>
      w is TextField &&
      w.decoration?.label is Text &&
      (w.decoration!.label! as Text).textSpan!.toPlainText().startsWith(label),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BorrowerFormData.changesFrom (edit sends only changes)', () {
    test('nothing changed -> empty', () {
      final b = borrower(aadhaar: validAadhaar);
      expect(BorrowerFormData.fromBorrower(b).changesFrom(b), isEmpty);
    });

    test('changed name only', () {
      final b = borrower();
      final data = BorrowerFormData(
        name: 'Rakesh K ',
        mobile: b.mobile,
        address: b.address,
      );
      expect(data.changesFrom(b), {'name': 'Rakesh K'});
      expect(data.changesKyc(b), isFalse);
    });

    test('cleared Aadhaar is sent as null (remove)', () {
      final b = borrower(aadhaar: validAadhaar);
      final data = BorrowerFormData(
        name: b.name,
        mobile: b.mobile,
        aadhaar: '',
        address: b.address,
      );
      expect(data.changesFrom(b), {'aadhaar': null});
      expect(data.changesKyc(b), isTrue);
    });

    test('address: changed -> full address; cleared -> null', () {
      final b = borrower();
      final moved = BorrowerFormData(
        name: b.name,
        mobile: b.mobile,
        address: const BorrowerAddress(
          city: 'Sitapur',
          landmark: 'Near Mandir',
        ),
      );
      expect(moved.changesFrom(b), {
        'address': {'landmark': 'Near Mandir', 'city': 'Sitapur'},
      });
      final cleared = BorrowerFormData(name: b.name, mobile: b.mobile);
      expect(cleared.changesFrom(b), {'address': null});
    });
  });

  group('BorrowersRepositoryImpl edit / delete / restore', () {
    Map<String, dynamic> ok(Map<String, dynamic> borrowerJson) => {
      'success': true,
      'data': {'borrower': borrowerJson},
    };
    final json = {'id': 'b1', 'name': 'Rakesh', 'mobile': '9876543210'};

    test('update sends PATCH with only the changes', () async {
      final (repo, adapter) = repoWith((_) => (200, ok(json)));
      await repo.updateBorrower('b1', {'name': 'Rakesh', 'aadhaar': null});
      final r = adapter.requests.single;
      expect(r.method, 'PATCH');
      expect(r.path, '/borrowers/b1');
      expect(r.data, {'name': 'Rakesh', 'aadhaar': null});
    });

    test('delete reads archived / deleted', () async {
      var result = 'archived';
      final (repo, adapter) = repoWith(
        (_) => (
          200,
          {
            'success': true,
            'data': {'result': result},
          },
        ),
      );
      expect(await repo.deleteBorrower('b1'), BorrowerDeleteResult.archived);
      result = 'deleted';
      expect(await repo.deleteBorrower('b1'), BorrowerDeleteResult.deleted);
      expect(adapter.requests.first.method, 'DELETE');
    });

    test('delete with active loans -> ApiException with code', () async {
      final (repo, _) = repoWith(
        (_) => (
          409,
          {
            'success': false,
            'code': 'BORROWER_HAS_ACTIVE_LOANS',
            'message': 'Rakesh has 1 active loan (₹51,000 due).',
          },
        ),
      );
      await expectLater(
        repo.deleteBorrower('b1'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'BORROWER_HAS_ACTIVE_LOANS')
              .having((e) => e.statusCode, 'status', 409),
        ),
      );
    });

    test('restore posts changes to /restore', () async {
      final (repo, adapter) = repoWith((_) => (200, ok(json)));
      await repo.restoreBorrower('b1', changes: {'mobile': '9123456789'});
      expect(adapter.requests.single.path, '/borrowers/b1/restore');
      expect(adapter.requests.single.data, {'mobile': '9123456789'});
    });

    test('deleted list asks for status=deleted', () async {
      final (repo, adapter) = repoWith(
        (_) => (
          200,
          {
            'success': true,
            'data': {
              'items': [
                {
                  ...json,
                  'deletedAt': '2026-11-20T10:00:00.000Z',
                  'pastLoans': 2,
                },
              ],
              'nextCursor': null,
            },
          },
        ),
      );
      final list = await repo.getDeletedBorrowers();
      expect(adapter.requests.single.queryParameters['status'], 'deleted');
      expect(list.single.pastLoans, 2);
      expect(list.single.deletedAt, isNotNull);
    });

    test('add: 409 BORROWER_DELETED becomes DeletedBorrowerMatch', () async {
      final (repo, adapter) = repoWith(
        (_) => (
          409,
          {
            'success': false,
            'code': 'BORROWER_DELETED',
            'message': 'Rakesh Kumar with this Aadhaar was deleted earlier.',
            'data': {
              'matchedBy': 'aadhaar',
              'canAddAsNew': false,
              'borrower': {
                'id': 'old1',
                'name': 'Rakesh Kumar',
                'mobile': '9876543210',
                'aadhaar': 'XXXX0124',
                'deletedAt': '2026-01-12T10:00:00.000Z',
                'pastLoans': 2,
              },
            },
          },
        ),
      );
      await expectLater(
        repo.addBorrower(
          BorrowerFormData(name: 'Rakesh', mobile: '9876543210'),
          confirmNew: true,
        ),
        throwsA(
          isA<DeletedBorrowerMatch>()
              .having((m) => m.borrowerId, 'id', 'old1')
              .having((m) => m.matchedBy, 'by', 'aadhaar')
              .having((m) => m.canAddAsNew, 'canAddAsNew', false)
              .having((m) => m.pastLoans, 'pastLoans', 2),
        ),
      );
      expect(adapter.requests.single.data['confirmNew'], true);
    });
  });

  group('BorrowerModel', () {
    test('reads history newest first with masked KYC', () {
      final b = BorrowerModel.fromJson({
        'id': 'b1',
        'name': 'Rakesh',
        'mobile': '9876543210',
        'pan': 'ABCPE1234F',
        'history': [
          {
            'at': '2026-12-01T10:00:00.000Z',
            'action': 'updated',
            'changes': [
              {'field': 'address.city', 'from': 'Rampur', 'to': 'Sitapur'},
            ],
          },
          {'at': '2026-11-20T10:00:00.000Z', 'action': 'restored'},
        ],
      });
      expect(b.history.first.action, BorrowerHistoryAction.updated);
      expect(b.history.first.changes.single.label, 'City / village');
      expect(b.history.last.action, BorrowerHistoryAction.restored);
      expect(b.maskedPan, 'ABXXXXX34F');
    });
  });

  testWidgets('"Added by" on the profile, only when an employee added them', (
    tester,
  ) async {
    final server = FakeBorrowerServer()..seed(name: 'By Lender');
    server.seed(name: 'By Employee')['addedBy'] = {
      'id': 'e1',
      'name': 'Suresh',
      'active': false,
    };
    await pumpApp(tester, server);
    await tester.tap(find.text('By Employee'));
    await tester.pumpAndSettle();
    expect(find.text('Added by Suresh'), findsNWidgets(2)); // card, activity
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('By Lender'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Added by'), findsNothing);
    expect(find.text('Borrower added'), findsOneWidget);
  });

  group('Edit page', () {
    testWidgets('pre-filled, Aadhaar masked, Save only after a change', (
      tester,
    ) async {
      final server = FakeBorrowerServer()
        ..seed(name: 'Rakesh Kumar', aadhaar: validAadhaar);
      final adapter = await pumpApp(tester, server);

      await tester.tap(find.text('Rakesh Kumar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit borrower'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Borrower'), findsOneWidget);
      expect(find.text('XXXX XXXX 0124'), findsOneWidget);
      expect(find.text(validAadhaar), findsNothing); // never on screen
      final save = find.widgetWithText(FilledButton, 'Save changes');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);

      await tester.enterText(field('Full name'), 'Rakesh K');
      await tester.pump();
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);

      await tester.tap(save);
      await tester.pumpAndSettle();

      final patch = adapter.requests.singleWhere((r) => r.method == 'PATCH');
      expect(patch.data, {'name': 'Rakesh K'});
      // Back on the profile with the new name and an activity entry.
      expect(find.text('Rakesh K'), findsWidgets);
      expect(find.text('Details updated'), findsOneWidget);
    });

    testWidgets('changing KYC during an active loan asks first', (
      tester,
    ) async {
      final server = FakeBorrowerServer()
        ..seed(name: 'Rakesh Kumar', aadhaar: validAadhaar, active: 1, past: 1);
      final adapter = await pumpApp(tester, server);

      await tester.tap(find.text('Rakesh Kumar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit borrower'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Change').first); // unlock Aadhaar
      await tester.pump();
      await tester.tap(find.text('Save changes')); // empty = remove
      await tester.pumpAndSettle();

      expect(find.text('Change KYC during a loan?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(adapter.requests.where((r) => r.method == 'PATCH'), isEmpty);
    });
  });

  group('Delete from profile', () {
    testWidgets('active loan: explains and sends nothing', (tester) async {
      final server = FakeBorrowerServer()
        ..seed(name: 'Rakesh Kumar', active: 1, past: 1);
      final adapter = await pumpApp(tester, server);

      await tester.tap(find.text('Rakesh Kumar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete borrower'));
      await tester.pumpAndSettle();

      expect(find.text('Can\'t delete Rakesh yet'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'DELETE'), isEmpty);
    });

    testWidgets('no loans ever: removed for good, gone from the list', (
      tester,
    ) async {
      final server = FakeBorrowerServer()..seed(name: 'Rakesh Kumar');
      await pumpApp(tester, server);

      await tester.tap(find.text('Rakesh Kumar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete borrower'));
      await tester.pumpAndSettle();

      expect(find.textContaining('removed permanently'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(server.borrowers, isEmpty);
      expect(find.text('No borrowers yet'), findsOneWidget);
      expect(find.text('UNDO'), findsNothing); // erased: nothing to undo
    });

    testWidgets('closed loans: hidden, and UNDO restores', (tester) async {
      final server = FakeBorrowerServer()..seed(name: 'Rakesh Kumar', past: 2);
      final adapter = await pumpApp(tester, server);

      await tester.tap(find.text('Rakesh Kumar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete borrower'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('2 old loans stay in reports'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Rakesh Kumar deleted'), findsOneWidget);
      expect(find.text('No borrowers yet'), findsOneWidget);

      await tester.tap(find.text('UNDO'));
      await tester.pumpAndSettle();

      expect(adapter.requests.last.path, '/borrowers/b1/restore');
      expect(find.text('Rakesh Kumar'), findsOneWidget);
    });
  });

  group('Deleted borrowers page', () {
    testWidgets('restore puts the borrower back in the list', (tester) async {
      final server = FakeBorrowerServer()
        ..seed(name: 'Amit Singh', past: 2, deleted: true);
      await pumpApp(tester, server);
      expect(find.text('No borrowers yet'), findsOneWidget);

      await tester.tap(find.byTooltip('Deleted borrowers'));
      await tester.pumpAndSettle();
      expect(find.text('Amit Singh'), findsOneWidget);
      expect(find.textContaining('2 old loans'), findsOneWidget);

      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(find.text('Amit Singh is back in your borrowers'), findsOneWidget);
      expect(find.text('No deleted borrowers'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Amit Singh'), findsOneWidget);
      expect(find.text('No borrowers yet'), findsNothing);
    });
  });

  group('Add page: person deleted earlier', () {
    Future<void> openAddAndSave(WidgetTester tester, {String? aadhaar}) async {
      await tester.tap(find.text('Add borrower'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Full name'), 'Rakesh K');
      await tester.enterText(field('Mobile number'), '9876543210');
      if (aadhaar != null) {
        await tester.enterText(field('Aadhaar number'), aadhaar);
      }
      await tester.tap(find.text('Save Borrower'));
      await tester.pumpAndSettle();
    }

    (int, Map<String, dynamic>) Function(RequestOptions) withMatch(
      FakeBorrowerServer server, {
      required String matchedBy,
    }) => (o) {
      if (o.path == '/borrowers' &&
          o.method == 'POST' &&
          (o.data as Map)['confirmNew'] != true) {
        return (
          409,
          {
            'success': false,
            'code': 'BORROWER_DELETED',
            'message': 'deleted earlier',
            'data': {
              'matchedBy': matchedBy,
              'canAddAsNew': matchedBy == 'mobile',
              'borrower': {
                'id': 'b1',
                'name': 'Rakesh Kumar',
                'mobile': '9876543210',
                'deletedAt': '2026-01-12T10:00:00.000Z',
                'pastLoans': 2,
              },
            },
          },
        );
      }
      return server.handle(o);
    };

    testWidgets('Aadhaar match: Restore only, restores with typed details', (
      tester,
    ) async {
      final server = FakeBorrowerServer()
        ..seed(name: 'Rakesh Kumar', past: 2, deleted: true);
      final handler = withMatch(server, matchedBy: 'aadhaar');
      final adapter = await pumpApp(tester, _Proxy(server, handler));

      await openAddAndSave(tester, aadhaar: validAadhaar);

      expect(find.text('Rakesh was in your khata'), findsOneWidget);
      expect(find.text('Deleted on 12 Jan 2026'), findsOneWidget);
      expect(find.text('No, this is a different person'), findsNothing);

      await tester.tap(find.text('Restore Rakesh'));
      await tester.pumpAndSettle();

      final restore = adapter.requests.last;
      expect(restore.path, '/borrowers/b1/restore');
      expect(restore.data, {
        'name': 'Rakesh K',
        'mobile': '9876543210',
        'aadhaar': validAadhaar,
      });
      expect(find.text('Rakesh K restored'), findsOneWidget);
    });

    testWidgets('mobile match: "different person" adds a new borrower', (
      tester,
    ) async {
      final server = FakeBorrowerServer()
        ..seed(name: 'Rakesh Kumar', past: 2, deleted: true);
      final adapter = await pumpApp(
        tester,
        _Proxy(server, withMatch(server, matchedBy: 'mobile')),
      );

      await openAddAndSave(tester);
      await tester.tap(find.text('No, this is a different person'));
      await tester.pumpAndSettle();

      final post = adapter.requests.last;
      expect(post.path, '/borrowers');
      expect(post.data['confirmNew'], true);
      expect(find.text('Rakesh K added'), findsOneWidget);
    });
  });
}

/// Lets a test override some answers while the rest go to the fake server.
class _Proxy extends FakeBorrowerServer {
  _Proxy(this.inner, this.handler);

  final FakeBorrowerServer inner;
  final (int, Map<String, dynamic>) Function(RequestOptions) handler;

  @override
  (int, Map<String, dynamic>) handle(RequestOptions o) => handler(o);
}
