import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../cubits/auth_cubit.dart';

/// Change password (owner, 18 Dec 2026): current, new and new again. This
/// phone stays logged in; every other phone is logged out by the server.
class ChangePasswordSheet extends StatefulWidget {
  const ChangePasswordSheet({super.key, this.firstLogin = false});

  /// On a page of its own for an employee's first login: the current password is
  /// the temporary one, and there is no sheet to close afterwards.
  final bool firstLogin;

  /// Opens the sheet; shows "Password changed" when it worked.
  static Future<void> show(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => BlocProvider.value(
        value: context.read<AuthCubit>(),
        child: const ChangePasswordSheet(),
      ),
    );
    if (changed == true) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.success,
            content: Text(
              'Password changed. Other phones are logged out.',
            ),
          ),
        );
    }
  }

  @override
  State<ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends State<ChangePasswordSheet> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _again = TextEditingController();
  bool _hidden = true;
  bool _saving = false;

  /// From the server: under the current password, or under the button.
  String? _currentError;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _currentError = null;
      _error = null;
    });
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await context.read<AuthCubit>().changePassword(
        currentPassword: _current.text,
        newPassword: _new.text,
      );
      if (mounted && !widget.firstLogin) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (e.code == 'WRONG_PASSWORD') {
          _currentError = e.message;
        } else {
          _error = e.message;
        }
      });
      _form.currentState!.validate(); // shows _currentError
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not change the password. Check your internet.';
      });
    }
  }

  InputDecoration _decoration(String label) => InputDecoration(
    labelText: label,
    suffixIcon: IconButton(
      tooltip: _hidden ? 'Show passwords' : 'Hide passwords',
      icon: Icon(
        _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
      ),
      onPressed: () => setState(() => _hidden = !_hidden),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.firstLogin ? 'Set your own password' : 'Change password',
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
              Text(
                widget.firstLogin
                    ? 'You logged in with a temporary password. Choose your own to continue.'
                    : 'Other phones using this account will be logged out.',
                style: const TextStyle(color: AppColors.textMuted),
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('current-password'),
                controller: _current,
                obscureText: _hidden,
                textInputAction: TextInputAction.next,
                decoration: _decoration(
                  widget.firstLogin ? 'Temporary password' : 'Current password',
                ),
                validator: (v) => (v ?? '').isEmpty
                    ? (widget.firstLogin
                          ? 'Enter the temporary password'
                          : 'Enter your current password')
                    : _currentError,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('new-password'),
                controller: _new,
                obscureText: _hidden,
                textInputAction: TextInputAction.next,
                decoration: _decoration('New password').copyWith(
                  helperText: 'At least 8 characters',
                ),
                validator: (v) {
                  final p = v ?? '';
                  if (p.length < 8) return 'Use at least 8 characters';
                  if (p.length > 72) return 'Use at most 72 characters';
                  if (p == _current.text) {
                    return 'Choose a password different from the current one';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('again-password'),
                controller: _again,
                obscureText: _hidden,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _saving ? null : _save(),
                decoration: _decoration('New password again'),
                validator: (v) =>
                    v != _new.text ? 'The new passwords do not match' : null,
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              const SizedBox(height: 18),
              SizedBox(
                height: 50,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          widget.firstLogin ? 'Save password' : 'Change password',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
