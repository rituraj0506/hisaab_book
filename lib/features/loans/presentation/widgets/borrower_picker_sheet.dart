import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../borrowers/data/models/borrower_model.dart';
import '../../../borrowers/domain/borrowers_repository.dart';
import '../../../borrowers/presentation/pages/borrower_form_page.dart';

/// Bottom sheet to choose who the loan is for, with search and "Add new".
class BorrowerPickerSheet extends StatefulWidget {
  const BorrowerPickerSheet({super.key});

  static Future<BorrowerModel?> show(BuildContext context) =>
      showModalBottomSheet<BorrowerModel>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => RepositoryProvider.value(
          value: context.read<BorrowersRepository>(),
          child: const BorrowerPickerSheet(),
        ),
      );

  @override
  State<BorrowerPickerSheet> createState() => _BorrowerPickerSheetState();
}

class _BorrowerPickerSheetState extends State<BorrowerPickerSheet> {
  late Future<List<BorrowerModel>> _borrowers;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _borrowers = context.read<BorrowersRepository>().getBorrowers();
  }

  Future<void> _addNew() async {
    final navigator = Navigator.of(context);
    final result =
        await navigator.pushNamed(AppRoutes.addBorrower) as BorrowerFormResult?;
    if (result != null && mounted) navigator.pop(result.borrower);
  }

  bool _matches(BorrowerModel b) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return b.name.toLowerCase().contains(q) ||
        b.mobile.contains(q) ||
        b.village.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFD9DCE5),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Choose borrower',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton.icon(
                  onPressed: _addNew,
                  style: TextButton.styleFrom(minimumSize: const Size(0, 40)),
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                  label: const Text('Add new'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              autofocus: false,
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: 'Search name, mobile or village',
                prefixIcon: Icon(Icons.search_rounded),
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<BorrowerModel>>(
              future: _borrowers,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: () => setState(() {
                        _borrowers = context
                            .read<BorrowersRepository>()
                            .getBorrowers();
                      }),
                      child: const Text('Could not load. Tap to try again'),
                    ),
                  );
                }
                final list = snap.data!.where(_matches).toList();
                if (list.isEmpty) {
                  return Center(
                    child: Text(
                      snap.data!.isEmpty
                          ? 'No borrowers yet. Tap "Add new".'
                          : 'No match',
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                  );
                }
                return ListView.separated(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
                  itemCount: list.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, indent: 72),
                  itemBuilder: (context, i) {
                    final b = list[i];
                    return ListTile(
                      onTap: () => Navigator.of(context).pop(b),
                      leading: CircleAvatar(
                        backgroundColor: AppColors.primarySoft,
                        child: Text(
                          AppTheme.initials(b.name),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      title: Text(
                        b.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        [
                          '+91 ${b.mobile}',
                          if (b.village.isNotEmpty) b.village,
                        ].join('  ·  '),
                      ),
                      trailing: b.hasActiveLoans
                          ? Text(
                              '${b.loanCount} active',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            )
                          : null,
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
