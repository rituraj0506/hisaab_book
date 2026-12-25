import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/theme/app_colors.dart';
import '../../data/models/employee_model.dart';

/// The login to hand over: mobile and temporary password, with Share and Copy.
/// Closes only with Done, because the password cannot be shown again.
class EmployeeLoginDialog extends StatelessWidget {
  const EmployeeLoginDialog({super.key, required this.login});

  final EmployeeLogin login;

  // Swapped in tests (no phone share screen there).
  static Future<void> Function(String text) shareText = (text) =>
      SharePlus.instance.share(ShareParams(text: text));

  static Future<void> show(BuildContext context, EmployeeLogin login) =>
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => EmployeeLoginDialog(login: login),
      );

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
        SelectableText(
          value,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text('Login for ${login.employee.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _line('Mobile number', login.employee.mobile),
              _line('Temporary password', login.password),
              const SizedBox(height: 8),
              const Text(
                'Share it now: this password is shown only once. The employee '
                'sets their own password at the first login.',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => shareText(login.toText()),
                icon: const Icon(Icons.share_rounded),
                label: const Text('Share login'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  await Clipboard.setData(ClipboardData(text: login.toText()));
                  messenger
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(content: Text('Login copied')),
                    );
                },
                icon: const Icon(Icons.copy_rounded),
                label: const Text('Copy'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
