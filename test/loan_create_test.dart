// Step 2 (Flutter) — "Give loan" form: draft → API body, preview parsing,
// cubit (debounce, step checks, save once) and the full 4-step flow.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/routes/app_routes.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/borrowers/data/models/borrower_model.dart';
import 'package:hisabbook/features/loans/data/loans_repository_impl.dart';
import 'package:hisabbook/features/loans/data/models/loan_draft.dart';
import 'package:hisabbook/features/loans/data/models/loan_preview.dart';
import 'package:hisabbook/features/loans/domain/loans_repository.dart';
import 'package:hisabbook/features/loans/presentation/cubits/create_loan_cubit.dart';
import 'package:hisabbook/features/loans/presentation/pages/create_loan_page.dart';
import 'package:hisabbook/features/loans/presentation/widgets/loan_form_widgets.dart';

import 'helpers/fake_adapter.dart';

const sandeep = BorrowerModel(
  id: 'b1',
  name: 'Sandeep',
  mobile: '9876543210',
  address: BorrowerAddress(city: 'Shamli'),
);

final given = DateTime(2026, 12, 3);

/// Loan A from the client PDF as the server returns it.
Map<String, dynamic> loanAJson({String? id, String? loanNumber, double payout = 100000}) => {
  'id': ?id,
  'loanNumber': ?loanNumber,
  'kind': 'emi',
  'principal': 100000,
  'givenOn': '2026-12-03',
  'payout': payout,
  'charges': payout == 100000
      ? []
      : [
          {'name': 'Processing fee', 'amount': 2500, 'percent': 2.5},
        ],
  'chargesTotal': 100000 - payout,
  'pendingCharges': 0,
  'penalty': {'amount': 590, 'graceDays': 0},
  'installmentCount': 12,
  'installmentAmount': 9833.33,
  'lastInstallmentAmount': 9833.37,
  'firstDueOn': '2027-01-03',
  'lastDueOn': '2027-12-03',
  'closesIn': {'months': 12, 'days': 0},
  'interestTotal': 18000,
  'upfrontInterestAmount': 0,
  'installmentsTotal': 118000,
  'installments': [
    for (var i = 1; i <= 12; i++)
      {
        'no': i,
        'dueOn': '${i == 12 ? 2027 : 2027}-${i.toString().padLeft(2, '0')}-03',
        'principal': i == 12 ? 8333.37 : 8333.33,
        'interest': 1500,
        'total': i == 12 ? 9833.37 : 9833.33,
      },
  ],
};

/// In-memory LoansRepository: answers previews, records every call.
class FakeLoansRepository implements LoansRepository {
  final previews = <LoanDraft>[];
  final creates = <(LoanDraft, String)>[];
  Object? failCreateWith;
  Object? failPreviewWith;
  Duration previewDelay = Duration.zero;

  @override
  Future<LoanPreview> previewLoan(LoanDraft draft) async {
    previews.add(draft);
    if (previewDelay > Duration.zero) await Future<void>.delayed(previewDelay);
    if (failPreviewWith != null) throw failPreviewWith!;
    final fee = draft.charges.isEmpty ? 0 : 2500;
    return LoanPreview.fromJson(loanAJson(payout: 100000.0 - fee));
  }

  @override
  Future<LoanPreview> createLoan(LoanDraft draft, {required String idempotencyKey}) async {
    creates.add((draft, idempotencyKey));
    if (failCreateWith != null) {
      final e = failCreateWith!;
      failCreateWith = null; // next try works
      throw e;
    }
    return LoanPreview.fromJson(loanAJson(id: 'l1', loanNumber: 'Loan-1'));
  }

  /// Corrections sent (loan id, form); [afterCorrect] is what the server sends back.
  final corrections = <(String, LoanDraft)>[];
  LoanPreview Function(String id, LoanDraft draft)? afterCorrect;
  Object? failCorrectWith;

  @override
  Future<LoanPreview> correctLoan(String loanId, LoanDraft draft) async {
    corrections.add((loanId, draft));
    if (failCorrectWith != null) throw failCorrectWith!;
    return afterCorrect?.call(loanId, draft) ??
        LoanPreview.fromJson(loanAJson(id: loanId, loanNumber: draft.loanNumber));
  }

  @override
  Future<String> nextLoanNumber() async => 'Loan-1';

  /// Asset edits sent (loan id, changes); [afterAsset] is what the server sends back.
  final assetEdits = <(String, Map<String, dynamic>)>[];
  LoanPreview Function(String id, Map<String, dynamic> changes)? afterAsset;
  Object? failAssetWith;

  @override
  Future<LoanPreview> updateAsset(String id, Map<String, dynamic> changes) async {
    assetEdits.add((id, changes));
    if (failAssetWith != null) {
      final e = failAssetWith!;
      failAssetWith = null;
      throw e;
    }
    final next = afterAsset?.call(id, changes) ?? saved.firstWhere((l) => l.id == id);
    final i = saved.indexWhere((l) => l.id == id);
    if (i >= 0) saved[i] = next;
    return next;
  }

  @override
  Future<int> numberPendingCount() async => saved.where((l) => l.numberPending).length;

  /// The numberPending flag of each list call.
  final pendingAsked = <bool>[];
  /// The "Assigned to" filter sent with each list call.
  final assignedToAsked = <String?>[];

  /// Saved loans for the list / details screens.
  final saved = <LoanPreview>[];
  final listCalls = <({LoanStatus? status, String? borrowerId, String? search, String? cursor})>[];
  int pageSize = 20;
  Object? failListWith;

  @override
  Future<LoanPage> listLoans({
    LoanStatus? status,
    String? borrowerId,
    String? search,
    String? cursor,
    int limit = 20,
    bool numberPending = false,
    String? assignedTo,
  }) async {
    listCalls.add((status: status, borrowerId: borrowerId, search: search, cursor: cursor));
    pendingAsked.add(numberPending);
    assignedToAsked.add(assignedTo);
    if (failListWith != null) throw failListWith!;
    final q = (search ?? '').toLowerCase();
    final all = saved
        .where((l) => status == null || l.status == status)
        .where((l) => borrowerId == null || l.borrowerId == borrowerId)
        .where(
          (l) =>
              assignedTo == null ||
              (assignedTo == 'self'
                  ? (l.assignedTo ?? '').isEmpty
                  : (l.assignedTo ?? '').toLowerCase() == assignedTo.toLowerCase()),
        )
        .where((l) => !numberPending || l.numberPending)
        .where((l) =>
            q.isEmpty ||
            (l.borrowerName ?? '').toLowerCase().contains(q) ||
            (l.loanNumber ?? '').toLowerCase().contains(q) ||
            l.matchesNumber(q))
        .toList();
    final start = cursor == null ? 0 : int.parse(cursor);
    final end = (start + pageSize).clamp(0, all.length);
    return LoanPage(all.sublist(start, end), end < all.length ? '$end' : null);
  }

  @override
  Future<Map<LoanStatus, int>> loanCounts() async => {
    for (final s in LoanStatus.values) s: saved.where((l) => l.status == s).length,
  };

  @override
  Future<LoanPreview> getLoanDetails(String id) async => saved.firstWhere((l) => l.id == id);
}

LoanDraft draftA() => LoanDraft(
  borrowerId: 'b1',
  principal: 100000,
  givenOn: given,
  ratePercent: 18,
  ratePer: RatePer.loan,
  count: 12,
);

void main() {
  // -------------------------------------------------------------------------
  group('LoanDraft.toJson (API body)', () {
    test('EMI loan A', () {
      expect(draftA().toJson(), {
        'kind': 'emi',
        'borrowerId': 'b1',
        'principal': 100000.0,
        'givenOn': '2026-12-03',
        'charges': <Map<String, dynamic>>[],
        'chargesCollection': 'deduct',
        'penalty': {'amount': 0.0, 'graceDays': 0},
        'interest': {'mode': 'rate', 'method': 'flat', 'ratePercent': 18.0, 'ratePer': 'loan'},
        'upfrontInterest': false,
        'emi': {'count': 12, 'frequency': 'monthly'},
      });
    });

    test('daily sends sorted weekdays; custom first date; loan number and note trimmed', () {
      final body = draftA()
          .copyWith(
            frequency: Frequency.daily,
            weekdays: {6, 1, 3},
            firstDueOn: DateTime(2026, 12, 5),
            loanNumber: '  Loan-9 ',
            note: ' shop ',
          )
          .toJson();
      expect(body['emi'], {'count': 12, 'frequency': 'daily', 'weekdays': [1, 3, 6], 'firstDueOn': '2026-12-05', 'firstDueGrace': true});
      expect(body['loanNumber'], 'Loan-9');
      expect(body['note'], 'shop');
    });

    test('reducing is sent as flat when the rate is "on the loan amount"', () {
      final body = draftA().copyWith(method: InterestMethod.reducing).toJson();
      expect((body['interest'] as Map)['method'], 'flat');
      final perMonth = draftA().copyWith(method: InterestMethod.reducing, ratePer: RatePer.month);
      expect((perMonth.toJson()['interest'] as Map)['method'], 'reducing');
    });

    test('upfront interest is only sent for flat loans with interest', () {
      expect(draftA().copyWith(upfrontInterest: true).toJson()['upfrontInterest'], true);
      final reducing = draftA().copyWith(
        upfrontInterest: true,
        method: InterestMethod.reducing,
        ratePer: RatePer.month,
      );
      expect(reducing.toJson()['upfrontInterest'], false);
      final none = draftA().copyWith(upfrontInterest: true, interestMode: InterestMode.none);
      expect(none.toJson()['upfrontInterest'], false);
      expect(none.toJson()['interest'], {'mode': 'none'});
    });

    test('fixed amount, one-time and byaj shapes', () {
      final amount = draftA().copyWith(interestMode: InterestMode.amount, interestAmount: 15000.0);
      expect(amount.toJson()['interest'], {'mode': 'amount', 'amount': 15000.0});

      final oneTime = draftA().copyWith(kind: LoanKind.oneTime, dueOn: DateTime(2027, 3, 3));
      expect(oneTime.toJson()['kind'], 'one_time');
      expect(oneTime.toJson()['dueOn'], '2027-03-03');
      expect(oneTime.toJson().containsKey('emi'), isFalse);

      final byaj = draftA().copyWith(kind: LoanKind.byaj, ratePercent: 2.0, ratePer: RatePer.year);
      expect(byaj.toJson()['interest'], {'ratePercent': 2.0, 'ratePer': 'year', 'method': 'flat'});
      expect(byaj.toJson().containsKey('emi'), isFalse);
    });

    test('a charge switched to % keeps its unit while the value is empty', () {
      const empty = LoanCharge(name: 'Fee', isPercent: true);
      expect(empty.isPercent, isTrue);
      expect(empty.toJson(), {'name': 'Fee', 'percent': 0});
      expect(const LoanCharge(name: 'Fee').isPercent, isFalse);
    });

    test('charges as ₹ or %, blank names left out', () {
      final body = draftA().copyWith(
        charges: const [
          LoanCharge(name: 'Processing fee', percent: 2.5),
          LoanCharge(name: 'Insurance', amount: 500),
          LoanCharge(name: '  '),
        ],
        chargesCollection: ChargesCollection.separate,
      ).toJson();
      expect(body['charges'], [
        {'name': 'Processing fee', 'percent': 2.5},
        {'name': 'Insurance', 'amount': 500.0},
      ]);
      expect(body['chargesCollection'], 'separate');
    });

    test('what is missing before numbers can be worked out', () {
      expect(draftA().missing, isNull);
      expect(draftA().copyWith(principal: null).missing, 'Enter the loan amount');
      expect(draftA().copyWith(ratePercent: null).missing, 'Enter the interest rate');
      expect(draftA().copyWith(count: null).missing, 'Enter the number of EMIs');
      expect(
        draftA().copyWith(frequency: Frequency.daily, weekdays: <int>{}).missing,
        'Choose at least one collection day',
      );
      expect(draftA().copyWith(kind: LoanKind.oneTime).missing, 'Choose the due date');
      expect(draftA().copyWith(interestMode: InterestMode.none, ratePercent: null).missing, isNull);
    });
  });

  // -------------------------------------------------------------------------
  group('LoanPreview.fromJson', () {
    test('reads loan A', () {
      final p = LoanPreview.fromJson(loanAJson(payout: 97500, id: 'x', loanNumber: 'Loan-3'));
      expect(p.loanNumber, 'Loan-3');
      expect(p.installmentAmount, 9833.33);
      expect(p.lastInstallmentAmount, 9833.37);
      expect(p.installments, hasLength(12));
      expect(p.installments.first.dueOn, DateTime(2027, 1, 3));
      expect(p.payout, 97500);
      expect(p.charges.single.percent, 2.5);
      expect(p.totalToCollect, 118000);
      expect(p.closesInText, '12 months');
    });

    test('closes-in text', () {
      LoanPreview withClose(int m, int d) =>
          LoanPreview.fromJson({...loanAJson(), 'closesIn': {'months': m, 'days': d}});
      expect(withClose(1, 15).closesInText, '1 month 15 days');
      expect(withClose(0, 1).closesInText, '1 day');
    });
  });

  test('inr(): Indian grouping with paise only when needed', () {
    expect(inr(118000), '₹1,18,000');
    expect(inr(9833.33), '₹9,833.33');
    expect(inr(9833.3), '₹9,833.30');
    expect(inr(0.5), '₹0.50');
  });

  // -------------------------------------------------------------------------
  group('LoansRepositoryImpl over HTTP', () {
    test('preview posts the draft; create sends the Idempotency-Key header', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final adapter = FakeAdapter((o) => (
        o.path.endsWith('/next-number') ? 200 : (o.path.endsWith('/preview') ? 200 : 201),
        {
          'success': true,
          'data': o.path.endsWith('/next-number')
              ? {'loanNumber': 'Loan-7'}
              : {'loan': loanAJson(id: o.path.endsWith('/preview') ? null : 'l1')},
        },
      ));
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))..httpClientAdapter = adapter;
      final repo = LoansRepositoryImpl(DioClient(storage: SecureStorage(), dio: dio));

      final p = await repo.previewLoan(draftA());
      expect(p.installmentAmount, 9833.33);
      expect(adapter.requests.last.path, '/loans/preview');
      expect((adapter.requests.last.data as Map)['kind'], 'emi');

      final saved = await repo.createLoan(draftA(), idempotencyKey: 'key-123456789');
      expect(saved.id, 'l1');
      expect(adapter.requests.last.path, '/loans');
      expect(adapter.requests.last.headers['Idempotency-Key'], 'key-123456789');

      expect(await repo.nextLoanNumber(), 'Loan-7');
    });
  });

  // -------------------------------------------------------------------------
  group('CreateLoanCubit', () {
    late FakeLoansRepository repo;
    CreateLoanCubit make({BorrowerModel? borrower = sandeep}) => CreateLoanCubit(
      repo,
      borrower: borrower,
      today: given,
      debounce: const Duration(milliseconds: 20),
      newIdempotencyKey: () => 'form-key-1',
    );

    setUp(() => repo = FakeLoansRepository());

    // Debounce is 20 ms; wait well past it so a busy machine never makes this flaky.
    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 250));

    test('starts on the loan step for the borrower, with today and Loan-1', () async {
      final cubit = make();
      expect(cubit.state.draft.borrowerId, 'b1');
      expect(cubit.state.draft.givenOn, given);
      await cubit.init();
      expect(cubit.state.draft.loanNumber, 'Loan-1');
      await cubit.close();
    });

    test('a typed loan number is not replaced by the suggestion', () async {
      final cubit = make()..update((d) => d.copyWith(loanNumber: 'Gold/1'));
      await cubit.init();
      expect(cubit.state.draft.loanNumber, 'Gold/1');
      await cubit.close();
    });

    test('no preview call until the form has enough; then one call after the pause', () async {
      final cubit = make();
      cubit.update((d) => d.copyWith(principal: 100000.0));
      await settle();
      expect(repo.previews, isEmpty); // rate and kisht count still missing
      expect(cubit.state.previewStatus, PreviewStatus.idle);

      cubit
        ..update((d) => d.copyWith(ratePercent: 1.0, ratePer: RatePer.loan))
        ..update((d) => d.copyWith(ratePercent: 18.0))
        ..update((d) => d.copyWith(count: 12));
      expect(cubit.state.previewStatus, PreviewStatus.loading);
      await settle();
      expect(repo.previews, hasLength(1)); // typing quickly → one request
      expect(repo.previews.single.ratePercent, 18);
      expect(cubit.state.previewStatus, PreviewStatus.ready);
      expect(cubit.state.preview!.installmentAmount, 9833.33);
      await cubit.close();
    });

    test('a slow old answer never overwrites a newer one', () async {
      final cubit = make();
      repo.previewDelay = const Duration(milliseconds: 80);
      cubit.update((_) => draftA());
      await Future<void>.delayed(const Duration(milliseconds: 30)); // first request in flight
      repo.previewDelay = Duration.zero;
      cubit.update((d) => d.copyWith(principal: null)); // form no longer complete
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(cubit.state.preview, isNull);
      expect(cubit.state.previewStatus, PreviewStatus.idle);
      await cubit.close();
    });

    test('server error message is shown', () async {
      final cubit = make();
      repo.failPreviewWith = ApiException('Reducing interest needs a rate per year, month or week');
      cubit.update((_) => draftA());
      await settle();
      expect(cubit.state.previewStatus, PreviewStatus.failure);
      expect(cubit.state.previewError, contains('Reducing interest needs'));
      await cubit.close();
    });

    test('Next stays on the step and says what is missing', () async {
      final noBorrower = make(borrower: null);
      noBorrower.next();
      expect(noBorrower.state.step, CreateLoanStep.loan);
      expect(noBorrower.state.stepError, 'Choose who you are giving the loan to');
      noBorrower.selectBorrower(sandeep);
      noBorrower.next();
      expect(noBorrower.state.stepError, 'Enter the loan amount');
      noBorrower.update((d) => d.copyWith(principal: 5000.0));
      expect(noBorrower.state.stepError, isNull); // typing clears it
      noBorrower.next();
      expect(noBorrower.state.step, CreateLoanStep.interest);
      noBorrower.next();
      expect(noBorrower.state.stepError, 'Enter the interest rate');
      await noBorrower.close();
    });

    test('a charge without amount stops the charges step', () async {
      final cubit = make()..update((_) => draftA().copyWith(charges: const [LoanCharge(name: 'Insurance')]));
      cubit
        ..goTo(CreateLoanStep.loan)
        ..next()
        ..next()
        ..next();
      expect(cubit.state.step, CreateLoanStep.charges);
      expect(cubit.state.stepError, 'Enter the amount for Insurance');
      await cubit.close();
    });

    test('back walks the steps; false on the first', () async {
      final cubit = make()..update((_) => draftA());
      cubit.next();
      expect(cubit.back(), isTrue);
      expect(cubit.state.step, CreateLoanStep.loan);
      expect(cubit.back(), isFalse);
      await cubit.close();
    });

    test('save: one key for the form, so a retry after an error cannot make two loans', () async {
      final cubit = make()..update((_) => draftA());
      await settle();
      for (var i = 0; i < 4; i++) {
        cubit.next();
      }
      await settle();
      expect(cubit.state.step, CreateLoanStep.review);
      expect(cubit.state.canSave, isTrue);

      repo.failCreateWith = Exception('socket closed');
      await cubit.save();
      expect(cubit.state.saveStatus, SaveStatus.failure);
      expect(cubit.state.saveError, contains('Check your internet'));

      await cubit.save();
      expect(cubit.state.saveStatus, SaveStatus.saved);
      expect(cubit.state.saved!.loanNumber, 'Loan-1');
      expect(repo.creates.map((c) => c.$2), ['form-key-1', 'form-key-1']);
      await cubit.close();
    });

    test('a loan number already used: clear message pointing to the first step', () async {
      final cubit = make()..update((_) => draftA());
      await settle();
      for (var i = 0; i < 4; i++) {
        cubit.next();
      }
      await settle();
      repo.failCreateWith = ApiException(
        'Loan-1 is already used. Choose another loan number.',
        statusCode: 409,
        code: 'LOAN_NUMBER_TAKEN',
      );
      await cubit.save();
      expect(cubit.state.saveError, contains('change it on the first step'));
      await cubit.close();
    });

    // BUG-8: Save timed out but was saved; the lender changed the amount and saved again.
    test('loan already saved with other details: server message shown, key kept (no second loan)', () async {
      final cubit = make()..update((_) => draftA());
      await settle();
      for (var i = 0; i < 4; i++) {
        cubit.next();
      }
      await settle();
      repo.failCreateWith = ApiException(
        'Loan-1 for ₹1,00,000 was already saved a moment ago. Check Loans before adding again.',
        statusCode: 409,
        code: 'LOAN_ALREADY_SAVED',
      );
      await cubit.save();
      expect(cubit.state.saveStatus, SaveStatus.failure);
      expect(
        cubit.state.saveError,
        'Loan-1 for ₹1,00,000 was already saved a moment ago. Check Loans before adding again.',
      );
      // Trying again still sends the same key: the server can never make a second loan.
      repo.failCreateWith = ApiException('again', statusCode: 409, code: 'LOAN_ALREADY_SAVED');
      await cubit.save();
      expect(repo.creates.map((c) => c.$2), ['form-key-1', 'form-key-1']);
      await cubit.close();
    });

    test('cannot save while the numbers are not ready', () async {
      final cubit = make()..update((_) => draftA());
      expect(cubit.state.canSave, isFalse); // still loading
      await cubit.save();
      expect(repo.creates, isEmpty);
      await cubit.close();
    });
  });

  // -------------------------------------------------------------------------
  group('Give loan page (widget)', () {
    Future<FakeLoansRepository> pumpForm(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final repo = FakeLoansRepository();
      await tester.pumpWidget(
        RepositoryProvider<LoansRepository>.value(
          value: repo,
          child: MaterialApp(
            theme: AppTheme.light,
            onGenerateRoute: AppRoutes.onGenerateRoute,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => CreateLoanPage.open(context, borrower: sandeep),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return repo;
    }

    Finder field(String label) => find.ancestor(
      of: find.textContaining(label),
      matching: find.byType(TextField),
    );

    Future<void> tapButton(WidgetTester tester, String text) async {
      await tester.tap(find.widgetWithText(FilledButton, text));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
    }

    testWidgets('fills all 4 steps, reviews and saves loan A', (tester) async {
      final repo = await pumpForm(tester);
      expect(find.text('Give loan'), findsOneWidget);
      expect(find.text('Sandeep'), findsWidgets);
      expect(find.text('Loan-1'), findsOneWidget); // suggested number filled in
      expect(find.text('Enter the interest rate'), findsNothing); // later step's hint hidden

      // Step 1: Loan
      await tester.enterText(field('Loan amount'), '100000');
      await tapButton(tester, 'Next');

      // Step 2: Interest — 18% on the loan amount
      await tester.enterText(field('Interest rate'), '18');
      await tester.tap(find.text('On loan amount'));
      await tester.pumpAndSettle();
      expect(find.textContaining('= ₹18,000 interest in total'), findsOneWidget);
      await tapButton(tester, 'Next');

      // Step 3: Charges — add a 2.5% processing fee
      await tester.tap(find.text('Processing fee'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('%').last); // switch to % while still empty
      await tester.pumpAndSettle();
      await tester.enterText(field('Percent of loan'), '2.5');
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      await tapButton(tester, 'Next');

      // Step 4: Repayment — 12 monthly kishte
      await tester.enterText(field('Number of EMIs'), '12');
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(find.text('EMI ₹9,833.33 × 12'), findsOneWidget);
      await tapButton(tester, 'Review loan');

      // Review
      expect(find.text('Review loan'), findsOneWidget);
      expect(find.text('₹97,500'), findsWidgets);
      expect(find.textContaining('cannot be edited or deleted'), findsOneWidget);
      await tapButton(tester, 'Save loan');

      expect(repo.creates, hasLength(1));
      final sent = repo.creates.single.$1;
      expect(sent.principal, 100000);
      expect(sent.ratePercent, 18);
      expect(sent.ratePer, RatePer.loan);
      expect(sent.count, 12);
      expect(sent.charges.single.toJson(), {'name': 'Processing fee', 'percent': 2.5});
      // Back on the opener with the saved message.
      expect(find.text('open'), findsOneWidget);
      expect(find.textContaining('Loan-1 saved'), findsOneWidget);
    });

    testWidgets('loan type: only EMI and One-time (no Byaj)', (tester) async {
      await pumpForm(tester);
      expect(find.text('Loan type'), findsOneWidget);
      expect(find.text('EMI'), findsOneWidget);
      expect(find.text('One-time'), findsOneWidget);
      expect(find.text('Byaj'), findsNothing);
      expect(find.textContaining('Byaj every month'), findsNothing);

      await tester.tap(find.text('One-time'));
      await tester.pumpAndSettle();
      expect(find.text('Paid back all at once on one date.'), findsOneWidget);
      await tester.tap(find.text('EMI'));
      await tester.pumpAndSettle();
      expect(find.text('Paid back in EMIs: daily, weekly or monthly.'), findsOneWidget);
    });

    testWidgets('interest is always Flat: no Reducing / bank style choice', (tester) async {
      await pumpForm(tester);
      await tester.enterText(field('Loan amount'), '100000');
      await tapButton(tester, 'Next');
      expect(find.text('Interest type'), findsNothing);
      expect(find.textContaining('Reducing'), findsNothing);
      expect(find.textContaining('bank style'), findsNothing);
      expect(find.text('Flat interest: on the full loan amount, same in every EMI.'), findsOneWidget);
    });

    testWidgets('every loan sent to the server is flat, EMI and One-time alike', (tester) async {
      final repo = await pumpForm(tester);
      await tester.enterText(field('Loan amount'), '50000');
      await tapButton(tester, 'Next');
      await tester.enterText(field('Interest rate'), '2'); // 2% a month: reducing was possible before
      await tester.pumpAndSettle();
      await tapButton(tester, 'Next');
      await tapButton(tester, 'Next');
      await tester.enterText(field('Number of EMIs'), '10');
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(repo.previews, isNotEmpty);
      for (final d in repo.previews) {
        expect(d.kind, LoanKind.emi);
        expect((d.toJson()['interest'] as Map)['method'], 'flat');
      }

      // One-time with a rate per month (the form's default): flat too.
      final oneTime = LoanDraft(
        givenOn: DateTime(2026, 12, 3),
        kind: LoanKind.oneTime,
        principal: 50000,
        ratePercent: 2,
        dueOn: DateTime(2027, 3, 3),
      );
      expect((oneTime.toJson()['interest'] as Map)['method'], 'flat');
    });

    testWidgets('Next without an amount shows why', (tester) async {
      await pumpForm(tester);
      await tapButton(tester, 'Next');
      expect(find.text('Enter the loan amount'), findsWidgets);
      expect(find.text('Loan type'), findsOneWidget); // still on step 1
    });

    testWidgets('"per month" rate shows a clear warning', (tester) async {
      await pumpForm(tester);
      await tester.enterText(field('Loan amount'), '100000');
      await tapButton(tester, 'Next');
      await tester.enterText(field('Interest rate'), '18');
      await tester.pumpAndSettle();
      expect(find.textContaining('18% every month = ₹18,000 each month'), findsOneWidget);
    });

    testWidgets('back from step 2 returns to step 1 with the amount kept', (tester) async {
      await pumpForm(tester);
      await tester.enterText(field('Loan amount'), '5000');
      await tapButton(tester, 'Next');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Loan type'), findsOneWidget);
      expect(find.text('5000'), findsOneWidget);
    });

    testWidgets('leaving with typed values asks first', (tester) async {
      await pumpForm(tester);
      await tester.enterText(field('Loan amount'), '5000');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
    });
  });
}
