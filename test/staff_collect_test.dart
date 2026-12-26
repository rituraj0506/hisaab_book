// Employee panel, Feature 4: the employee collects, gives a receipt, sees the status.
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
import 'package:hisabbook/features/documents/receipt_sheet.dart';
import 'package:hisabbook/features/staff/data/collection_receipt.dart';
import 'package:hisabbook/features/staff/data/models/staff_models.dart';
import 'package:hisabbook/features/staff/data/staff_repository_impl.dart';
import 'package:hisabbook/features/staff/domain/staff_repository.dart';
import 'package:hisabbook/features/staff/presentation/pages/my_collections_page.dart';
import 'package:hisabbook/features/staff/presentation/pages/staff_borrower_page.dart';
import 'package:pdf/widgets.dart' as pw;

import 'employees_test.dart' show ok;
import 'helpers/fake_adapter.dart';
import 'staff_test.dart' show lateDetails;

Map<String, dynamic> collectionJson({
  String id = 'c1',
  String receiptNo = 'C-0001',
  String status = 'pending',
  num amount = 2200,
  String purpose = 'kisht',
  String kind = 'emi',
  String? reason,
}) => {
  'id': id,
  'receiptNo': receiptNo,
  'status': status,
  'amount': amount,
  'date': '2026-12-25',
  'mode': 'upi',
  'purpose': purpose,
  'note': 'UPI 55',
  'reason': reason,
  'createdAt': '2026-12-25T06:30:00.000Z',
  'employeeName': 'Suresh Collector',
  'borrower': {'id': 'b1', 'name': 'Late Person', 'mobile': '9876500001'},
  'loan': {'id': 'l1', 'loanNumber': 'Loan-7', 'kind': kind},
  'lender': {'name': 'Ramesh Traders', 'mobile': '9811111111'},
};
StaffCollection collection({
  String status = 'pending',
  String purpose = 'kisht',
  String kind = 'emi',
  String? reason,
}) => StaffCollection.fromJson(
  collectionJson(status: status, purpose: purpose, kind: kind, reason: reason),
);

final private = RegExp(
  'interest|principal|byaj|total|outstanding|left',
  caseSensitive: false,
);

void main() {
  late FakeAdapter adapter;
  late (int, Map<String, dynamic>) Function(RequestOptions o) onCollect;
  late List<Map<String, dynamic>> saved;
  late bool canCollect;
  late num waiting;
  late num waitingPenalty;

  (int, Map<String, dynamic>) server(RequestOptions o) {
    if (o.path == '/staff/loans/l1/collections') return onCollect(o);
    if (o.path == '/staff/collections') {
      final older = o.queryParameters['before'] != null;
      return ok({
        'items': older
            ? [
                collectionJson(
                  id: 'c0',
                  receiptNo: 'C-0000',
                  status: 'approved',
                ),
              ]
            : saved,
        'next': older || saved.length < 2 ? null : 'c1',
      });
    }
    if (o.path.endsWith('/cancel')) {
      saved = [collectionJson(status: 'cancelled')];
      return ok({'collection': saved.first});
    }
    final loan = (lateDetails['loans']! as List).first as Map<String, dynamic>;
    return ok({
      'borrower': {
        ...lateDetails,
        'canCollect': canCollect,
        'loans': [
          {
            ...loan,
            'waiting': waiting,
            'waitingPenalty': waitingPenalty,
            'collectFrom': '2026-12-04',
          },
        ],
      },
    });
  }

  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    adapter = FakeAdapter(server);
    final client = DioClient(
      storage: SecureStorage(),
      dio: Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter,
    );
    await tester.pumpWidget(
      RepositoryProvider<StaffRepository>(
        create: (_) => StaffRepositoryImpl(client),
        child: MaterialApp(theme: AppTheme.light, home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  final borrowerPage = StaffBorrowerPage(
    borrower: StaffBorrower.fromJson(lateDetails),
  );
  Iterable<RequestOptions> posts() =>
      adapter.requests.where((r) => r.method == 'POST');

  setUp(() {
    saved = [];
    canCollect = true;
    waiting = 0;
    waitingPenalty = 0;
    onCollect = (o) =>
        ok({'collection': collectionJson(amount: (o.data as Map)['amount'])});
  });

  testWidgets(
    'collect: chip, UPI, note → saved once → receipt; page loads again',
    (tester) async {
      await pump(tester, borrowerPage);
      await tap(tester, 'Collect');
      expect(find.text('Enter the amount'), findsOneWidget);
      await tap(tester, 'Late + today ₹5,600');
      await tap(tester, 'UPI');
      await tester.enterText(find.byType(TextField).last, ' UPI 55 ');
      await tap(tester, 'Collect ₹5,600');
      final post = posts().single;
      final now = DateTime.now();
      expect(post.data, {
        'amount': 5600.0,
        'date':
            '${now.year}-${'${now.month}'.padLeft(2, '0')}-${'${now.day}'.padLeft(2, '0')}',
        'mode': 'upi',
        'purpose': 'kisht',
        'note': 'UPI 55',
      });
      expect((post.headers['Idempotency-Key'] as String).length, 24);
      expect(find.text('Receipt C-0001'), findsOneWidget);
      expect(
        find.text('Subject to confirmation by Ramesh Traders'),
        findsOneWidget,
      );
      expect(find.textContaining(private), findsNothing);
      expect(adapter.paths.where((p) => p == '/staff/borrowers/b1').length, 2);
    },
  );

  testWidgets('more than what is due: asks first', (tester) async {
    await pump(tester, borrowerPage);
    await tap(tester, 'Collect');
    await tester.enterText(find.byType(TextField).first, '56000.50');
    await tester.pump();
    await tap(tester, 'Collect ₹56,000.50');
    expect(find.text('Due now: ₹5,600'), findsOneWidget);
    expect(find.text('₹50,400.50 will go to the next EMIs'), findsOneWidget);
    expect(find.textContaining(private), findsNothing);
    await tap(tester, 'Cancel');
    expect(posts(), isEmpty);
    // The amount is still there to correct.
    await tap(tester, 'Collect ₹56,000.50');
    await tap(tester, 'Yes, collect');
    expect((posts().single.data as Map)['amount'], 56000.5);
    expect(find.text('Receipt C-0001'), findsOneWidget);
  });

  testWidgets('failed: message stays, trying again uses the same key', (
    tester,
  ) async {
    onCollect = (_) => (500, {'success': false, 'message': 'Server is down'});
    await pump(tester, borrowerPage);
    await tap(tester, 'Collect');
    await tap(tester, 'Due today ₹2,200');
    await tap(tester, 'Collect ₹2,200');
    expect(find.text('Server is down'), findsOneWidget);
    onCollect = (_) => ok({'collection': collectionJson()});
    await tap(tester, 'Collect ₹2,200');
    expect(find.text('Receipt C-0001'), findsOneWidget);
    expect(posts().length, 2);
    expect(posts().map((r) => r.headers['Idempotency-Key']).toSet().length, 1);
  });

  testWidgets('penalty on its own; the EMI amount typed before is cleared', (
    tester,
  ) async {
    await pump(tester, borrowerPage);
    await tap(tester, 'Collect');
    await tap(tester, 'Due today ₹2,200');
    await tap(tester, 'Penalty');
    expect(find.text('Enter the amount'), findsOneWidget);
    await tap(tester, 'Penalty ₹100');
    await tap(tester, 'Collect ₹100');
    expect((posts().single.data as Map)['purpose'], 'penalty');
  });

  testWidgets('already waiting: said on the page and in the sheet', (
    tester,
  ) async {
    waiting = 2200;
    await pump(tester, borrowerPage);
    expect(find.text('Waiting for approval'), findsOneWidget);
    await tap(tester, 'Collect');
    expect(find.textContaining('₹2,200 was already collected'), findsOneWidget);
    // Only what is not collected yet is offered, not the whole due again.
    expect(find.text('Still due ₹3,400'), findsOneWidget);
    expect(find.text('Late + today ₹5,600'), findsNothing);
  });

  testWidgets('the due is collected and waits: only the penalty can be taken', (
    tester,
  ) async {
    waiting = 5600;
    await pump(tester, borrowerPage);
    await tap(tester, 'Collect');
    await tap(tester, 'Penalty ₹100');
    await tap(tester, 'Collect ₹100');
    expect((posts().single.data as Map)['purpose'], 'penalty');
  });

  testWidgets('all of it waits: no Collect button until it is approved', (
    tester,
  ) async {
    waiting = 5700;
    waitingPenalty = 100;
    await pump(tester, borrowerPage);
    expect(find.text('Collect'), findsNothing);
    expect(find.textContaining('Already collected.'), findsOneWidget);
  });

  testWidgets('switched off by the lender: no Collect button', (tester) async {
    canCollect = false;
    await pump(tester, borrowerPage);
    expect(find.text('Loan-7'), findsOneWidget);
    expect(find.text('Collect'), findsNothing);
  });

  testWidgets('My collections: status, reason, older page', (tester) async {
    saved = [
      collectionJson(id: 'c2', receiptNo: 'C-0002'),
      collectionJson(status: 'rejected', reason: 'Cash not received'),
    ];
    await pump(tester, const MyCollectionsPage());
    expect(find.text('Waiting for approval'), findsOneWidget);
    expect(find.text('Rejected: Cash not received'), findsOneWidget);
    await tap(tester, 'Show older');
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('Show older'), findsNothing);
    // A decided one cannot be cancelled.
    await tap(tester, 'Rejected: Cash not received');
    expect(find.text('Cancel this collection'), findsNothing);
  });

  testWidgets('My collections: cancel a wrong one, after asking', (
    tester,
  ) async {
    saved = [collectionJson()];
    await pump(tester, const MyCollectionsPage());
    await tap(tester, 'Late Person');
    await tap(tester, 'Cancel this collection');
    await tap(tester, 'Keep it');
    expect(posts(), isEmpty);
    await tap(tester, 'Cancel this collection');
    await tap(tester, 'Cancel collection');
    expect(posts().single.path, '/staff/collections/c1/cancel');
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('Receipt C-0001'), findsNothing);
  });

  testWidgets('nothing collected yet', (tester) async {
    await pump(tester, const MyCollectionsPage());
    expect(find.text('Nothing collected yet'), findsOneWidget);
  });

  testWidgets('share: text and PDF', (tester) async {
    final texts = <String>[];
    final files = <String>[];
    final (text, pdf, fonts) = (
      ReceiptSheet.shareText,
      ReceiptSheet.sharePdf,
      ReceiptSheet.fonts,
    );
    addTearDown(() {
      ReceiptSheet.shareText = text;
      ReceiptSheet.sharePdf = pdf;
      ReceiptSheet.fonts = fonts;
    });
    ReceiptSheet.shareText = (t) async => texts.add(t);
    ReceiptSheet.sharePdf = (_, name) async => files.add(name);
    ReceiptSheet.fonts = () async =>
        (regular: pw.Font.helvetica(), bold: pw.Font.helveticaBold());
    saved = [collectionJson()];
    await pump(tester, const MyCollectionsPage());
    await tap(tester, 'Late Person');
    await tap(tester, 'Share as text (WhatsApp)');
    expect(texts.single, startsWith('*Collection receipt* C-0001'));
    await tester.runAsync(() async {
      await tester.tap(find.text('Share PDF'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(files, ['akfinance_collection_C-0001.pdf']);
  });

  group('receipt', () {
    test('text: who, whom, how much, by whom; nothing private', () {
      final t = collection().toText();
      for (final s in [
        'Ramesh Traders · Mobile: 9811111111',
        'Received from: Late Person · 9876500001',
        'Loan: Loan-7',
        '*Amount: ₹2,200*',
        'For: EMI',
        'Paid by: UPI',
        'Collected by: Suresh Collector',
        'Subject to confirmation by Ramesh Traders',
      ]) {
        expect(t, contains(s));
      }
      expect(t, isNot(contains(private)));
    });

    test('what it was for, and a refused one says it is not valid', () {
      expect(collection(purpose: 'penalty').purposeLabel, 'Penalty');
      expect(collection(kind: 'byaj').purposeLabel, 'Loan payment');
      expect(
        collection(status: 'approved').toText(),
        contains('Confirmed by Ramesh Traders'),
      );
      expect(
        collection(status: 'rejected', reason: 'No cash').toText(),
        contains('*REJECTED: No cash. This receipt is not valid*'),
      );
      expect(collection(status: 'cancelled').toText(), contains('CANCELLED'));
    });

    test('PDF: one page', () async {
      pw.Font font(String f) => pw.Font.ttf(
        ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync()),
      );
      final fonts = Directory('assets/fonts')
          .listSync()
          .map((f) => f.uri.pathSegments.last)
          .toList();
      final bytes = await buildCollectionReceiptPdf(
        collection(),
        regular: font(fonts.firstWhere((f) => f.contains('Regular'))),
        bold: font(fonts.firstWhere((f) => f.contains('Bold'))),
        compress: false,
      );
      final raw = latin1.decode(bytes);
      expect(raw, startsWith('%PDF'));
      expect(RegExp(r'/Type\s*/Page\b').allMatches(raw).length, 1);
    });
  });
}
