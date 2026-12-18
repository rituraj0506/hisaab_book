import '../data/models/loan_draft.dart';
import '../data/models/loan_preview.dart';

/// One page of loans; [nextCursor] null = no more.
class LoanPage {
  const LoanPage(this.items, this.nextCursor);

  final List<LoanPreview> items;
  final String? nextCursor;
}

abstract class LoansRepository {
  /// Newest first. [search]: borrower name, mobile, loan number, or vehicle /
  /// chassis number. [numberPending]: only open vehicle loans with no number yet.
  /// [assignedTo]: "self" (the lender's own loans) or a dealer name.
  Future<LoanPage> listLoans({
    LoanStatus? status,
    String? borrowerId,
    String? search,
    String? cursor,
    int limit = 20,
    bool numberPending = false,
    String? assignedTo,
  });

  /// How many open vehicle loans still wait for their vehicle number.
  Future<int> numberPendingCount();

  /// Changes only what the loan is for and its vehicle / chassis number /
  /// details (never money). Keys: purpose, purposeOther, vehicleNumber,
  /// chassisNumber, details; null clears. Returns the loan (with any warnings).
  Future<LoanPreview> updateAsset(String id, Map<String, dynamic> changes);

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

  /// Corrects a saved loan that no money has touched yet (PUT /loans/:id):
  /// the whole form again. Returns the corrected loan with its history.
  Future<LoanPreview> correctLoan(String loanId, LoanDraft draft);

  /// "Loan-13": the number the next loan will get unless the lender types one.
  Future<String> nextLoanNumber();
}
