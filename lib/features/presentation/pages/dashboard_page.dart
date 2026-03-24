import 'package:find_it/app/providers.dart';
import 'package:find_it/features/presentation/pages/item_location_map_page.dart';
import 'package:find_it/features/presentation/widgets/claim_item_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key, required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUid = ref.watch(firebaseAuthProvider).currentUser?.uid;
    final reporterId = _s(item['reporterId']).isEmpty
        ? _s(item['userId'])
        : _s(item['reporterId']);
    final itemType = _s(item['type']).toLowerCase();
    final itemStatus = _s(item['status']).toLowerCase();
    final canClaim =
        itemType == 'found' &&
        itemStatus != 'pending' &&
        itemStatus != 'claimed' &&
        itemStatus != 'returned' &&
        itemStatus != 'resolved' &&
        itemStatus != 'deleted' &&
        reporterId.isNotEmpty &&
        reporterId != currentUid;

    final title = _s(item['title']).isEmpty
        ? _s(item['category'])
        : _s(item['title']);
    final imageUrl = _s(item['imageUrl']);
    final lat = _toDouble(item['lat']);
    final lng = _toDouble(item['lng']);
    final status = _s(item['status']);
    final location = _s(item['publicLocationName']).isEmpty
        ? _s(item['locationLabel'])
        : _s(item['publicLocationName']);
    final finderName = _s(item['reporterName']).isEmpty
        ? _s(item['finderName']).isEmpty
              ? 'Campus Finder'
              : _s(item['finderName'])
        : _s(item['reporterName']);
    final trustLabel = _s(item['finderTrust']).isEmpty
        ? _s(item['trustScore']).isEmpty
              ? '--'
              : _s(item['trustScore'])
        : _s(item['finderTrust']);

    return Scaffold(
      backgroundColor: const Color(0xFF0B1424),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0B1424), Color(0xFF16233A), Color(0xFF0D172B)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: Color(0xFFD4E2F3),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        'Dashboard',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: const Color(0xFFE3ECF8),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: _statusColor(status).withValues(alpha: 0.2),
                        border: Border.all(color: _statusColor(status)),
                      ),
                      child: Text(
                        status.isEmpty ? 'unknown' : status.toUpperCase(),
                        style: TextStyle(
                          color: _statusColor(status),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _DarkCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: imageUrl.isNotEmpty
                            ? Image.network(
                                imageUrl,
                                width: double.infinity,
                                height: 200,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    _imageFallback(title),
                              )
                            : _imageFallback(title),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        title.isEmpty ? 'Item' : title,
                        style: const TextStyle(
                          color: Color(0xFFF3F8FF),
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_statusLabel(status)} • ${location.isEmpty ? 'Campus area' : location}',
                        style: const TextStyle(color: Color(0xFFB7C9DE)),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _timeAgo(item['createdAt']),
                        style: const TextStyle(
                          color: Color(0xFF8EA5BF),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _DarkCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Location',
                        style: TextStyle(
                          color: Color(0xFFE7F0FA),
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        height: 120,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: const LinearGradient(
                            colors: [Color(0xFF405D7A), Color(0xFF2D465F)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            location.isEmpty ? 'Campus Search Area' : location,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: (lat == null || lng == null)
                            ? null
                            : () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ItemMapPage(
                                    lat: lat,
                                    lng: lng,
                                    title: title,
                                  ),
                                ),
                              ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(double.infinity, 44),
                          backgroundColor: const Color(0xFF42B4D4),
                        ),
                        icon: const Icon(Icons.navigation_outlined),
                        label: const Text('Get Directions'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _DarkCard(
                  child: Row(
                    children: [
                      const CircleAvatar(
                        radius: 24,
                        backgroundColor: Color(0xFF2E4560),
                        child: Icon(Icons.person, color: Color(0xFFB8CBE0)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Contact Finder',
                              style: TextStyle(
                                color: Color(0xFFE9F1FC),
                                fontWeight: FontWeight.w700,
                                fontSize: 20,
                              ),
                            ),
                            Text(
                              '$finderName • Trust: $trustLabel',
                              style: const TextStyle(color: Color(0xFFAFC2D8)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: canClaim
                      ? () => showDialog(
                          context: context,
                          builder: (_) => ClaimItemDialog(item: item),
                        )
                      : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 50),
                    backgroundColor: canClaim
                        ? const Color(0xFFF1B72D)
                        : const Color(0xFF596377),
                    foregroundColor: Colors.black87,
                  ),
                  icon: const Icon(Icons.send_rounded),
                  label: Text(
                    canClaim ? 'Claim & Message Finder' : 'Claim unavailable',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Use secure campus zones (Security Desk / Library / Admin Block) for handover.',
                  style: TextStyle(color: Color(0xFF8FA5BD), fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _s(dynamic value) => (value ?? '').toString().trim();

  static double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(_s(value));
  }

  static Widget _imageFallback(String title) {
    return Container(
      width: double.infinity,
      height: 200,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: const LinearGradient(
          colors: [Color(0xFF273955), Color(0xFF1A2A42)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        title.isEmpty ? 'Item' : title,
        style: const TextStyle(
          color: Color(0xFFCBD8E7),
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  static String _timeAgo(dynamic createdAt) {
    DateTime? dt;
    if (createdAt is DateTime) dt = createdAt;
    if (createdAt?.runtimeType.toString() == 'Timestamp') {
      dt = createdAt.toDate() as DateTime;
    }
    if (createdAt is String) dt = DateTime.tryParse(createdAt);
    if (dt == null) return 'Just now';

    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} hr ago';
    return '${diff.inDays} d ago';
  }

  static String _statusLabel(String status) {
    switch (status.toLowerCase()) {
      case 'open':
        return 'Open';
      case 'available':
        return 'Available';
      case 'matched':
        return 'Matched';
      case 'pending':
        return 'Pending';
      case 'approved':
      case 'accepted':
        return 'Approved';
      case 'claimed':
        return 'Claimed';
      case 'returned':
        return 'Returned';
      case 'recovered':
        return 'Recovered';
      case 'resolved':
        return 'Resolved';
      default:
        return 'Unknown';
    }
  }

  static Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'open':
        return const Color(0xFF56C2FF);
      case 'available':
        return const Color(0xFF56C2FF);
      case 'matched':
        return const Color(0xFF5EC2FF);
      case 'pending':
        return const Color(0xFFF1B72D);
      case 'approved':
      case 'accepted':
        return const Color(0xFF56D699);
      case 'claimed':
        return const Color(0xFF7D96F6);
      case 'returned':
        return const Color(0xFF56D699);
      case 'recovered':
        return const Color(0xFF56D699);
      case 'resolved':
        return const Color(0xFF4ED174);
      default:
        return const Color(0xFFE76969);
    }
  }
}

class _DarkCard extends StatelessWidget {
  const _DarkCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1A2740),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF2B3D5D)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x220A1629),
            blurRadius: 12,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: child,
    );
  }
}
