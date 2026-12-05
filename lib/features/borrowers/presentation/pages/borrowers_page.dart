import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../cubits/borrowers_cubit.dart';
import '../widgets/borrower_tile.dart';
import '../widgets/borrowers_empty_state.dart';
import 'borrower_form_page.dart';
import 'borrower_profile_page.dart';
import 'deleted_borrowers_page.dart';

/// Borrowers tab: header with search, then the list, or a loading skeleton,
/// an error card, a "no borrowers yet" welcome or a "no match" message.
class BorrowersPage extends StatefulWidget {
  const BorrowersPage({super.key});

  @override
  State<BorrowersPage> createState() => _BorrowersPageState();
}

class _BorrowersPageState extends State<BorrowersPage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clearSearch(BorrowersCubit cubit) {
    _search.clear();
    cubit.search('');
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<BorrowersCubit, BorrowersState>(
      builder: (context, state) {
        final cubit = context.read<BorrowersCubit>();
        final list = state.visible;
        final noBorrowers =
            state.status == BorrowersStatus.success && state.all.isEmpty;
        return Column(
          children: [
            _Header(
              total: state.all.length,
              showSearch: !noBorrowers,
              controller: _search,
              onSearch: cubit.search,
              onClear: () => _clearSearch(cubit),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: switch (state.status) {
                  BorrowersStatus.initial || BorrowersStatus.loading =>
                    const BorrowersSkeleton(key: ValueKey('loading')),
                  BorrowersStatus.failure => BorrowersErrorState(
                    key: const ValueKey('error'),
                    message: state.errorMessage,
                    onRetry: cubit.load,
                  ),
                  BorrowersStatus.success when noBorrowers =>
                    BorrowersEmptyState(
                      key: const ValueKey('empty'),
                      onAdd: () => BorrowerFormPage.openAdd(context),
                      onRefresh: cubit.load,
                    ),
                  BorrowersStatus.success when list.isEmpty => BorrowersNoMatch(
                    key: const ValueKey('nomatch'),
                    query: state.query.trim(),
                    onClear: () => _clearSearch(cubit),
                  ),
                  BorrowersStatus.success => RefreshIndicator(
                    key: const ValueKey('list'),
                    onRefresh: cubit.load,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 110),
                      itemCount: list.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, i) => BorrowerTile(
                        borrower: list[i],
                        onTap: () => BorrowerProfilePage.open(context, list[i]),
                      ),
                    ),
                  ),
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.total,
    required this.showSearch,
    required this.controller,
    required this.onSearch,
    required this.onClear,
  });

  final int total;
  final bool showSearch;
  final TextEditingController controller;
  final ValueChanged<String> onSearch;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.surface,
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.paddingOf(context).top + 16,
        20,
        12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Borrowers',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    if (total > 0)
                      Text(
                        '$total ${total == 1 ? 'person' : 'people'} in your khata',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Deleted borrowers',
                onPressed: () => DeletedBorrowersPage.open(context),
                icon: const Icon(
                  Icons.restore_from_trash_outlined,
                  color: AppColors.textSecondary,
                ),
              ),
              // Hidden on the empty screen, which has its own Add button.
              if (showSearch)
                FilledButton.icon(
                  onPressed: () => BorrowerFormPage.openAdd(context),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                  label: const Text(
                    'Add',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
          if (showSearch) ...[
            const SizedBox(height: 14),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) => TextField(
                controller: controller,
                onChanged: onSearch,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search by name, mobile or village',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: value.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: onClear,
                          icon: const Icon(Icons.close_rounded, size: 20),
                        ),
                  fillColor: AppColors.surfaceMuted,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
