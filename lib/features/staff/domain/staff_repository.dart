import '../../borrowers/data/models/borrower_form_data.dart';
import '../../payments/data/models/payment_models.dart'
    show PaymentMode, PaymentPurpose;
import '../../reports/data/models/statement_models.dart';
import '../data/models/staff_models.dart';

/// Which of the employee's borrowers to list.
enum StaffView { all, today, overdue }

/// What an employee may see: only the borrowers assigned to them.
abstract class StaffRepository {
  Future<StaffHome> getHome();

  Future<List<StaffBorrower>> getBorrowers(StaffView view);

  /// With address and loans. ApiException 404 once they are given to somebody else.
  Future<StaffBorrower> getBorrower(String id);

  /// Saved at once and assigned to this employee. ApiException 409
  /// BORROWER_MOBILE_EXISTS: the number is in use, [confirmNew] adds anyway.
  Future<StaffBorrower> addBorrower(
    BorrowerFormData data, {
    bool confirmNew = false,
  });

  /// Money collected: waits for the lender. The same [idempotencyKey] again gives
  /// the first one back.
  Future<StaffCollection> collect(
    String loanId, {
    required double amount,
    required DateTime date,
    required PaymentMode mode,
    required PaymentPurpose purpose,
    String? note,
    required String idempotencyKey,
  });

  /// Own collections, newest first; [before] is the `next` of the page before.
  Future<({List<StaffCollection> items, String? next})> getCollections({
    String? before,
  });

  /// Rows for a report of their own borrowers ([ReportType.staff] only).
  Future<ReportStatement> statement(
    ReportType type, {
    DateTime? from,
    DateTime? to,
    bool allLoans = false,
    ExpectedShow show = ExpectedShow.all,
  });

  /// Only while it waits (ApiException 409 after).
  Future<StaffCollection> cancelCollection(String id);
}
