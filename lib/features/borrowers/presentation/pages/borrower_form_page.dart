import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/borrower_form_data.dart';
import '../../data/models/borrower_model.dart';
import '../../data/models/deleted_borrower_match.dart';
import '../cubits/borrower_form_cubit.dart';
import '../cubits/borrowers_cubit.dart';
import '../widgets/borrower_form_section.dart';
import '../widgets/borrower_validators.dart';
import '../widgets/deleted_match_sheet.dart';

/// What the form page hands back when it closes after saving.
class BorrowerFormResult {
  const BorrowerFormResult(this.borrower, {this.restored = false});

  final BorrowerModel borrower;

  /// A deleted borrower was brought back instead of adding a new one.
  final bool restored;
}

/// Add or edit a borrower: personal details, KYC (Aadhaar, PAN) and address.
/// [initial] set = edit mode. Pops with a [BorrowerFormResult].
class BorrowerFormPage extends StatefulWidget {
  const BorrowerFormPage({super.key, this.initial});

  final BorrowerModel? initial;

  /// Opens "Add Borrower" from any screen under Home. A saved (or restored)
  /// borrower goes to the top of the list and a "Give loan" shortcut shows.
  /// Returns the saved borrower (null if the page was left without saving).
  static Future<BorrowerModel?> openAdd(BuildContext context) async {
    final borrowers = context.read<BorrowersCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    // App routes are MaterialPageRoute<dynamic>, so push untyped and cast
    // the result (a typed pushNamed<T> throws a type error here).
    final result =
        await navigator.pushNamed(AppRoutes.addBorrower) as BorrowerFormResult?;
    if (result == null) return null;
    final saved = result.borrower;
    borrowers.added(saved);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            result.restored ? '${saved.name} restored' : '${saved.name} added',
          ),
          backgroundColor: AppColors.success,
          action: SnackBarAction(
            label: 'GIVE LOAN',
            textColor: Colors.white,
            onPressed: () =>
                navigator.pushNamed(AppRoutes.createLoan, arguments: saved),
          ),
        ),
      );
    return saved;
  }

  /// Opens "Edit Borrower". Returns the updated borrower, or null if closed.
  static Future<BorrowerModel?> openEdit(
    BuildContext context,
    BorrowerModel borrower,
  ) async {
    final navigator = Navigator.of(context);
    final result = await navigator.pushNamed(
      AppRoutes.editBorrower,
      arguments: borrower,
    ) as BorrowerFormResult?;
    return result?.borrower;
  }

  @override
  State<BorrowerFormPage> createState() => _BorrowerFormPageState();
}

class _BorrowerFormPageState extends State<BorrowerFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _aadhaar = TextEditingController();
  final _pan = TextEditingController();
  final _line = TextEditingController();
  final _landmark = TextEditingController();
  final _city = TextEditingController();
  final _pincode = TextEditingController();
  final _district = TextEditingController();
  final _state = TextEditingController();

  late final List<TextEditingController> _all = [
    _name,
    _mobile,
    _aadhaar,
    _pan,
    _line,
    _landmark,
    _city,
    _pincode,
    _district,
    _state,
  ];

  /// Edit mode: a saved Aadhaar / PAN stays hidden behind a mask until
  /// the lender taps "Change".
  bool _aadhaarLocked = false;
  bool _panLocked = false;

  BorrowerModel? get _initial => widget.initial;
  bool get _isEdit => _initial != null;

  @override
  void initState() {
    super.initState();
    final b = _initial;
    if (b != null) {
      _name.text = b.name;
      _mobile.text = b.mobile;
      _line.text = b.address.line ?? '';
      _landmark.text = b.address.landmark ?? '';
      _city.text = b.address.city ?? '';
      _pincode.text = b.address.pincode ?? '';
      _district.text = b.address.district ?? '';
      _state.text = b.address.state ?? '';
      _aadhaarLocked = b.aadhaar != null;
      _panLocked = b.pan != null;
    }
    // Rebuild the preview card and the Save button as the user types.
    for (final c in _all) {
      c.addListener(_refresh);
    }
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  BorrowerFormData get _data => BorrowerFormData(
    name: _name.text,
    mobile: _mobile.text,
    aadhaar: _aadhaarLocked ? _initial!.aadhaar : _aadhaar.text,
    pan: _panLocked ? _initial!.pan : _pan.text,
    address: BorrowerAddress(
      line: _line.text,
      landmark: _landmark.text,
      city: _city.text,
      pincode: _pincode.text,
      district: _district.text,
      state: _state.text,
    ),
  );

  /// Add: anything typed. Edit: something differs from the saved borrower.
  bool get _dirty => _isEdit
      ? _data.changesFrom(_initial!).isNotEmpty
      : _all.any((c) => c.text.trim().isNotEmpty);

  bool get _aadhaarOk =>
      _aadhaarLocked ||
      (_aadhaar.text.isNotEmpty &&
          BorrowerValidators.aadhaar(_aadhaar.text) == null);

  bool get _panOk =>
      _panLocked ||
      (_pan.text.isNotEmpty && BorrowerValidators.pan(_pan.text) == null);

  /// Share of the 4 key parts filled in: contact, Aadhaar, PAN, address.
  double get _completeness {
    var done = 0;
    if (BorrowerValidators.name(_name.text) == null &&
        BorrowerValidators.mobile(_mobile.text) == null) {
      done++;
    }
    if (_aadhaarOk) done++;
    if (_panOk) done++;
    if (_line.text.trim().isNotEmpty || _city.text.trim().isNotEmpty) done++;
    return done / 4;
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Please fix the highlighted fields')),
        );
      return;
    }
    final cubit = context.read<BorrowerFormCubit>();
    final data = _data;
    final original = _initial;
    if (original == null) {
      await cubit.create(data);
      return;
    }
    // Changing identity documents in the middle of a loan needs a second look.
    if (original.hasActiveLoans && data.changesKyc(original)) {
      if (!await _confirmKycChange(original)) return;
    }
    await cubit.update(original, data);
  }

  Future<bool> _confirmKycChange(BorrowerModel b) async {
    final loans = b.loanCount == 1
        ? 'an active loan'
        : '${b.loanCount} active loans';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(
          Icons.gpp_maybe_rounded,
          color: AppColors.byaj,
          size: 32,
        ),
        title: const Text('Change KYC during a loan?'),
        content: Text(
          '${b.name} has $loans. Only change Aadhaar or PAN to fix a '
          'mistake. The old value stays in the history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, change'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_isEdit ? 'Discard changes?' : 'Discard borrower?'),
        content: Text(
          _isEdit
              ? 'Your changes will not be saved.'
              : 'The details you entered will be lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  /// The server says this person was deleted earlier: offer Restore.
  Future<void> _onDeletedMatch(DeletedBorrowerMatch match) async {
    final cubit = context.read<BorrowerFormCubit>();
    final data = _data;
    final choice = await DeletedMatchSheet.show(context, match);
    switch (choice) {
      case DeletedMatchChoice.restore:
        await cubit.restore(match, data);
      case DeletedMatchChoice.addAsNew:
        await cubit.create(data, confirmNew: true);
      case null:
        cubit.dismissMatch();
    }
  }

  /// Employee: the number is in use. It may be a family phone, or the same person.
  Future<void> _onMobileUsed() async {
    final cubit = context.read<BorrowerFormCubit>();
    final data = _data;
    final add = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mobile number already saved'),
        content: const Text(
          'A borrower with this mobile number is already saved. If this is the '
          'same person, do not add them again: ask your lender. Add only if '
          'this is a different person.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Different person, add'),
          ),
        ],
      ),
    );
    cubit.dismissMatch();
    if (add ?? false) await cubit.create(data, confirmNew: true);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<BorrowerFormCubit, BorrowerFormState>(
      listener: (context, state) {
        switch (state.status) {
          case BorrowerFormStatus.saved:
            Navigator.of(
              context,
            ).pop(BorrowerFormResult(state.saved!, restored: state.restored));
          case BorrowerFormStatus.deletedMatch:
            _onDeletedMatch(state.match!);
          case BorrowerFormStatus.mobileUsed:
            _onMobileUsed();
          case BorrowerFormStatus.failure:
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(
                    state.errorMessage ?? 'Could not save borrower',
                  ),
                  backgroundColor: AppColors.danger,
                ),
              );
          case BorrowerFormStatus.editing || BorrowerFormStatus.saving:
            break;
        }
      },
      builder: (context, state) {
        // While the "deleted earlier" sheet is open the form is not busy:
        // the sheet itself blocks taps, and a spinner behind it would mislead.
        final busy = state.isSaving || state.status == BorrowerFormStatus.saved;
        final dirty = _dirty;
        return PopScope(
          canPop: !dirty || busy,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            final navigator = Navigator.of(context);
            if (await _confirmDiscard()) navigator.pop();
          },
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.light,
            child: Scaffold(
              backgroundColor: AppColors.background,
              body: Form(
                key: _formKey,
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(child: _buildHeader(context)),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                      sliver: SliverList.list(
                        children: [
                          _buildPersonal(),
                          const SizedBox(height: 14),
                          _buildKyc(),
                          const SizedBox(height: 14),
                          _buildAddress(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              bottomNavigationBar: _SaveBar(
                saving: busy,
                // Edit: nothing to save until something changes.
                onSave: _isEdit && !dirty ? null : _submit,
                label: _isEdit ? 'Save changes' : 'Save Borrower',
                icon: _isEdit
                    ? Icons.check_rounded
                    : Icons.person_add_alt_1_rounded,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        Positioned.fill(
          bottom: 70,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.navy, Color(0xFF312E81)],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(8, top + 4, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    onPressed: () => Navigator.maybePop(context),
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isEdit ? 'Edit Borrower' : 'Add Borrower',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _isEdit
                              ? 'Every change is kept in the history'
                              : context.read<BorrowerFormCubit>().addOnly
                              ? 'Your lender gives the loan'
                              : 'Open a new khata in under a minute',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.onNavyMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: _PreviewCard(
                  name: _name.text.trim(),
                  mobile: _mobile.text,
                  place: _city.text.trim().isNotEmpty
                      ? _city.text.trim()
                      : _line.text.trim(),
                  aadhaarOk: _aadhaarOk,
                  panOk: _panOk,
                  completeness: _completeness,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPersonal() {
    return BorrowerFormSection(
      icon: Icons.person_rounded,
      color: AppColors.primary,
      title: 'Personal details',
      subtitle: 'Who is taking the loan',
      children: [
        BorrowerField(
          controller: _name,
          label: 'Full name',
          hint: 'e.g. Rakesh Kumar',
          icon: Icons.badge_outlined,
          required: true,
          textCapitalization: TextCapitalization.words,
          validator: BorrowerValidators.name,
          inputFormatters: [LengthLimitingTextInputFormatter(100)],
        ),
        BorrowerField(
          controller: _mobile,
          label: 'Mobile number',
          hint: '10-digit number',
          icon: Icons.phone_iphone_rounded,
          required: true,
          prefixText: '+91  ',
          keyboardType: TextInputType.phone,
          validator: BorrowerValidators.mobile,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(10),
          ],
        ),
      ],
    );
  }

  /// Unlocks a saved Aadhaar / PAN so a new value can be typed (empty = remove).
  void _unlock({required bool aadhaar}) => setState(() {
    if (aadhaar) {
      _aadhaarLocked = false;
      _aadhaar.clear();
    } else {
      _panLocked = false;
      _pan.clear();
    }
  });

  /// Edit mode, after "Change": leaving the field empty removes the value.
  String? _removeHint(String? saved) =>
      _isEdit && saved != null ? 'Leave empty to remove' : null;

  Widget _buildKyc() {
    final b = _initial;
    return BorrowerFormSection(
      icon: Icons.verified_user_rounded,
      color: AppColors.success,
      title: 'KYC documents',
      subtitle: 'Helps if there is a dispute later',
      badge: 'Optional',
      children: [
        if (_aadhaarLocked)
          LockedField(
            label: 'Aadhaar number',
            value: b!.maskedAadhaar!,
            icon: Icons.fingerprint_rounded,
            onChange: () => _unlock(aadhaar: true),
          )
        else
          BorrowerField(
            controller: _aadhaar,
            label: 'Aadhaar number',
            hint: 'XXXX XXXX XXXX',
            helper: _removeHint(b?.aadhaar),
            icon: Icons.fingerprint_rounded,
            keyboardType: TextInputType.number,
            validator: BorrowerValidators.aadhaar,
            inputFormatters: [AadhaarInputFormatter()],
            valid: _aadhaarOk,
            letterSpacing: 1.2,
          ),
        if (_panLocked)
          LockedField(
            label: 'PAN number',
            value: b!.maskedPan!,
            icon: Icons.credit_card_rounded,
            onChange: () => _unlock(aadhaar: false),
          )
        else
          BorrowerField(
            controller: _pan,
            label: 'PAN number',
            hint: 'ABCPE1234F',
            helper: _removeHint(b?.pan),
            icon: Icons.credit_card_rounded,
            textCapitalization: TextCapitalization.characters,
            validator: BorrowerValidators.pan,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
              LengthLimitingTextInputFormatter(10),
              UpperCaseInputFormatter(),
            ],
            valid: _panOk,
            letterSpacing: 1.2,
          ),
      ],
    );
  }

  Widget _buildAddress() {
    return BorrowerFormSection(
      icon: Icons.location_on_rounded,
      color: const Color(0xFFEA580C),
      title: 'Address',
      subtitle: 'Where to find the borrower',
      children: [
        BorrowerField(
          controller: _line,
          label: 'House / street / village',
          hint: 'e.g. House 12, Main Road',
          icon: Icons.home_outlined,
          textCapitalization: TextCapitalization.words,
          validator: BorrowerValidators.maxLength(200, 'Address'),
          maxLines: 2,
        ),
        BorrowerField(
          controller: _landmark,
          label: 'Landmark',
          hint: 'e.g. Near Shiv Mandir',
          icon: Icons.place_outlined,
          textCapitalization: TextCapitalization.sentences,
          validator: BorrowerValidators.maxLength(120, 'Landmark'),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: BorrowerField(
                controller: _city,
                label: 'City / village',
                icon: Icons.location_city_rounded,
                textCapitalization: TextCapitalization.words,
                validator: BorrowerValidators.maxLength(80, 'City'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: BorrowerField(
                controller: _pincode,
                label: 'Pincode',
                keyboardType: TextInputType.number,
                validator: BorrowerValidators.pincode,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
              ),
            ),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: BorrowerField(
                controller: _district,
                label: 'District',
                textCapitalization: TextCapitalization.words,
                validator: BorrowerValidators.maxLength(80, 'District'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: BorrowerField(
                controller: _state,
                label: 'State',
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                validator: BorrowerValidators.maxLength(80, 'State'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// White card on the header that fills in as the user types.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.name,
    required this.mobile,
    required this.place,
    required this.aadhaarOk,
    required this.panOk,
    required this.completeness,
  });

  final String name;
  final String mobile;
  final String place;
  final bool aadhaarOk;
  final bool panOk;
  final double completeness;

  @override
  Widget build(BuildContext context) {
    final hasName = name.isNotEmpty;
    final pct = (completeness * 100).round();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x261E1B4B),
            blurRadius: 28,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: hasName
                        ? const [Color(0xFF6366F1), AppColors.primary]
                        : const [Color(0xFFE2E8F0), Color(0xFFCBD5E1)],
                  ),
                ),
                alignment: Alignment.center,
                child: hasName
                    ? Text(
                        AppTheme.initials(name),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(
                        Icons.person_rounded,
                        color: Colors.white,
                        size: 30,
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasName ? name : 'Borrower name',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: hasName
                            ? AppColors.textPrimary
                            : AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        mobile.isEmpty ? '+91 ·····' : '+91 $mobile',
                        if (place.isNotEmpty) place,
                      ].join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _KycChip(label: 'Aadhaar', ok: aadhaarOk),
                        _KycChip(label: 'PAN', ok: panOk),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: completeness),
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.easeOutCubic,
                    builder: (_, value, _) => LinearProgressIndicator(
                      value: value,
                      minHeight: 7,
                      backgroundColor: const Color(0xFFEEF0F6),
                      color: completeness == 1
                          ? AppColors.success
                          : AppColors.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '$pct% complete',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: completeness == 1
                      ? AppColors.success
                      : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _KycChip extends StatelessWidget {
  const _KycChip({required this.label, required this.ok});

  final String label;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.fromLTRB(6, 3, 9, 3),
      decoration: BoxDecoration(
        color: ok ? AppColors.successSoft : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            size: 13,
            color: ok ? AppColors.success : AppColors.textMuted,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: ok ? AppColors.success : AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({
    required this.saving,
    required this.onSave,
    required this.label,
    required this.icon,
  });

  final bool saving;

  /// null = disabled (e.g. nothing changed yet).
  final VoidCallback? onSave;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 16,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: SizedBox(
          height: 54,
          child: FilledButton(
            onPressed: saving ? null : onSave,
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: saving
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.white,
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: 20),
                      const SizedBox(width: 10),
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
