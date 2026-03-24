enum ItemType { lost, found }

enum ItemStatus {
  open,
  available,
  matched,
  pending,
  claimed,
  approved,
  verified,
  returned,
  recovered,
  resolved,
}

class LostFoundItem {
  const LostFoundItem({
    required this.id,
    required this.reporterId,
    required this.type,
    required this.category,
    required this.description,
    required this.locationLabel,
    required this.status,
    required this.createdAt,
    this.imageUrl,
    this.securityQuestion,
  });

  final String id;
  final String reporterId;
  final ItemType type;
  final String category;
  final String description;
  final String locationLabel;
  final ItemStatus status;
  final DateTime createdAt;
  final String? imageUrl;
  final String? securityQuestion;

  LostFoundItem copyWith({
    String? id,
    String? reporterId,
    ItemType? type,
    String? category,
    String? description,
    String? locationLabel,
    ItemStatus? status,
    DateTime? createdAt,
    String? imageUrl,
    String? securityQuestion,
  }) {
    return LostFoundItem(
      id: id ?? this.id,
      reporterId: reporterId ?? this.reporterId,
      type: type ?? this.type,
      category: category ?? this.category,
      description: description ?? this.description,
      locationLabel: locationLabel ?? this.locationLabel,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      imageUrl: imageUrl ?? this.imageUrl,
      securityQuestion: securityQuestion ?? this.securityQuestion,
    );
  }
}
