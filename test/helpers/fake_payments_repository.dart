import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/features/documents/statement_models.dart';
import 'package:hisabbook/features/loans/data/models/loan_preview.dart';
import 'package:hisabbook/features/payments/data/models/payment_models.dart';
import 'package:hisabbook/features/payments/domain/payments_repository.dart';
import 'package:hisabbook/features/staff/data/models/staff_models.dart';

/// In-memory PaymentsRepository: interest first (₹1,500 per kisht of loan A),
/// then principal; refuses more than [due]; records every call.
class FakePaymentsRepository implements PaymentsRepository {
  FakePaymentsRepository({this.due = 118000, required this.loanAfter});

  double due;

  /// Penalty still to collect (paid only with purpose penalty).
  double penaltyDue = 0;

  /// The loan the server would send back after a penalty payment (default: [loanAfter]).
  LoanPreview Function(double penaltyLeft)? loanAfterPenalty;

  /// The loan the server would send back after a payment of `paid` in total.
  final LoanPreview Function(double paidSoFar) loanAfter;

  double paidSoFar = 0;
  final previews = <double>[];
  final collects = <({double amount, DateTime date, PaymentMode mode, String? note, String key})>[];

  /// The purpose sent with each preview and payment.
  final purposes = <PaymentPurpose>[];
  final undos = <({String paymentId, String reason})>[];
  final entries = <LedgerEntry>[];
  Object? failCollectWith;
  Object? failUndoWith;

  PaymentSplit _split(double amount) {
    final interest = amount < 1500 ? amount : 1500.0;
    return PaymentSplit(
      interest: interest,
      principal: amount - interest,
      kishte: [KishtSplit(no: 1, interest: interest, principal: amount - interest)],
    );
  }

  void _check(double amount, [PaymentPurpose purpose = PaymentPurpose.kisht]) {
    if (purpose == PaymentPurpose.penalty) {
      if (amount > penaltyDue) {
        throw ApiException('Penalty left is ₹${penaltyDue.toStringAsFixed(2)}. Enter ₹${penaltyDue.toStringAsFixed(2)} or less.', statusCode: 400);
      }
      return;
    }
    if (amount > due) {
      throw ApiException('This is more than the EMIs still due (₹${due.toStringAsFixed(2)}).', statusCode: 400);
    }
  }

  int _receipts = 0;
  String _receiptNo() => 'R-${(++_receipts).toString().padLeft(4, '0')}';

  PaymentSplit _penaltySplit(double amount) =>
      PaymentSplit(penalty: amount, kishte: [KishtSplit(no: 1, penalty: amount)]);

  @override
  Future<PaymentPreview> previewPayment(
    String loanId, {
    required double amount,
    required DateTime date,
    PaymentPurpose purpose = PaymentPurpose.kisht,
  }) async {
    previews.add(amount);
    purposes.add(purpose);
    _check(amount, purpose);
    final penalty = purpose == PaymentPurpose.penalty;
    return PaymentPreview(
      amount: amount,
      date: date,
      split: penalty ? _penaltySplit(amount) : _split(amount),
      closesLoan: !penalty && amount == due && penaltyDue == 0,
      dueBefore: penalty ? penaltyDue : due,
      dueAfter: penalty ? due + penaltyDue - amount : due - amount + penaltyDue,
    );
  }

  @override
  Future<PaymentResult> collectPayment(
    String loanId, {
    required double amount,
    required DateTime date,
    required PaymentMode mode,
    String? note,
    required String idempotencyKey,
    PaymentPurpose purpose = PaymentPurpose.kisht,
  }) async {
    collects.add((amount: amount, date: date, mode: mode, note: note, key: idempotencyKey));
    purposes.add(purpose);
    if (failCollectWith != null) {
      final e = failCollectWith!;
      failCollectWith = null;
      throw e;
    }
    _check(amount, purpose);
    if (purpose == PaymentPurpose.penalty) {
      penaltyDue -= amount;
      final entry = LedgerEntry(
        id: 'p${collects.length}',
        type: LedgerType.payment,
        date: date,
        amount: amount,
        mode: mode,
        note: note,
        split: _penaltySplit(amount),
        canUndo: true,
        purpose: PaymentPurpose.penalty,
        receiptNo: _receiptNo(),
        balanceAfter: ReceiptBalance(kishteLeft: due, penaltyLeft: penaltyDue, total: due + penaltyDue),
        createdAt: DateTime(date.year, date.month, date.day, 17, 42),
      );
      entries.insert(0, entry);
      return (payment: entry, loan: (loanAfterPenalty ?? (_) => loanAfter(paidSoFar))(penaltyDue));
    }
    due -= amount;
    paidSoFar += amount;
    final entry = LedgerEntry(
      id: 'p${collects.length}',
      type: LedgerType.payment,
      date: date,
      amount: amount,
      mode: mode,
      note: note,
      split: _split(amount),
      canUndo: true,
      receiptNo: _receiptNo(),
      balanceAfter: ReceiptBalance(
        kishteLeft: due,
        penaltyLeft: penaltyDue,
        total: due + penaltyDue,
        closed: due == 0 && penaltyDue == 0,
        nextDueOn: due > 0 ? DateTime(2027, 2, 3) : null,
        nextDueAmount: due > 0 ? 9833.33 : null,
      ),
      createdAt: DateTime(date.year, date.month, date.day, 17, 42),
    );
    entries.insert(0, entry);
    return (payment: entry, loan: loanAfter(paidSoFar));
  }

  @override
  Future<LoanPreview> undoPayment(String loanId, String paymentId, {required String reason}) async {
    undos.add((paymentId: paymentId, reason: reason));
    if (failUndoWith != null) throw failUndoWith!;
    final i = entries.indexWhere((e) => e.id == paymentId);
    final e = entries[i];
    entries[i] = LedgerEntry(
      id: e.id,
      type: e.type,
      date: e.date,
      amount: e.amount,
      mode: e.mode,
      split: e.split,
      reversed: true,
      reason: reason,
      receiptNo: e.receiptNo,
      balanceAfter: e.balanceAfter,
      createdAt: e.createdAt,
      purpose: e.purpose,
    );
    due += e.amount;
    paidSoFar -= e.amount;
    return loanAfter(paidSoFar);
  }

  final penalties = <({PenaltyAction action, double amount, int? kishtNo, String reason})>[];

  /// The Idempotency-Key sent with each penalty change.
  final penaltyKeys = <String?>[];

  /// Fail the next penalty change with this.
  Object? failPenaltyWith;

  /// The loan the server sends back after a penalty change (default: unchanged).
  LoanPreview Function(PenaltyAction action, double amount, int? kishtNo)? afterPenalty;

  @override
  Future<LoanPreview> adjustPenalty(
    String loanId, {
    required PenaltyAction action,
    required double amount,
    int? kishtNo,
    required String reason,
    String? idempotencyKey,
  }) async {
    penaltyKeys.add(idempotencyKey);
    if (failPenaltyWith != null) {
      final e = failPenaltyWith!;
      failPenaltyWith = null;
      throw e;
    }
    penalties.add((action: action, amount: amount, kishtNo: kishtNo, reason: reason));
    entries.insert(
      0,
      LedgerEntry(
        id: 'pen${penalties.length}',
        type: action == PenaltyAction.add ? LedgerType.penaltyAdded : LedgerType.penaltyWaived,
        date: DateTime(2027, 1, 5),
        amount: amount,
        kishtNo: kishtNo,
        reason: reason,
      ),
    );
    return afterPenalty?.call(action, amount, kishtNo) ?? loanAfter(paidSoFar);
  }

  SettlementQuote quote = SettlementQuote(
    date: DateTime(2027, 1, 5),
    charges: 0,
    penalty: 0,
    interest: 18000,
    principal: 100000,
    total: 118000,
    maxDiscount: 18000,
  );
  final settles = <({double discount, PaymentMode mode, String key})>[];
  final cancels = <String>[];
  Object? failCancelWith;

  /// Loans the server sends back after settling / cancelling.
  LoanPreview Function()? afterSettle;
  LoanPreview Function()? afterCancel;

  @override
  Future<SettlementQuote> settlementQuote(String loanId, {required DateTime date}) async => quote;

  @override
  Future<PaymentResult> settleLoan(
    String loanId, {
    required DateTime date,
    required double discount,
    required PaymentMode mode,
    String? note,
    required String idempotencyKey,
  }) async {
    settles.add((discount: discount, mode: mode, key: idempotencyKey));
    if (discount > quote.maxDiscount) throw ApiException('The discount can be at most the interest still left.');
    final entry = LedgerEntry(
      id: 's${settles.length}',
      type: LedgerType.payment,
      date: date,
      amount: quote.total - discount,
      mode: mode,
      split: PaymentSplit(discount: discount, principal: quote.principal),
      canUndo: true,
    );
    entries.insert(0, entry);
    return (payment: entry, loan: afterSettle?.call() ?? loanAfter(quote.total));
  }

  @override
  Future<LoanPreview> cancelLoan(String loanId, {required String reason}) async {
    cancels.add(reason);
    if (failCancelWith != null) throw failCancelWith!;
    entries.insert(
      0,
      LedgerEntry(id: 'c1', type: LedgerType.loanCancelled, date: DateTime(2027, 1, 5), amount: 100000, reason: reason),
    );
    return afterCancel!.call();
  }

  @override
  Future<List<LedgerEntry>> history(String loanId) async => [
    ...entries,
    LedgerEntry(id: 'd1', type: LedgerType.disbursal, date: DateTime(2026, 12, 3), amount: 100000),
  ];

  /// Employees' collections waiting on the loan.
  List<StaffCollection> waiting = [];

  @override
  Future<List<StaffCollection>> waitingOnLoan(String loanId) async => waiting;

  final statementCalls = <String>[];
  Object? failStatementWith;

  Statement _statement({required bool forBorrower}) {
    final loan = loanAfter(paidSoFar);
    return Statement(
      asOf: DateTime(2027, 1, 5),
      borrowerName: loan.borrowerName ?? '',
      borrowerMobile: loan.borrowerMobile,
      forBorrower: forBorrower,
      parts: [
        LoanStatementPart(
          loan: loan,
          transactions: entries.reversed.toList(),
          received: ReceivedTotals(count: collects.length, amount: paidSoFar),
        ),
      ],
    );
  }

  @override
  Future<Statement> loanStatement(String loanId) async {
    statementCalls.add('loan:$loanId');
    if (failStatementWith != null) throw failStatementWith!;
    return _statement(forBorrower: false);
  }

  @override
  Future<Statement> borrowerStatement(String borrowerId, {bool openOnly = false}) async {
    statementCalls.add('borrower:$borrowerId:${openOnly ? 'open' : 'all'}');
    if (failStatementWith != null) throw failStatementWith!;
    return _statement(forBorrower: true);
  }
}
