// Loan purpose + vehicle / chassis number in the app (client requirement 11 Dec 2026,
// Step B — tracker LOAN_PURPOSE_ASSET_TRACKER.md). The number may come 1–2 months
// later, or never: everything must still work.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/features/borrowers/data/models/borrower_model.dart';
import 'package:hisabbook/features/borrowers/presentation/cubits/borrowers_cubit.dart';
import 'package:hisabbook/features/loans/data/loans_repository_impl.dart';
import 'package:hisabbook/features/loans/data/models/loan_draft.dart';
import 'package:hisabbook/features/loans/data/models/loan_preview.dart';
import 'package:hisabbook/features/loans/presentation/widgets/loan_purpose_fields.dart';

import 'borrower_manage_test.dart' show field;
import 'dashboard_test.dart' show HomeServer, homeList, pumpHome;
import 'helpers/fake_adapter.dart';
import 'loan_view_test.dart' show pumpLoansApp, savedJson;

String ymd(DateTime d) => LoanDraft.ymd(d);
final today = DateTime.now();

/// A saved E-rickshaw loan given [daysAgo] days ago; [vehicle] null = number pending.
Map<String, dynamic> rickshawJson({String? vehicle, int daysAgo = 38, String id = 'l1'}) => {
  ...savedJson(id: id),
  'givenOn': ymd(today.subtract(Duration(days: daysAgo))),
  'purpose': 'e_rickshaw',
  'purposeOther': null,
  'asset': vehicle == null ? null : {'vehicleNumber': vehicle, 'chassisNumber': null, 'details': null},
  'numberPending': vehicle == null,
};

void main() {
  group('models', () {
    test('a pending E-rickshaw loan: purpose, "Number pending · 38 days", no number', () {
      final l = LoanPreview.fromJson(rickshawJson());
      expect(l.purpose, LoanPurpose.eRickshaw);
      expect(l.purposeLabel, 'E-rickshaw');
      expect(l.asset, isNull);
      expect(l.numberPending, isTrue);
      expect(l.daysSinceGiven, 38);
      expect(l.numberPendingText, 'Number pending · 38 days');
      expect(l.purposeLine, 'E-rickshaw · Number pending');
    });

    test('with a number: shown, searchable by any part / spacing / case', () {
      final l = LoanPreview.fromJson(rickshawJson(vehicle: 'UP 32 AB 1234'));
      expect(l.purposeLine, 'E-rickshaw · UP 32 AB 1234');
      for (final q in ['up32ab', '32-ab 12', '1234', 'UP 32 AB 1234']) {
        expect(l.matchesNumber(q), isTrue, reason: q);
      }
      expect(l.matchesNumber('U'), isFalse); // too short
      expect(l.matchesNumber('9999'), isFalse);
    });

    test('older loans have none of it and still read fine', () {
      final l = LoanPreview.fromJson(savedJson());
      expect([l.purpose, l.asset, l.purposeLine, l.numberPending], [null, null, null, false]);
      expect(l.assetHistory, isEmpty);
      expect(l.warnings, isEmpty);
    });

    test('"Other" shows the lender\'s text; history and warnings are read', () {
      final l = LoanPreview.fromJson({
        ...savedJson(),
        'purpose': 'other',
        'purposeOther': 'Sewing machine',
        'assetHistory': [
          {
            'at': '2027-01-02T10:00:00.000Z',
            'changes': [
              {'field': 'vehicleNumber', 'from': null, 'to': 'UP 32 AB 1234'},
              {'field': 'purpose', 'from': 'battery', 'to': 'other'},
            ],
          },
        ],
        'warnings': [
          {'code': 'VEHICLE_NUMBER_IN_USE', 'message': 'Vehicle number UP 32 AB 1234 is already on Loan-3 of Ramesh.', 'loanId': 'l3'},
        ],
      });
      expect(l.purposeLabel, 'Sewing machine');
      final c = l.assetHistory.single.changes;
      expect('${c[0].label}: ${c[0].show(c[0].from)} → ${c[0].show(c[0].to)}', 'Vehicle number: — → UP 32 AB 1234');
      expect('${c[1].show(c[1].from)} → ${c[1].show(c[1].to)}', 'Battery → Other');
      expect(l.warnings.single.code, 'VEHICLE_NUMBER_IN_USE');
    });

    test('draft sends purpose and numbers only when given; checks numbers like the server', () {
      final base = LoanDraft(givenOn: DateTime(2027, 1, 5), principal: 1000);
      expect(base.toJson().containsKey('purpose'), isFalse);
      expect(base.toJson().containsKey('asset'), isFalse);
      final d = base.copyWith(
        purpose: LoanPurpose.eRickshaw,
        vehicleNumber: ' up32ab1234 ',
        chassisNumber: '',
        assetDetails: 'Treo',
      );
      expect(d.toJson()['purpose'], 'e_rickshaw');
      expect(d.toJson()['asset'], {'vehicleNumber': 'up32ab1234', 'details': 'Treo'});
      expect(d.copyWith(purpose: LoanPurpose.other, purposeOther: 'Cow').toJson()['purposeOther'], 'Cow');
      expect(d.copyWith(purpose: null).toJson().containsKey('purpose'), isFalse);
      // Same rules as the server: letters / numbers / spaces / -, 4–15 (vehicle), 5–25 (chassis).
      expect(base.copyWith(vehicleNumber: 'UP#1').assetProblem, contains('letters, numbers'));
      expect(base.copyWith(vehicleNumber: 'U1').assetProblem, contains('4–15'));
      expect(base.copyWith(chassisNumber: 'AB12').assetProblem, contains('5–25'));
      expect(base.copyWith(vehicleNumber: 'U1').missing, contains('Vehicle number'));
      expect(base.copyWith(vehicleNumber: '').assetProblem, isNull); // empty = add later
    });

    test('borrower list search finds a borrower by a number on their loans', () {
      final b = BorrowerModel.fromJson({
        'id': 'b1',
        'name': 'Sita',
        'mobile': '9000000001',
        'vehicleNumbers': ['UP 32 AB 1234', 'MBX123AB456'],
      });
      final other = BorrowerModel.fromJson({'id': 'b2', 'name': 'Gita', 'mobile': '9000000002'});
      final state = BorrowersState(status: BorrowersStatus.success, all: [b, other]);
      for (final q in ['up32ab', '32 ab-12', 'ab456']) {
        expect(state.copyWith(query: q).visible.map((x) => x.name), ['Sita'], reason: q);
      }
      expect(other.vehicleNumbers, isEmpty);
    });
  });

  test('HTTP: PATCH /loans/:id/asset, numberPending filter and count, warnings kept', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = FakeAdapter((o) {
      if (o.path == '/loans/counts') {
        return (200, {'success': true, 'data': {'counts': {'active': 3}, 'numberPending': 2}});
      }
      if (o.path == '/loans') {
        return (200, {'success': true, 'data': {'items': <dynamic>[], 'nextCursor': null}});
      }
      return (200, {
        'success': true,
        'data': {
          'loan': rickshawJson(vehicle: 'UP 32 AB 1234'),
          'warnings': [
            {'code': 'VEHICLE_NUMBER_IN_USE', 'message': 'Already on Loan-3', 'loanId': 'l3'},
          ],
        },
      });
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))..httpClientAdapter = adapter;
    final repo = LoansRepositoryImpl(DioClient(storage: SecureStorage(), dio: dio));

    final l = await repo.updateAsset('l1', {'vehicleNumber': 'up32ab1234'});
    expect(adapter.requests.last.method, 'PATCH');
    expect(adapter.requests.last.path, '/loans/l1/asset');
    expect(adapter.requests.last.data, {'vehicleNumber': 'up32ab1234'});
    expect(l.asset!.vehicleNumber, 'UP 32 AB 1234');
    expect(l.warnings.single.message, 'Already on Loan-3');

    await repo.listLoans(numberPending: true);
    expect(adapter.requests.last.queryParameters['numberPending'], 'true');
    await repo.listLoans();
    expect(adapter.requests.last.queryParameters.containsKey('numberPending'), isFalse);
    expect(await repo.numberPendingCount(), 2);
  });

  group('screens', () {
    testWidgets('purpose chips: tap to choose, tap again to clear; Other asks what for', (tester) async {
      LoanPurpose? chosen;
      final c = [for (var i = 0; i < 4; i++) TextEditingController()];
      Future<void> pump() => tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LoanPurposeFields(
              purpose: chosen,
              onPurpose: (p) => chosen = p,
              purposeOther: c[0],
              vehicleNumber: c[1],
              chassisNumber: c[2],
              details: c[3],
            ),
          ),
        ),
      ));
      await pump();
      expect(field('What is it for?'), findsNothing);
      await tester.tap(find.text('E-rickshaw'));
      expect(chosen, LoanPurpose.eRickshaw);
      await pump();
      expect(find.textContaining('Leave empty, add it later'), findsOneWidget);
      await tester.tap(find.text('E-rickshaw'));
      expect(chosen, isNull);
      chosen = LoanPurpose.other;
      await pump();
      expect(field('What is it for?'), findsOneWidget);
    });

    testWidgets('loan card and loan page: "Number pending · 38 days"; Add number saves only the number', (tester) async {
      final repo = await pumpLoansApp(tester, [LoanPreview.fromJson(rickshawJson())]);
      expect(find.text('E-rickshaw · Number pending · 38 days'), findsOneWidget); // card
      repo.afterAsset = (id, changes) => LoanPreview.fromJson({
        ...rickshawJson(vehicle: 'UP 32 AB 1234'),
        'assetHistory': [
          {
            'at': DateTime.now().toUtc().toIso8601String(),
            'changes': [
              {'field': 'vehicleNumber', 'from': null, 'to': 'UP 32 AB 1234'},
            ],
          },
        ],
      });
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('number-pending')), findsOneWidget);
      expect(find.text('Number pending · 38 days'), findsOneWidget);

      await tester.tap(find.text('Add number'));
      await tester.pumpAndSettle();
      expect(find.text('Only these change. The loan\'s amounts never change.'), findsOneWidget);
      await tester.enterText(field('Vehicle number'), 'up32ab1234');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.assetEdits.single.$1, 'l1');
      expect(repo.assetEdits.single.$2, {'vehicleNumber': 'up32ab1234'});
      expect(find.text('Number pending · 38 days'), findsNothing);
      expect(find.text('UP 32 AB 1234'), findsOneWidget);
      expect(find.text('Changes (1)'), findsOneWidget);
    });

    testWidgets('edit sheet: a bad number is stopped on the phone; nothing changed closes without a call', (tester) async {
      final repo = await pumpLoansApp(tester, [LoanPreview.fromJson(rickshawJson(vehicle: 'UP 32 AB 1234'))]);
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Vehicle number'), 'U1');
      await tester.pump();
      expect(find.textContaining('4–15'), findsOneWidget);
      final save = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'));
      expect(save.onPressed, isNull);
      await tester.enterText(field('Vehicle number'), 'up 32 ab-1234'); // same number, other spacing
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(repo.assetEdits, isEmpty);
    });

    testWidgets('an old loan with nothing set offers "Add purpose / vehicle number"', (tester) async {
      await pumpLoansApp(tester, [LoanPreview.fromJson(savedJson())]);
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      expect(find.text('Add purpose / vehicle number'), findsOneWidget);
    });

    testWidgets('Loans tab: "Number pending" tab lists only those loans', (tester) async {
      final repo = await pumpLoansApp(tester, [
        LoanPreview.fromJson(rickshawJson(id: 'l1')),
        LoanPreview.fromJson({...rickshawJson(id: 'l2', vehicle: 'HR 26 AA 0001'), 'borrower': {'id': 'b2', 'name': 'Ramesh', 'mobile': '9000000003'}}),
      ]);
      expect(find.text('Number pending'), findsOneWidget);
      await tester.ensureVisible(find.text('Number pending')); // tabs scroll sideways
      await tester.pumpAndSettle();
      await tester.tap(find.text('Number pending'));
      await tester.pumpAndSettle();
      expect(repo.pendingAsked.last, isTrue);
      expect(find.text('Sandeep'), findsOneWidget);
      expect(find.text('Ramesh'), findsNothing);
      // Search by vehicle number on the Active tab.
      await tester.ensureVisible(find.text('Active'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Active'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'hr26');
      await tester.pump(const Duration(milliseconds: 400)); // search waits for typing to stop
      await tester.pumpAndSettle();
      expect(find.text('Ramesh'), findsOneWidget);
      expect(find.text('Sandeep'), findsNothing);
    });
  });

  testWidgets('Home: "2 vehicle numbers pending" opens the Loans tab with that list', (tester) async {
    final adapter = await pumpHome(tester, PendingHomeServer());
    expect(find.text('2 vehicle numbers pending'), findsOneWidget);
    // Bring it to the middle of the screen (not under the bottom bar).
    await tester.drag(homeList, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2 vehicle numbers pending'));
    await tester.pumpAndSettle();
    final asked = adapter.requests.where((r) => r.path == '/loans' && r.method == 'GET').toList();
    expect(asked.last.queryParameters['numberPending'], 'true');
  });
}

/// Home server whose dashboard has 2 vehicle numbers pending.
class PendingHomeServer extends HomeServer {
  @override
  (int, Map<String, dynamic>) call(RequestOptions o) {
    final (status, body) = super.call(o);
    if (o.path == '/dashboard') {
      final data = Map<String, dynamic>.from(body['data'] as Map);
      final dash = Map<String, dynamic>.from(data['dashboard'] as Map)..['numberPending'] = 2;
      return (status, {...body, 'data': {...data, 'dashboard': dash}});
    }
    return (status, body);
  }
}
