import 'package:equatable/equatable.dart';

import '../../../borrowers/data/models/borrower_model.dart'
    show BorrowerCollector;

/// A borrower with something late, in the section of their most late loan.
class LateBorrower extends Equatable {
  const LateBorrower({
    required this.id,
    required this.name,
    required this.mobile,
    this.village,
    required this.bucket,
    required this.days,
    this.lateAmount = 0,
    this.lateLoans = 1,
    this.collector,
  });

  factory LateBorrower.fromJson(Map<String, dynamic> j) => LateBorrower(
    id: j['id'] as String,
    name: j['name'] as String,
    mobile: j['mobile'] as String,
    village: j['village'] as String?,
    bucket: j['bucket'] as String,
    days: (j['days'] as num).toInt(),
    lateAmount: (j['lateAmount'] as num? ?? 0).toDouble(),
    lateLoans: (j['lateLoans'] as num? ?? 1).toInt(),
    collector: j['collector'] == null
        ? null
        : BorrowerCollector.fromJson(j['collector'] as Map<String, dynamic>),
  );

  final String id;
  final String name;
  final String mobile;
  final String? village;

  /// "1-30", "31-60" … "180+".
  final String bucket;
  final int days;

  /// Late on all their loans.
  final double lateAmount;
  final int lateLoans;

  /// The employee who collects from them; null = nobody.
  final BorrowerCollector? collector;

  @override
  List<Object?> get props => [id, bucket, days, lateAmount, collector];
}

/// "31–60 days" and the borrowers in it, most days late first.
class LateSection extends Equatable {
  const LateSection({
    required this.key,
    required this.label,
    required this.borrowers,
  });

  final String key;
  final String label;
  final List<LateBorrower> borrowers;

  double get lateAmount =>
      borrowers.fold<int>(0, (t, b) => t + (b.lateAmount * 100).round()) / 100;

  /// Who has them now, most first: "Suresh 12 · Not assigned 5".
  String get who {
    final counts = <String?, (String, int)>{};
    for (final b in borrowers) {
      final c = b.collector;
      final name = c == null
          ? 'Not assigned'
          : c.active
          ? c.name
          : '${c.name} (login off)';
      counts[c?.id] = (name, (counts[c?.id]?.$2 ?? 0) + 1);
    }
    final list = counts.values.toList()..sort((a, b) => b.$2.compareTo(a.$2));
    return list.map((c) => '${c.$1} ${c.$2}').join(' · ');
  }

  static List<LateSection> listFromJson(Map<String, dynamic> j) {
    final all = [
      for (final i in j['items'] as List<dynamic>)
        LateBorrower.fromJson(i as Map<String, dynamic>),
    ];
    return [
      for (final b in (j['buckets'] as List<dynamic>).cast<Map>())
        LateSection(
          key: b['key'] as String,
          label: b['label'] as String,
          borrowers: all.where((i) => i.bucket == b['key']).toList(),
        ),
    ];
  }

  @override
  List<Object?> get props => [key, label, borrowers];
}
