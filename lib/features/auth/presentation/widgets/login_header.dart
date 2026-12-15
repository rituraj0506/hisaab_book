import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';

/// Dark indigo header with the logo and welcome text.
class LoginHeader extends StatelessWidget {
  const LoginHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(28, top + 40, 28, 64),
      decoration: const BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(36)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Image.asset(
              'assets/branding/logo.png',
              width: 64,
              height: 64,
              semanticLabel: 'AK Finance logo',
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Welcome to',
            style: TextStyle(fontSize: 15, color: AppColors.onNavyMuted),
          ),
          const SizedBox(height: 6),
          const Text(
            'AK Finance',
            style: TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Byaj & loan ledger for lenders. Every rupee, every month, '
            'accounted for.',
            style: TextStyle(
              fontSize: 16,
              height: 1.45,
              color: Color(0xFFE0E7FF),
            ),
          ),
        ],
      ),
    );
  }
}
