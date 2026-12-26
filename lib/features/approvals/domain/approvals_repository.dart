import '../../staff/data/models/staff_models.dart';

/// What an employee has collected and not had approved yet.
typedef EmployeeWaiting = ({String id, String name, int count, double amount});

/// One page of collections; [next] is null on the last page.
typedef ApprovalList = ({
  List<StaffCollection> items,
  String? next,
  List<EmployeeWaiting> waiting,
});

/// Employees' collections, for the lender to decide.
abstract class ApprovalsRepository {
  /// Waiting ones oldest first, the others newest first.
  Future<ApprovalList> getCollections({
    CollectionStatus status = CollectionStatus.pending,
    String? employeeId,
    String? cursor,
  });

  /// Saves the payment on the loan. Again: the same answer, no second payment.
  Future<void> approve(String id);

  /// The employee sees [reason]; the loan does not change.
  Future<void> reject(String id, {required String reason});
}
