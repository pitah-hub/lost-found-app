import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:find_it/features/items/domain/entities/item_claim.dart';
import 'package:find_it/features/items/domain/entities/lost_found_item.dart';
import 'package:find_it/features/items/domain/repositories/item_repository.dart';

class FirestoreItemRepositoryImpl implements ItemRepository {
  FirestoreItemRepositoryImpl(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _items =>
      _firestore.collection('items');
  CollectionReference<Map<String, dynamic>> get _claims =>
      _firestore.collection('claims');

  @override
  Future<List<LostFoundItem>> getOpenItems({ItemType? filter}) async {
    Query<Map<String, dynamic>> query = _items.where(
      'status',
      whereIn: ['open', 'available', 'matched', 'pending', 'claimed', 'approved'],
    );
    if (filter != null) {
      query = query.where('type', isEqualTo: filter.name);
    }
    final snapshot = await query.get();
    final items = snapshot.docs
        .map((doc) => _fromItemMap(doc.id, doc.data()))
        .toList();
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  @override
  Future<LostFoundItem?> getItemById(String id) async {
    final snapshot = await _items.doc(id).get();
    if (!snapshot.exists) return null;
    return _fromItemMap(snapshot.id, snapshot.data()!);
  }

  @override
  Future<void> reportItem(LostFoundItem item) async {
    await _items.doc(item.id).set({
      'itemId': item.id,
      'title': item.category,
      'reporterId': item.reporterId,
      'type': item.type.name,
      'category': item.category,
      'description': item.description,
      'publicLocationName': item.locationLabel,
      'locationLabel': item.locationLabel,
      'status': item.status.name,
      'imageUrl': item.imageUrl,
      'createdAt': Timestamp.fromDate(item.createdAt),
    }, SetOptions(merge: true));
  }

  @override
  Future<ItemClaim> submitClaim({
    required String itemId,
    required String claimantId,
    required Map<String, String> verificationAnswers,
  }) async {
    final item = await getItemById(itemId);
    if (item == null) {
      throw StateError('Item not found.');
    }

    final claimId = DateTime.now().microsecondsSinceEpoch.toString();
    final createdAt = DateTime.now();
    final claim = ItemClaim(
      id: claimId,
      itemId: itemId,
      claimantId: claimantId,
      finderId: item.reporterId,
      verificationAnswers: verificationAnswers,
      status: ClaimStatus.pending,
      chatSessionId: 'claim_chat_$claimId',
      createdAt: createdAt,
    );

    await _claims.doc(claimId).set({
      'itemId': claim.itemId,
      'claimantId': claim.claimantId,
      'finderId': claim.finderId,
      'verificationAnswers': claim.verificationAnswers,
      'status': claim.status.name,
      'chatSessionId': claim.chatSessionId,
      'createdAt': Timestamp.fromDate(createdAt),
    }, SetOptions(merge: true));

    return claim;
  }

  @override
  Future<void> markResolved(String itemId) async {
    await _items.doc(itemId).set({
      'status': ItemStatus.resolved.name,
      'resolvedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  LostFoundItem _fromItemMap(String id, Map<String, dynamic> data) {
    final typeStr = data['type'] as String? ?? 'lost';
    final statusStr = data['status'] as String? ?? 'open';
    final createdAt =
        (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
    return LostFoundItem(
      id: data['itemId'] as String? ?? id,
      reporterId: data['reporterId'] as String? ?? '',
      type: typeStr == 'found' ? ItemType.found : ItemType.lost,
      category:
          data['category'] as String? ?? data['title'] as String? ?? 'Item',
      description: data['description'] as String? ?? '',
      locationLabel:
          data['publicLocationName'] as String? ??
          data['locationLabel'] as String? ??
          '',
      status: switch (statusStr) {
        'available' => ItemStatus.available,
        'matched' => ItemStatus.matched,
        'pending' => ItemStatus.pending,
        'claimed' => ItemStatus.claimed,
        'approved' => ItemStatus.approved,
        'verified' => ItemStatus.verified,
        'returned' => ItemStatus.returned,
        'recovered' => ItemStatus.recovered,
        'resolved' => ItemStatus.resolved,
        _ => ItemStatus.open,
      },
      createdAt: createdAt,
      imageUrl: data['imageUrl'] as String?,
      securityQuestion: null,
    );
  }
}
