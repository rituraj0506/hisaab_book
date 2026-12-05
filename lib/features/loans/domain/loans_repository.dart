import '../data/models/loan_draft.dart';
import '../data/models/loan_preview.dart';

/// One page of loans; [nextCursor] null = no more.
class LoanPage {
  const LoanPage(this.items, this.nextCursor);

  final List<LoanPreview> items;
  final String? nextCursor;
}

abstract class LoansRepository {
  /// Newest first. [search]: borrower name, mobile or loan number.
  Future<LoanPage> listLoans({
    LoanStatus? status,
    String? borrowerId,
    String? search,
    String? cursor,
    int limit = 20,
  });

  /// How many loans are active / closed (for the list tabs).
  Future<Map<LoanStatus, int>> loanCounts();

  /// A saved loan with its kisht schedule and progress as of today.
  Future<LoanPreview> getLoanDetails(String id);

  /// Numbers for the form and review screen; nothing is saved.
  Future<LoanPreview> previewLoan(LoanDraft draft);

  /// Saves the loan. The same [idempotencyKey] sent again (retry, double
  /// tap) returns the first loan instead of making a second one.
  Future<LoanPreview> createLoan(
    LoanDraft draft, {
    required String idempotencyKey,
  });

  /// "Loan-13": the number the next loan will get unless the lender types one.
  Future<String> nextLoanNumber();
}
