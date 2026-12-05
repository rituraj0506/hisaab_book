import '../data/models/collection_models.dart';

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
}
