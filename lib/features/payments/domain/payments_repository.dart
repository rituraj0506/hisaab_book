import '../../loans/data/models/loan_preview.dart';
import '../data/models/payment_models.dart';

/// Lender's penalty change: add on top of the automatic penalty, or waive.
enum PenaltyAction { add, waive }

/// What a saved payment returns: the ledger entry and the loan after it.
typedef PaymentResult = ({LedgerEntry payment, LoanPreview loan});

abstract class PaymentsRepository {
  /// The split of [amount] paid on [date]; nothing is saved.
  Future<PaymentPreview> previewPayment(
    String loanId, {
    required double amount,
    required DateTime date,
  });

  /// Saves a payment. The same [idempotencyKey] again (retry, double tap)
  /// returns the first payment instead of taking the money twice.
  Future<PaymentResult> collectPayment(
    String loanId, {
    required double amount,
    required DateTime date,
    required PaymentMode mode,
    String? note,
    required String idempotencyKey,
  });

  /// Undoes the latest payment (within 7 days). Returns the loan after.
  Future<LoanPreview> undoPayment(
    String loanId,
    String paymentId, {
    required String reason,
  });

  /// Lender adds penalty or waives some/all of it ([kishtNo] for EMI / one-time
  /// loans, null for byaj). Returns the loan after.
  Future<LoanPreview> adjustPenalty(
    String loanId, {
    required PenaltyAction action,
    required double amount,
    int? kishtNo,
    required String reason,
  });

  /// What closing the loan on [date] takes, and the most interest that can be let go.
  Future<SettlementQuote> settlementQuote(
    String loanId, {
    required DateTime date,
  });

  /// Settle early: let go [discount] of the interest left, take the rest now; the loan closes.
  Future<PaymentResult> settleLoan(
    String loanId, {
    required DateTime date,
    required double discount,
    required PaymentMode mode,
    String? note,
    required String idempotencyKey,
  });

  /// Cancel a loan entered by mistake (only before any payment).
  Future<LoanPreview> cancelLoan(String loanId, {required String reason});

  /// The loan's money history, newest first.
  Future<List<LedgerEntry>> history(String loanId);
}
