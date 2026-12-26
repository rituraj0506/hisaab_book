import '../../../core/network/api_end_point.dart';
import '../../../core/network/dio_client.dart';
import '../../loans/data/models/loan_draft.dart';
import '../../loans/data/models/loan_preview.dart';
import '../../documents/statement_models.dart';
import '../domain/payments_repository.dart';
import '../../staff/data/models/staff_models.dart' show StaffCollection;
import 'models/payment_models.dart';

/// Payments always use the real API (never sample data): it is money.
class PaymentsRepositoryImpl implements PaymentsRepository {
  PaymentsRepositoryImpl(this._client);

  final DioClient _client;

  Map<String, dynamic> _data(dynamic body) =>
      (body as Map<String, dynamic>)['data'] as Map<String, dynamic>;

  @override
  Future<PaymentPreview> previewPayment(
    String loanId, {
    required double amount,
    required DateTime date,
    PaymentPurpose purpose = PaymentPurpose.kisht,
  }) async {
    final body = await _client.post(
      ApiEndPoint.paymentPreview(loanId),
      data: {
        'amount': amount,
        'date': LoanDraft.ymd(date),
        'purpose': purpose.name,
      },
    );
    return PaymentPreview.fromJson(
      _data(body)['preview'] as Map<String, dynamic>,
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
    final trimmed = note?.trim();
    final body = await _client.post(
      ApiEndPoint.loanPayments(loanId),
      data: {
        'amount': amount,
        'date': LoanDraft.ymd(date),
        'mode': mode.name,
        'purpose': purpose.name,
        if (trimmed != null && trimmed.isNotEmpty) 'note': trimmed,
      },
      headers: {'Idempotency-Key': idempotencyKey},
    );
    final data = _data(body);
    return (
      payment: LedgerEntry.fromJson(data['payment'] as Map<String, dynamic>),
      loan: LoanPreview.fromJson(data['loan'] as Map<String, dynamic>),
    );
  }

  @override
  Future<LoanPreview> undoPayment(
    String loanId,
    String paymentId, {
    required String reason,
  }) async {
    final body = await _client.post(
      ApiEndPoint.paymentUndo(loanId, paymentId),
      data: {'reason': reason.trim()},
    );
    return LoanPreview.fromJson(_data(body)['loan'] as Map<String, dynamic>);
  }

  @override
  Future<LoanPreview> adjustPenalty(
    String loanId, {
    required PenaltyAction action,
    required double amount,
    int? kishtNo,
    required String reason,
    String? idempotencyKey,
  }) async {
    final body = await _client.post(
      ApiEndPoint.loanPenalties(loanId),
      data: {
        'action': action.name,
        'amount': amount,
        'kishtNo': ?kishtNo,
        'reason': reason.trim(),
      },
      headers: idempotencyKey == null
          ? null
          : {'Idempotency-Key': idempotencyKey},
    );
    return LoanPreview.fromJson(_data(body)['loan'] as Map<String, dynamic>);
  }

  @override
  Future<SettlementQuote> settlementQuote(
    String loanId, {
    required DateTime date,
  }) async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.loanSettlement(loanId),
      query: {'date': LoanDraft.ymd(date)},
    );
    return SettlementQuote.fromJson(
      _data(body)['settlement'] as Map<String, dynamic>,
    );
  }

  @override
  Future<PaymentResult> settleLoan(
    String loanId, {
    required DateTime date,
    required double discount,
    required PaymentMode mode,
    String? note,
    required String idempotencyKey,
  }) async {
    final trimmed = note?.trim();
    final body = await _client.post(
      ApiEndPoint.loanSettle(loanId),
      data: {
        'date': LoanDraft.ymd(date),
        'discount': discount,
        'mode': mode.name,
        if (trimmed != null && trimmed.isNotEmpty) 'note': trimmed,
      },
      headers: {'Idempotency-Key': idempotencyKey},
    );
    final data = _data(body);
    return (
      payment: LedgerEntry.fromJson(data['payment'] as Map<String, dynamic>),
      loan: LoanPreview.fromJson(data['loan'] as Map<String, dynamic>),
    );
  }

  @override
  Future<LoanPreview> cancelLoan(
    String loanId, {
    required String reason,
  }) async {
    final body = await _client.post(
      ApiEndPoint.loanCancel(loanId),
      data: {'reason': reason.trim()},
    );
    return LoanPreview.fromJson(_data(body)['loan'] as Map<String, dynamic>);
  }

  @override
  Future<List<LedgerEntry>> history(String loanId) async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.loanTransactions(loanId),
    );
    return [
      for (final t in _data(body)['items'] as List)
        LedgerEntry.fromJson(t as Map<String, dynamic>),
    ];
  }

  @override
  Future<List<StaffCollection>> waitingOnLoan(String loanId) async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.collectionRequests,
      query: {'loanId': loanId},
    );
    return [
      for (final c in _data(body)['items'] as List)
        StaffCollection.fromJson(c as Map<String, dynamic>),
    ];
  }

  @override
  Future<Statement> loanStatement(String loanId) async {
    final body = await _client.get(ApiEndPoint.loanStatement(loanId));
    return Statement.forLoanJson(
      _data(body)['statement'] as Map<String, dynamic>,
    );
  }

  @override
  Future<Statement> borrowerStatement(
    String borrowerId, {
    bool openOnly = false,
  }) async {
    final body = await _client.get(
      ApiEndPoint.borrowerStatement(borrowerId),
      query: {'scope': openOnly ? 'open' : 'all'},
    );
    return Statement.forBorrowerJson(
      _data(body)['statement'] as Map<String, dynamic>,
    );
  }
}
