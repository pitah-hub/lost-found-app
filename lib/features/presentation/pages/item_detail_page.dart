import 'package:find_it/app/providers.dart';
import 'package:find_it/features/presentation/pages/item_location_map_page.dart';
import 'package:find_it/features/presentation/widgets/claim_item_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ItemDetailPage extends ConsumerWidget {
  const ItemDetailPage({super.key, required this.itemId});

  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(itemsStreamProvider);
    final currentUid = ref.watch(firebaseAuthProvider).currentUser?.uid;

    return Scaffold(
      appBar: AppBar(title: const Text('Item Details')),
      body: itemsAsync.when(
        data: (items) {
          final item = items.cast<Map<String, dynamic>?>().firstWhere(
            (element) => element?['id'] == itemId,
            orElse: () => null,
          );
          if (item == null) {
            return const Center(child: Text('Item not found'));
          }

          final title = (item['title'] ?? item['category'] ?? 'Untitled')
              .toString();
          final description = (item['description'] ?? '').toString();
          final location =
              (item['publicLocationName'] ?? item['locationLabel'] ?? 'Unknown')
                  .toString();
          final type = (item['type'] ?? '').toString().toLowerCase();
          final status = (item['status'] ?? '').toString().toLowerCase();
          final imageUrl = item['imageUrl']?.toString();
          final reporterId = (item['reporterId'] ?? item['userId'] ?? '')
              .toString();
          final canClaim =
              type == 'found' &&
              status != 'claimed' &&
              status != 'approved' &&
              status != 'returned' &&
              status != 'recovered' &&
              status != 'resolved' &&
              status != 'deleted' &&
              reporterId.isNotEmpty &&
              reporterId != currentUid;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (imageUrl != null && imageUrl.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    imageUrl,
                    height: 220,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) =>
                        _ImageFallback(title: title),
                  ),
                )
              else
                _ImageFallback(title: title),
              const SizedBox(height: 16),
              Text(title, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(description),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(Icons.place_outlined),
                  const SizedBox(width: 8),
                  Expanded(child: Text(location)),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  Chip(label: Text(type.isEmpty ? 'unknown' : type)),
                  Chip(label: Text(status.isEmpty ? 'unknown' : status)),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton.tonalIcon(
                onPressed: () {
                  final lat = _toDouble(item['lat']);
                  final lng = _toDouble(item['lng']);
                  if (lat == null || lng == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Location unavailable for this item'),
                      ),
                    );
                    return;
                  }
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          ItemMapPage(lat: lat, lng: lng, title: title),
                    ),
                  );
                },
                icon: const Icon(Icons.map_outlined),
                label: const Text('View on Map'),
              ),
              if (canClaim) ...[
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => showDialog(
                    context: context,
                    builder: (_) => ClaimItemDialog(item: item),
                  ),
                  child: const Text('Claim This Item'),
                ),
              ],
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error loading item: $e')),
      ),
    );
  }

  double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }
}

class _ImageFallback extends StatelessWidget {
  const _ImageFallback({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 180,
      decoration: BoxDecoration(
        color: Colors.grey.shade200,
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium,
        textAlign: TextAlign.center,
      ),
    );
  }
}
