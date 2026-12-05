import '../data/models/user_model.dart';

abstract class AuthRepository {
  Future<UserModel> register({
    required String name,
    required String mobile,
    required String password,
    String? businessName,
  });

  Future<UserModel> login({required String mobile, required String password});

  /// The signed-in user from secure storage, or null.
  Future<UserModel?> currentUser();

  /// Ends the session on the server (best effort) and on this phone.
  Future<void> logout();
}
