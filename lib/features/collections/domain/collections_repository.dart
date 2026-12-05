import '../data/models/collection_models.dart';

abstract class CollectionsRepository {
  /// Open loans for one [view]; [days] = how far ahead "coming up" looks.
  Future<CollectionsData> load({
    required CollectionView view,
    int days = 7,
    String search = '',
  });
}
