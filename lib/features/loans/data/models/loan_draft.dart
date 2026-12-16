import 'package:equatable/equatable.dart';

import 'loan_asset.dart';

/// EMI = kishte; one-time = everything on one date; byaj = monthly interest,
/// principal returned any time.
enum LoanKind {
  emi('emi'),
  oneTime('one_time'),
  byaj('byaj');

  const LoanKind(this.json);
  final String json;

  static LoanKind fromJson(String? v) =>
      values.firstWhere((k) => k.json == v, orElse: () => LoanKind.byaj);
}

enum InterestMode { rate, amount, none }

enum InterestMethod { flat, reducing }

/// What an interest rate is "per": once on the loan amount, or per period.
enum RatePer { loan, year, month, week }

enum Frequency { daily, weekly, monthly }

/// Charges cut from the money given, or collected separately later.
enum ChargesCollection { deduct, separate }

/// Sentinel so copyWith can tell "not passed" from "set to null".
const Object _keep = Object();

/// One charge at payout, typed as ₹ [amount] or [percent] of the loan.
class LoanCharge extends Equatable {
  /// [isPercent] defaults to "a % was given"; pass it to keep the unit while
  /// the value is still empty.
  const LoanCharge({
    required this.name,
    this.amount,
    this.percent,
    bool? isPercent,
  }) : isPercent = isPercent ?? percent != null;

  final String name;
  final double? amount;
  final double? percent;

  /// The lender chose % (of the loan amount) instead of ₹.
  final bool isPercent;

  Map<String, dynamic> toJson() => {
    'name': name.trim(),
    if (isPercent) 'percent': percent ?? 0 else 'amount': amount ?? 0,
  };

  @override
  List<Object?> get props => [name, amount, percent, isPercent];
}

/// Everything typed in the "Give loan" form. [toJson] is the API body for
/// POST /loans/preview and POST /loans.
class LoanDraft extends Equatable {
  const LoanDraft({
    this.borrowerId,
    this.kind = LoanKind.emi,
    this.principal,
    required this.givenOn,
    this.loanNumber = '',
    this.note = '',
    this.interestMode = InterestMode.rate,
    this.method = InterestMethod.flat,
    this.ratePercent,
    this.ratePer = RatePer.month,
    this.interestAmount,
    this.upfrontInterest = false,
    this.count,
    this.frequency = Frequency.monthly,
    this.weekdays = const {0, 1, 2, 3, 4, 5, 6},
    this.firstDueOn,
    this.firstDueGrace = true,
    this.dueOn,
    this.charges = const [],
    this.chargesCollection = ChargesCollection.deduct,
    this.penaltyAmount = 0,
    this.graceDays = 0,
    this.dealerChosen = false,
    this.dealerName = '',
    this.purpose,
    this.purposeOther = '',
    this.vehicleNumber = '',
    this.chassisNumber = '',
    this.assetDetails = '',
  });

  /// Assigned to: false = the lender's own business, true = a dealer typed in
  /// [dealerName] (client requirement, 16 Dec 2026).
  final bool dealerChosen;
  final String dealerName;

  /// What the loan is for, and the vehicle / chassis number (may be added later).
  final LoanPurpose? purpose;
  final String purposeOther;
  final String vehicleNumber;
  final String chassisNumber;
  final String assetDetails;

  final String? borrowerId;
  final LoanKind kind;
  final double? principal;
  final DateTime givenOn;
  final String loanNumber;
  final String note;

  final InterestMode interestMode;
  final InterestMethod method;
  final double? ratePercent;
  final RatePer ratePer;
  final double? interestAmount;
  final bool upfrontInterest;

  final int? count;
  final Frequency frequency;

  /// Daily kishte: collection days, 0 = Sunday … 6 = Saturday.
  final Set<int> weekdays;
  final DateTime? firstDueOn;

  /// First EMI later than usual: true = grace, the EMI stays as usual (no
  /// interest for the extra days). Selected by default (owner, 16 Dec 2026).
  final bool firstDueGrace;
  final DateTime? dueOn;

  final List<LoanCharge> charges;
  final ChargesCollection chargesCollection;

  /// ₹ added once to each missed kisht (tracker 3.6).
  final double penaltyAmount;
  final int graceDays;

  /// Reducing needs a rate per period; a fixed amount, "on the loan amount"
  /// and one-time loans are always flat.
  bool get reducingAllowed =>
      kind != LoanKind.oneTime &&
      interestMode == InterestMode.rate &&
      ratePer != RatePer.loan;

  InterestMethod get effectiveMethod =>
      reducingAllowed ? method : InterestMethod.flat;

  bool get upfrontAllowed =>
      kind != LoanKind.byaj &&
      interestMode != InterestMode.none &&
      effectiveMethod == InterestMethod.flat;

  /// A typed vehicle / chassis number that the server would refuse (same rules).
  String? get assetProblem {
    String? check(String text, String label, int min, int max) {
      final t = text.trim();
      if (t.isEmpty) return null;
      if (!RegExp(r'^[A-Za-z0-9\s-]*$').hasMatch(t)) {
        return '$label: use letters, numbers, spaces or - only';
      }
      final n = cleanNumber(t).length;
      if (n < min || n > max) return '$label must have $min–$max letters / numbers';
      return null;
    }

    return check(vehicleNumber, 'Vehicle number', 4, 15) ??
        check(chassisNumber, 'Chassis number', 5, 25);
  }

  /// What is still missing before the server can work out the numbers.
  /// null = ready for a preview.
  String? get missing {
    if ((principal ?? 0) <= 0) return 'Enter the loan amount';
    final asset = assetProblem;
    if (asset != null) return asset;
    if (dealerChosen && dealerName.trim().isEmpty) return 'Enter the dealer name';
    if (kind == LoanKind.byaj) {
      if ((ratePercent ?? 0) <= 0) return 'Enter the interest rate';
      return null;
    }
    if (interestMode == InterestMode.rate && ratePercent == null) {
      return 'Enter the interest rate';
    }
    if (interestMode == InterestMode.amount && interestAmount == null) {
      return 'Enter the interest amount';
    }
    if (kind == LoanKind.emi) {
      if ((count ?? 0) < 1) return 'Enter the number of EMIs';
      if (frequency == Frequency.daily && weekdays.isEmpty) {
        return 'Choose at least one collection day';
      }
    }
    if (kind == LoanKind.oneTime && dueOn == null) return 'Choose the due date';
    return null;
  }

  static String ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Map<String, dynamic> toJson() {
    final body = <String, dynamic>{
      'kind': kind.json,
      'borrowerId': ?borrowerId,
      'principal': principal,
      'givenOn': ymd(givenOn),
      if (loanNumber.trim().isNotEmpty) 'loanNumber': loanNumber.trim(),
      if (note.trim().isNotEmpty) 'note': note.trim(),
      'charges': [
        for (final c in charges)
          if (c.name.trim().isNotEmpty) c.toJson(),
      ],
      'chargesCollection': chargesCollection.name,
      'penalty': {'amount': penaltyAmount, 'graceDays': graceDays},
      if (dealerChosen && dealerName.trim().isNotEmpty)
        'assignedTo': dealerName.trim(),
      if (purpose != null) 'purpose': purpose!.api,
      if (purpose == LoanPurpose.other && purposeOther.trim().isNotEmpty)
        'purposeOther': purposeOther.trim(),
      if (vehicleNumber.trim().isNotEmpty ||
          chassisNumber.trim().isNotEmpty ||
          assetDetails.trim().isNotEmpty)
        'asset': {
          if (vehicleNumber.trim().isNotEmpty) 'vehicleNumber': vehicleNumber.trim(),
          if (chassisNumber.trim().isNotEmpty) 'chassisNumber': chassisNumber.trim(),
          if (assetDetails.trim().isNotEmpty) 'details': assetDetails.trim(),
        },
    };

    if (kind == LoanKind.byaj) {
      body['interest'] = {
        'ratePercent': ratePercent,
        'ratePer': ratePer == RatePer.year ? 'year' : 'month',
        'method': method.name,
      };
      return body;
    }

    body['interest'] = switch (interestMode) {
      InterestMode.none => {'mode': 'none'},
      InterestMode.amount => {'mode': 'amount', 'amount': interestAmount},
      InterestMode.rate => {
        'mode': 'rate',
        'method': effectiveMethod.name,
        'ratePercent': ratePercent,
        'ratePer': ratePer.name,
      },
    };
    body['upfrontInterest'] = upfrontAllowed && upfrontInterest;
    if (kind == LoanKind.emi) {
      body['emi'] = {
        'count': count,
        'frequency': frequency.name,
        if (frequency == Frequency.daily)
          'weekdays': (weekdays.toList()..sort()),
        if (firstDueOn != null) 'firstDueOn': ymd(firstDueOn!),
        if (firstDueOn != null) 'firstDueGrace': firstDueGrace,
      };
    } else {
      body['dueOn'] = dueOn == null ? null : ymd(dueOn!);
    }
    return body;
  }

  LoanDraft copyWith({
    Object? borrowerId = _keep,
    LoanKind? kind,
    Object? principal = _keep,
    DateTime? givenOn,
    String? loanNumber,
    String? note,
    InterestMode? interestMode,
    InterestMethod? method,
    Object? ratePercent = _keep,
    RatePer? ratePer,
    Object? interestAmount = _keep,
    bool? upfrontInterest,
    Object? count = _keep,
    Frequency? frequency,
    Set<int>? weekdays,
    Object? firstDueOn = _keep,
    bool? firstDueGrace,
    Object? dueOn = _keep,
    List<LoanCharge>? charges,
    ChargesCollection? chargesCollection,
    double? penaltyAmount,
    int? graceDays,
    bool? dealerChosen,
    String? dealerName,
    Object? purpose = _keep,
    String? purposeOther,
    String? vehicleNumber,
    String? chassisNumber,
    String? assetDetails,
  }) {
    T? pick<T>(Object? v, T? current) =>
        identical(v, _keep) ? current : v as T?;
    return LoanDraft(
      borrowerId: pick<String>(borrowerId, this.borrowerId),
      kind: kind ?? this.kind,
      principal: pick<double>(principal, this.principal),
      givenOn: givenOn ?? this.givenOn,
      loanNumber: loanNumber ?? this.loanNumber,
      note: note ?? this.note,
      interestMode: interestMode ?? this.interestMode,
      method: method ?? this.method,
      ratePercent: pick<double>(ratePercent, this.ratePercent),
      ratePer: ratePer ?? this.ratePer,
      interestAmount: pick<double>(interestAmount, this.interestAmount),
      upfrontInterest: upfrontInterest ?? this.upfrontInterest,
      count: pick<int>(count, this.count),
      frequency: frequency ?? this.frequency,
      weekdays: weekdays ?? this.weekdays,
      firstDueOn: pick<DateTime>(firstDueOn, this.firstDueOn),
      firstDueGrace: firstDueGrace ?? this.firstDueGrace,
      dueOn: pick<DateTime>(dueOn, this.dueOn),
      charges: charges ?? this.charges,
      chargesCollection: chargesCollection ?? this.chargesCollection,
      penaltyAmount: penaltyAmount ?? this.penaltyAmount,
      graceDays: graceDays ?? this.graceDays,
      dealerChosen: dealerChosen ?? this.dealerChosen,
      dealerName: dealerName ?? this.dealerName,
      purpose: pick<LoanPurpose>(purpose, this.purpose),
      purposeOther: purposeOther ?? this.purposeOther,
      vehicleNumber: vehicleNumber ?? this.vehicleNumber,
      chassisNumber: chassisNumber ?? this.chassisNumber,
      assetDetails: assetDetails ?? this.assetDetails,
    );
  }

  @override
  List<Object?> get props => [
    borrowerId,
    kind,
    principal,
    givenOn,
    loanNumber,
    note,
    interestMode,
    method,
    ratePercent,
    ratePer,
    interestAmount,
    upfrontInterest,
    count,
    frequency,
    weekdays,
    firstDueOn,
    firstDueGrace,
    dueOn,
    charges,
    chargesCollection,
    penaltyAmount,
    graceDays,
    dealerChosen,
    dealerName,
    purpose,
    purposeOther,
    vehicleNumber,
    chassisNumber,
    assetDetails,
  ];
}
