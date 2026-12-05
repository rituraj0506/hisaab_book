import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/features/loans/data/models/loan_preview.dart';
import 'package:hisabbook/features/payments/data/models/payment_models.dart';
import 'package:hisabbook/features/payments/domain/payments_repository.dart';

/// In-memory PaymentsRepository: interest first (₹1,500 per kisht of loan A),
/// then principal; refuses more than [due]; records every call.
class FakePaymentsRepository implements PaymentsRepository {
  FakePaymentsRepository({this.due = 118000, required this.loanAfter});

  double due;

  /// The loan the server would send back after a payment of `paid` in total.
  final LoanPreview Function(double paidSoFar) loanAfter;

  double paidSoFar = 0;
  final previews = <double>[];
  final collects = <({double amount, DateTime date, PaymentMode mode, String? note, String key})>[];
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

  void _check(double amount) {
    if (amount > due) {
      throw ApiException('This is more than what is due (₹${due.toStringAsFixed(2)}).', statusCode: 400);
    }
  }

  @override
  Future<PaymentPreview> previewPayment(String loanId, {required double amount, required DateTime date}) async {
    previews.add(amount);
    _check(amount);
    return PaymentPreview(
      amount: amount,
      date: date,
      split: _split(amount),
      closesLoan: amount == due,
      dueBefore: due,
      dueAfter: due - amount,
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
  }) async {
    collects.add((amount: amount, date: date, mode: mode, note: note, key: idempotencyKey));
    if (failCollectWith != null) {
      final e = failCollectWith!;
      failCollectWith = null;
      throw e;
    }
    _check(amount);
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
    );
    due += e.amount;
    paidSoFar -= e.amount;
    return loanAfter(paidSoFar);
  }

  final penalties = <({PenaltyAction action, double amount, int? kishtNo, String reason})>[];

  /// The loan the server sends back after a penalty change (default: unchanged).
  LoanPreview Function(PenaltyAction action, double amount, int? kishtNo)? afterPenalty;

  @override
  Future<LoanPreview> adjustPenalty(
    String loanId, {
    required PenaltyAction action,
    required double amount,
    int? kishtNo,
    required String reason,
  }) async {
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
}
