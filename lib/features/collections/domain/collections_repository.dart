import '../data/models/collection_models.dart';
import '../data/models/dues_models.dart';

abstract class CollectionsRepository {
  /// Open loans for one [view]; [days] = how far ahead "coming up" looks.
  /// [limit] loans per page; [cursor] = nextCursor of the page before.
  Future<CollectionsData> load({
    required CollectionView view,
    int days = 7,
    String search = '',
    String? cursor,
    int limit = 30,
  });

  /// By date (client requirement #2): what is still to collect, or still late,
  /// on the chosen dates. [from] null = no start (overdue: every late kisht).
  Future<DuesData> loadDues({
    required DuesMode mode,
    DateTime? from,
    DateTime? to,
    String search = '',
    String? cursor,
    int limit = 30,
  });
}
