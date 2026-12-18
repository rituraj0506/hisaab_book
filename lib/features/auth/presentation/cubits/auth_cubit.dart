import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/user_model.dart';
import '../../domain/auth_repository.dart';

part 'auth_state.dart';

class AuthCubit extends Cubit<AuthState> {
  AuthCubit(this._repository) : super(const AuthState());

  final AuthRepository _repository;

  Future<void> checkSession() async {
    final user = await _repository.currentUser();
    emit(
      AuthState(
        status: user == null
            ? AuthStatus.unauthenticated
            : AuthStatus.authenticated,
        user: user,
      ),
    );
  }

  Future<void> login({required String mobile, required String password}) async {
    emit(state.copyWith(status: AuthStatus.loading));
    try {
      final user = await _repository.login(mobile: mobile, password: password);
      emit(AuthState(status: AuthStatus.authenticated, user: user));
    } catch (e) {
      emit(
        state.copyWith(status: AuthStatus.failure, errorMessage: e.toString()),
      );
    }
  }

  Future<void> register({
    required String name,
    required String mobile,
    required String password,
    String? businessName,
  }) async {
    emit(state.copyWith(status: AuthStatus.loading));
    try {
      final user = await _repository.register(
        name: name,
        mobile: mobile,
        password: password,
        businessName: businessName,
      );
      emit(AuthState(status: AuthStatus.authenticated, user: user));
    } catch (e) {
      emit(
        state.copyWith(status: AuthStatus.failure, errorMessage: e.toString()),
      );
    }
  }

  Future<void> logout() async {
    await _repository.logout();
    emit(const AuthState(status: AuthStatus.unauthenticated));
  }

  /// Throws the server's ApiException (e.g. WRONG_PASSWORD) for the sheet to show.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = await _repository.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    if (!isClosed) emit(state.copyWith(user: user));
  }

  /// Called by DioClient when the server rejects the token.
  void sessionExpired() =>
      emit(const AuthState(status: AuthStatus.unauthenticated));
}
