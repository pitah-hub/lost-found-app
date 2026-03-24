import 'package:flutter_test/flutter_test.dart';
import 'package:find_it/features/matching/data/services/smart_match_service.dart';

void main() {
  final service = SmartMatchService();

  Map<String, dynamic> buildItem({
    required String type,
    required String title,
    required String category,
    required String description,
    required String location,
    required DateTime createdAt,
    List<String> labels = const <String>[],
    String color = '',
    String locationBuildingId = '',
    String locationZoneId = '',
  }) {
    return <String, dynamic>{
      'type': type,
      'title': title,
      'category': category,
      'categoryKey': service.normalizeCategory(category),
      'description': description,
      'locationLabel': location,
      'publicLocationName': location,
      'locationBuildingId': locationBuildingId,
      'locationZoneId': locationZoneId,
      'createdAt': createdAt,
      'labels': labels,
      'color': color,
    };
  }

  group('SmartMatchService.computeScorePreview', () {
    test('returns zero when categories do not match', () {
      final foundItem = buildItem(
        type: 'found',
        title: 'HP Laptop',
        category: 'Electronics',
        description: 'silver hp laptop found near library',
        location: 'Library Block A',
        createdAt: DateTime(2026, 3, 20, 10),
        labels: const ['laptop', 'computer', 'silver'],
        color: 'silver',
      );
      final lostItem = buildItem(
        type: 'lost',
        title: 'Brown Backpack',
        category: 'Bags',
        description: 'brown backpack missing near engineering',
        location: 'Engineering Block',
        createdAt: DateTime(2026, 3, 20, 8),
        labels: const ['bag', 'brown'],
        color: 'brown',
      );

      final score = service.computeScorePreview(
        source: foundItem,
        candidate: lostItem,
      );

      expect(score.score, 0);
      expect(score.scorePercent, 0);
      expect(score.categoryGate, 0);
    });

    test(
      'gives stronger candidates materially higher scores than weak ones',
      () {
        final foundItem = buildItem(
          type: 'found',
          title: 'Black iPhone 14',
          category: 'Electronics',
          description: 'black iphone 14 with clear case found at library desk',
          location: 'Library Desk',
          locationBuildingId: 'library',
          locationZoneId: 'library',
          createdAt: DateTime(2026, 3, 20, 11),
          labels: const ['phone', 'iphone', 'electronics', 'black'],
          color: 'black',
        );

        final strongLost = buildItem(
          type: 'lost',
          title: 'iPhone 14',
          category: 'Phone',
          description: 'lost black iphone 14 with transparent case in library',
          location: 'Library Block A',
          locationBuildingId: 'library',
          locationZoneId: 'library',
          createdAt: DateTime(2026, 3, 20, 9),
          labels: const ['iphone', 'phone', 'black'],
          color: 'black',
        );

        final weakLost = buildItem(
          type: 'lost',
          title: 'Device',
          category: 'Electronics',
          description: 'missing gadget somewhere on campus',
          location: 'Main Gate',
          locationBuildingId: 'main_gate',
          locationZoneId: 'main_gate',
          createdAt: DateTime(2026, 2, 15, 9),
          labels: const ['electronics'],
          color: 'blue',
        );

        final strongScore = service.computeScorePreview(
          source: foundItem,
          candidate: strongLost,
        );
        final weakScore = service.computeScorePreview(
          source: foundItem,
          candidate: weakLost,
        );

        expect(strongScore.score, greaterThan(weakScore.score));
        expect(strongScore.scorePercent, greaterThanOrEqualTo(65));
        expect(
          strongScore.scorePercent - weakScore.scorePercent,
          greaterThan(20),
        );
        expect(weakScore.scorePercent, lessThanOrEqualTo(45));
      },
    );
  });

  group('SmartMatchService.buildItemSummaryIndex', () {
    test('keeps the best score per item and counts linked matches', () {
      final records = <SmartMatchRecord>[
        SmartMatchRecord(
          id: 'm1',
          sourceItemId: 'found_1',
          candidateItemId: 'lost_1',
          sourceOwnerId: 'finder_1',
          targetOwnerId: 'owner_1',
          matchScore: 62,
          confidenceScore: 0.62,
          level: 'suggested',
          createdAt: DateTime(2026, 3, 20, 9),
          updatedAt: DateTime(2026, 3, 20, 9),
        ),
        SmartMatchRecord(
          id: 'm2',
          sourceItemId: 'found_1',
          candidateItemId: 'lost_2',
          sourceOwnerId: 'finder_1',
          targetOwnerId: 'owner_2',
          matchScore: 84,
          confidenceScore: 0.84,
          level: 'strong',
          createdAt: DateTime(2026, 3, 21, 9),
          updatedAt: DateTime(2026, 3, 21, 9),
        ),
      ];

      final summaries = SmartMatchService.buildItemSummaryIndex(records);

      expect(summaries['found_1']?.bestScore, 84);
      expect(summaries['found_1']?.isStrong, isTrue);
      expect(summaries['found_1']?.matchCount, 2);
      expect(summaries['lost_1']?.bestScore, 62);
      expect(summaries['lost_2']?.bestScore, 84);
    });
  });
}
