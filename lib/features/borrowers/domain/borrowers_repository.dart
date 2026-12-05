import '../data/models/borrower_form_data.dart';
import '../data/models/borrower_model.dart';

/// What DELETE did: erased (never had a loan) or hidden (had loans).
enum BorrowerDeleteResult { deleted, archived }

abstract class BorrowersRepository {
  /// Every borrower of the signed-in lender, newest first.
  Future<List<BorrowerModel>> getBorrowers();

  /// Borrowers deleted after having loans (can be restored).
  Future<List<BorrowerModel>> getDeletedBorrowers();

  /// One borrower with loan summary and edit history.
  Future<BorrowerModel> getBorrower(String id);

  /// Throws DeletedBorrowerMatch if this looks like a deleted borrower.
  /// [confirmNew] = the lender said it is a different person (mobile match only).
  Future<BorrowerModel> addBorrower(
    BorrowerFormData data, {
    bool confirmNew = false,
  });

  /// [changes]: only changed fields; null removes an optional field.
  Future<BorrowerModel> updateBorrower(String id, Map<String, dynamic> changes);

  /// Throws ApiException (409 BORROWER_HAS_ACTIVE_LOANS) while a loan is active.
  Future<BorrowerDeleteResult> deleteBorrower(String id);

  /// Brings a deleted borrower back, applying [changes] at the same time.
  Future<BorrowerModel> restoreBorrower(
    String id, {
    Map<String, dynamic> changes = const {},
  });
}
