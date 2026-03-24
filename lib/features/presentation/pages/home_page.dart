import 'package:find_it/app/providers.dart';
import 'package:find_it/features/items/domain/entities/lost_found_item.dart';
import 'package:find_it/features/matching/data/services/smart_match_service.dart';
import 'package:find_it/features/presentation/pages/activity_page.dart';
import 'package:find_it/features/presentation/pages/chats_page.dart';
import 'package:find_it/features/presentation/pages/dashboard_page.dart';
import 'package:find_it/features/presentation/pages/profile_page.dart';
import 'package:find_it/features/presentation/pages/report_page.dart';
import 'package:find_it/features/presentation/widgets/claim_item_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

const _filters = <String>[
  'All',
  'Electronics',
  'IDs & Wallets',
  'Keys',
  'Bags',
];

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  int _tabIndex = 0;

  void _openReport({ItemType initialType = ItemType.lost}) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ReportPage(initialType: initialType)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      _DiscoveryHome(onOpenReport: _openReport),
      const ActivityPage(),
      const ChatsPage(),
      const TrustProfilePage(),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: IndexedStack(index: _tabIndex, children: pages),
      bottomNavigationBar: _MainNavBar(
        selectedIndex: _tabIndex,
        onSelect: (index) => setState(() => _tabIndex = index),
        onOpenReport: _openReport,
      ),
    );
  }
}

class _DiscoveryHome extends ConsumerStatefulWidget {
  const _DiscoveryHome({required this.onOpenReport});

  final void Function({ItemType initialType}) onOpenReport;

  @override
  ConsumerState<_DiscoveryHome> createState() => _DiscoveryHomeState();
}

class _DiscoveryHomeState extends ConsumerState<_DiscoveryHome> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final itemsAsync = ref.watch(itemsStreamProvider);
    final items = itemsAsync.valueOrNull ?? <Map<String, dynamic>>[];
    final recent = List<Map<String, dynamic>>.from(items)
      ..sort((a, b) => _dt(b['createdAt']).compareTo(_dt(a['createdAt'])));
    final activity = recent.take(4).toList();
    final profileAsync = ref.watch(currentUserProfileProvider);
    final user = ref.watch(firebaseAuthProvider).currentUser;
    final userName = _displayName(
      profileAsync.valueOrNull,
      user?.displayName,
      user?.email,
    );

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0B1324), Color(0xFF0F172A), Color(0xFF0B1324)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 32, 18, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                children: [
                  const Icon(
                    Icons.backpack_outlined,
                    color: Color(0xFF9FC5FF),
                    size: 38,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Campus Lost & Found',
                    style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Friendly Campus Community',
                    style: GoogleFonts.inter(
                      color: const Color(0xFFC9D5EC),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Hi, $userName',
                    style: GoogleFonts.inter(
                      color: const Color(0xFF9FC5FF),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: _HeroPanel(
                        title: 'LOST SOMETHING?',
                        body: 'Report a missing item\nand let the campus help.',
                        gradient: const LinearGradient(
                          colors: [Color(0xFFEF4444), Color(0xFFDC2626)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        icon: Icons.search_rounded,
                        buttonLabel: 'Lost Items',
                        buttonColor: Colors.white,
                        buttonTextColor: const Color(0xFFDC2626),
                        onTap: () => _openLostPage(),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: _HeroPanel(
                        title: 'FOUND AN ITEM?',
                        body: 'Help return it to the owner.',
                        gradient: const LinearGradient(
                          colors: [Color(0xFF10B981), Color(0xFF059669)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        icon: Icons.inventory_outlined,
                        buttonLabel: 'Found Items',
                        buttonColor: Colors.white,
                        buttonTextColor: const Color(0xFF0F9C6A),
                        onTap: () => _openFoundPage(),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _ActivityPreview(activity: activity),
            ],
          ),
        ),
      ),
    );
  }

  void _openLostPage({String initialQuery = ''}) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _LostItemsPage(
          onOpenReport: widget.onOpenReport,
          initialQuery: initialQuery,
        ),
      ),
    );
  }

  void _openFoundPage({String initialQuery = ''}) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _FoundItemsPage(
          onOpenReport: widget.onOpenReport,
          initialQuery: initialQuery,
        ),
      ),
    );
  }
}

class _LostItemsPage extends ConsumerStatefulWidget {
  const _LostItemsPage({required this.onOpenReport, this.initialQuery = ''});

  final void Function({ItemType initialType}) onOpenReport;
  final String initialQuery;

  @override
  ConsumerState<_LostItemsPage> createState() => _LostItemsPageState();
}

class _LostItemsPageState extends ConsumerState<_LostItemsPage> {
  final _searchController = TextEditingController();
  String _query = '';
  String _selectedFilter = _filters.first;

  @override
  void initState() {
    super.initState();
    _searchController.text = widget.initialQuery;
    _query = widget.initialQuery.trim().toLowerCase();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final itemsAsync = ref.watch(itemsStreamProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF111827), Color(0xFF151C2B), Color(0xFF0F172A)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Text(
                            'Lost Items',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _DiscoverySearchField(
                        controller: _searchController,
                        onChanged: (value) =>
                            setState(() => _query = value.trim().toLowerCase()),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 36,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _filters.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            final label = _filters[index];
                            final selected = label == _selectedFilter;
                            return ChoiceChip(
                              label: Text(label),
                              selected: selected,
                              onSelected: (_) =>
                                  setState(() => _selectedFilter = label),
                              backgroundColor: const Color(0xFF1E2636),
                              selectedColor: const Color(0xFFE7ECF7),
                              side: const BorderSide(color: Color(0xFF2F3F58)),
                              labelStyle: TextStyle(
                                color: selected
                                    ? const Color(0xFF101827)
                                    : const Color(0xFFC9D4EA),
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 14),
                      const _SectionHeader(
                        title: 'Recently Found Near You',
                        subtitle:
                            'Quickly review nearby found items that match.',
                      ),
                    ],
                  ),
                ),
              ),
              ...itemsAsync.when(
                data: (items) {
                  final visible = _filterItems(items, _selectedFilter, _query);
                  final lostItems = visible
                      .where((item) => _s(item['type']).toLowerCase() == 'lost')
                      .toList();
                  final foundItems = visible
                      .where(
                        (item) => _s(item['type']).toLowerCase() == 'found',
                      )
                      .toList();

                  return [
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 168,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          scrollDirection: Axis.horizontal,
                          itemCount: foundItems.take(6).length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (context, index) {
                            final item = foundItems[index];
                            return _FoundMiniCard(
                              item: item,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => DashboardPage(item: item),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                        child: const _SectionHeader(
                          title: 'All Lost Items',
                          subtitle:
                              'Browse recent lost reports from the community.',
                        ),
                      ),
                    ),
                    if (lostItems.isEmpty)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: Text(
                              'No lost items match your search.',
                              style: TextStyle(color: Color(0xFFA8B3C8)),
                            ),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        sliver: SliverList.builder(
                          itemCount: lostItems.length,
                          itemBuilder: (context, index) {
                            final item = lostItems[index];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _LostRow(
                                item: item,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => DashboardPage(item: item),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                        child: FilledButton(
                          onPressed: () =>
                              widget.onOpenReport(initialType: ItemType.lost),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFFF6B6B),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text('Report Lost Item'),
                        ),
                      ),
                    ),
                  ];
                },
                loading: () => const [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ],
                error: (e, _) => [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Failed to load items: $e',
                          style: const TextStyle(color: Color(0xFFC8D2E5)),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FoundItemsPage extends ConsumerStatefulWidget {
  const _FoundItemsPage({required this.onOpenReport, this.initialQuery = ''});

  final void Function({ItemType initialType}) onOpenReport;
  final String initialQuery;

  @override
  ConsumerState<_FoundItemsPage> createState() => _FoundItemsPageState();
}

class _FoundItemsPageState extends ConsumerState<_FoundItemsPage> {
  final _searchController = TextEditingController();
  String _query = '';
  String _selectedFilter = _filters.first;

  @override
  void initState() {
    super.initState();
    _searchController.text = widget.initialQuery;
    _query = widget.initialQuery.trim().toLowerCase();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final itemsAsync = ref.watch(itemsStreamProvider);
    final user = ref.watch(firebaseAuthProvider).currentUser;

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0F172A), Color(0xFF151C2B), Color(0xFF111827)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Text(
                            'Found Items',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _DiscoverySearchField(
                        controller: _searchController,
                        onChanged: (value) =>
                            setState(() => _query = value.trim().toLowerCase()),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 36,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _filters.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            final label = _filters[index];
                            final selected = label == _selectedFilter;
                            return ChoiceChip(
                              label: Text(label),
                              selected: selected,
                              onSelected: (_) =>
                                  setState(() => _selectedFilter = label),
                              backgroundColor: const Color(0xFF1E2636),
                              selectedColor: const Color(0xFFE7ECF7),
                              side: const BorderSide(color: Color(0xFF2F3F58)),
                              labelStyle: TextStyle(
                                color: selected
                                    ? const Color(0xFF101827)
                                    : const Color(0xFFC9D4EA),
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 14),
                      const _SectionHeader(
                        title: 'Recently Lost Near You',
                        subtitle: 'These owners reported missing items nearby.',
                      ),
                    ],
                  ),
                ),
              ),
              ...itemsAsync.when(
                data: (items) {
                  final visible = _filterItems(items, _selectedFilter, _query);
                  final lostItems = visible
                      .where((item) => _s(item['type']).toLowerCase() == 'lost')
                      .toList();
                  final foundItems = visible
                      .where(
                        (item) => _s(item['type']).toLowerCase() == 'found',
                      )
                      .toList();
                  final matchQuery = MatchItemQuery(
                    foundItems.map((item) => _s(item['id'])),
                  );
                  final matchSummaries =
                      ref
                          .watch(matchSummariesForItemsProvider(matchQuery))
                          .valueOrNull ??
                      const <String, SmartMatchItemSummary>{};

                  return [
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 188,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          scrollDirection: Axis.horizontal,
                          itemCount: lostItems.take(6).length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (context, index) {
                            final item = lostItems[index];
                            return _LostCard(
                              item: item,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => DashboardPage(item: item),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                        child: const _SectionHeader(
                          title: 'All Found Items',
                          subtitle:
                              'Claim available found item reports and help return them.',
                        ),
                      ),
                    ),
                    if (foundItems.isEmpty)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: Text(
                              'No found items match your search.',
                              style: TextStyle(color: Color(0xFFA8B3C8)),
                            ),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        sliver: SliverList.builder(
                          itemCount: foundItems.length,
                          itemBuilder: (context, index) {
                            final effective = foundItems[index];
                            final ownerId = _itemOwnerId(effective);
                            final isOwner = ownerId == (user?.uid ?? '');
                            final canClaim = _canClaim(effective, user?.uid);

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _FoundRow(
                                item: effective,
                                matchSummary:
                                    matchSummaries[_s(effective['id'])],
                                isOwner: isOwner,
                                canClaim: canClaim,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        DashboardPage(item: effective),
                                  ),
                                ),
                                onClaim: () => showDialog(
                                  context: context,
                                  builder: (_) =>
                                      ClaimItemDialog(item: effective),
                                ),
                                onOwnerAction: (action) => _handleOwnerAction(
                                  itemId: _s(effective['id']),
                                  action: action,
                                  currentQuestion: _s(
                                    effective['securityQuestion'],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                        child: FilledButton(
                          onPressed: () =>
                              widget.onOpenReport(initialType: ItemType.found),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF4361EE),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text('Report Found Item'),
                        ),
                      ),
                    ),
                  ];
                },
                loading: () => const [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ],
                error: (e, _) => [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Failed to load items: $e',
                          style: const TextStyle(color: Color(0xFFC8D2E5)),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleOwnerAction({
    required String itemId,
    required _OwnerAction action,
    required String currentQuestion,
  }) async {
    if (itemId.isEmpty) return;
    try {
      if (action == _OwnerAction.delete) {
        await ref.read(appActionsProvider).softDeleteItem(itemId);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Post deleted from feed.')),
        );
        return;
      }

      if (action == _OwnerAction.recovered) {
        await ref.read(appActionsProvider).markItemRecovered(itemId);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Item marked as recovered.')),
        );
        return;
      }

      final edited = await _openEditQuestionDialog(currentQuestion);
      if (!mounted || edited == null) return;
      await ref
          .read(appActionsProvider)
          .updateItemSecurityQuestion(itemId: itemId, securityQuestion: edited);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Verification question updated.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Action failed: $e')));
    }
  }

  Future<String?> _openEditQuestionDialog(String currentQuestion) async {
    final controller = TextEditingController(text: currentQuestion);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit Verification Question'),
        content: TextField(
          controller: controller,
          maxLines: 2,
          decoration: const InputDecoration(
            hintText: 'What detail can only the owner answer?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }
}

class _HeroPanel extends StatelessWidget {
  const _HeroPanel({
    required this.title,
    required this.body,
    required this.gradient,
    required this.icon,
    required this.buttonLabel,
    required this.buttonColor,
    required this.buttonTextColor,
    required this.onTap,
  });

  final String title;
  final String body;
  final LinearGradient gradient;
  final IconData icon;
  final String buttonLabel;
  final Color buttonColor;
  final Color buttonTextColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 360,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 18,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: Colors.white, size: 26),
            ),
            const Spacer(),
            Text(
              title,
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              style: GoogleFonts.inter(
                color: Colors.white.withOpacity(0.9),
                fontSize: 14,
                height: 1.3,
                fontWeight: FontWeight.w500,
              ),
            ),
            const Spacer(),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: onTap,
                style: FilledButton.styleFrom(
                  backgroundColor: buttonColor,
                  foregroundColor: buttonTextColor,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: Text(buttonLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityPreview extends StatelessWidget {
  const _ActivityPreview({required this.activity});

  final List<Map<String, dynamic>> activity;

  @override
  Widget build(BuildContext context) {
    if (activity.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF23324B)),
        ),
        child: Text(
          'Recent activity will appear here once posts are created.',
          style: GoogleFonts.inter(
            color: const Color(0xFFB6C4DA),
            fontSize: 13,
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF23324B)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x22000000),
            blurRadius: 14,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recent Activity',
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          ...activity.map((item) => _ActivityRow(item: item)).toList(),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final type = _s(item['type']).toLowerCase();
    final isFound = type == 'found';
    final icon = isFound ? Icons.key_rounded : Icons.location_on_outlined;
    final color = isFound ? const Color(0xFF10B981) : const Color(0xFFEF4444);
    final rawTitle = _s(item['title']).isEmpty
        ? _s(item['category'])
        : _s(item['title']);
    final title = rawTitle.isEmpty ? 'Item' : rawTitle;
    final location = _s(item['publicLocationName']).isEmpty
        ? _s(item['locationLabel'])
        : _s(item['publicLocationName']);
    final timeLabel = _timeAgo(item['createdAt']);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color.withOpacity(0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  location.isEmpty
                      ? (isFound ? 'Found nearby' : 'Lost nearby')
                      : location,
                  style: GoogleFonts.inter(
                    color: const Color(0xFFB6C4DA),
                    fontSize: 12,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            timeLabel,
            style: GoogleFonts.inter(
              color: const Color(0xFF8EA0BB),
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(color: Color(0xFF9FB0C8), fontSize: 12),
        ),
      ],
    );
  }
}

class _LostRow extends StatelessWidget {
  const _LostRow({required this.item, required this.onTap});

  final Map<String, dynamic> item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = _s(item['title']).isEmpty
        ? _s(item['category'])
        : _s(item['title']);
    final location = _s(item['publicLocationName']).isEmpty
        ? _s(item['locationLabel'])
        : _s(item['publicLocationName']);
    final imageUrl = _s(item['imageUrl']);
    final status = _s(item['status']).toLowerCase();

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Ink(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF1A2232),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF3C2E39)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: imageUrl.isNotEmpty
                  ? Image.network(
                      imageUrl,
                      width: 62,
                      height: 62,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          _fallbackThumb(),
                    )
                  : _fallbackThumb(),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title.isEmpty ? 'Lost item' : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Lost ${_timeAgo(item['createdAt'])} at ${location.isEmpty ? 'Campus area' : location}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFFFA9A9),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _StatusPill(status: status),
          ],
        ),
      ),
    );
  }

  Widget _fallbackThumb() {
    return Container(
      width: 62,
      height: 62,
      color: const Color(0xFF2A3347),
      child: const Icon(Icons.inventory_2_outlined, color: Color(0xFF9FB0C8)),
    );
  }
}

class _FoundMiniCard extends StatelessWidget {
  const _FoundMiniCard({required this.item, required this.onTap});

  final Map<String, dynamic> item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = _s(item['title']).isEmpty
        ? _s(item['category'])
        : _s(item['title']);
    final location = _s(item['publicLocationName']).isEmpty
        ? _s(item['locationLabel'])
        : _s(item['publicLocationName']);
    final imageUrl = _s(item['imageUrl']);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Ink(
        width: 200,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF1A2232),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF2D3952)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: imageUrl.isNotEmpty
                  ? Image.network(
                      imageUrl,
                      width: double.infinity,
                      height: 90,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          _fallbackImage(),
                    )
                  : _fallbackImage(),
            ),
            const SizedBox(height: 8),
            Text(
              title.isEmpty ? 'Found item' : title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Found near ${location.isEmpty ? 'Campus area' : location}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFAAC2DF), fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallbackImage() {
    return Container(
      color: const Color(0xFF2A3347),
      height: 90,
      width: double.infinity,
      child: const Icon(
        Icons.image_not_supported_outlined,
        color: Color(0xFF99A6BC),
      ),
    );
  }
}

class _DiscoverySearchField extends StatelessWidget {
  const _DiscoverySearchField({
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      style: const TextStyle(color: Color(0xFFEAF1FF)),
      decoration: InputDecoration(
        hintText: 'Search items, locations...',
        hintStyle: const TextStyle(color: Color(0xFF9DAAC0)),
        filled: true,
        fillColor: const Color(0xFF1A2232),
        prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF9DAAC0)),
        suffixIcon: Container(
          margin: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFF253249),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.grid_view_rounded,
            size: 17,
            color: Color(0xFFAEC0DB),
          ),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: const BorderSide(color: Color(0xFF2F3E57)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: const BorderSide(color: Color(0xFF2F3E57)),
        ),
      ),
    );
  }
}

class _LostCard extends StatelessWidget {
  const _LostCard({required this.item, required this.onTap});

  final Map<String, dynamic> item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = _s(item['title']).isEmpty
        ? _s(item['category'])
        : _s(item['title']);
    final location = _s(item['publicLocationName']).isEmpty
        ? _s(item['locationLabel'])
        : _s(item['publicLocationName']);
    final imageUrl = _s(item['imageUrl']);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Ink(
        width: 210,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF1B2232),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF3C2E39)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x26000000),
              blurRadius: 10,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: imageUrl.isNotEmpty
                  ? Image.network(
                      imageUrl,
                      width: double.infinity,
                      height: 105,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          _fallbackImage(),
                    )
                  : _fallbackImage(),
            ),
            const SizedBox(height: 8),
            Text(
              title.isEmpty ? 'Lost item' : title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Lost ${_timeAgo(item['createdAt'])} at ${location.isEmpty ? 'Campus area' : location}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFFFA9A9),
                fontSize: 12,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallbackImage() {
    return Container(
      color: const Color(0xFF2A3347),
      height: 105,
      width: double.infinity,
      child: const Icon(
        Icons.image_not_supported_outlined,
        color: Color(0xFF99A6BC),
      ),
    );
  }
}

class _FoundRow extends StatelessWidget {
  const _FoundRow({
    required this.item,
    this.matchSummary,
    required this.isOwner,
    required this.canClaim,
    required this.onTap,
    required this.onClaim,
    required this.onOwnerAction,
  });

  final Map<String, dynamic> item;
  final SmartMatchItemSummary? matchSummary;
  final bool isOwner;
  final bool canClaim;
  final VoidCallback onTap;
  final VoidCallback onClaim;
  final ValueChanged<_OwnerAction> onOwnerAction;

  @override
  Widget build(BuildContext context) {
    final title = _s(item['title']).isEmpty
        ? _s(item['category'])
        : _s(item['title']);
    final location = _s(item['publicLocationName']).isEmpty
        ? _s(item['locationLabel'])
        : _s(item['publicLocationName']);
    final imageUrl = _s(item['imageUrl']);
    final status = _s(item['status']).toLowerCase();

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Ink(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF1A2232),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF2D3952)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: imageUrl.isNotEmpty
                  ? Image.network(
                      imageUrl,
                      width: 62,
                      height: 62,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          _fallbackThumb(),
                    )
                  : _fallbackThumb(),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title.isEmpty ? 'Found item' : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Found near ${location.isEmpty ? 'Campus area' : location}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFAAC2DF),
                      fontSize: 12,
                    ),
                  ),
                  if (matchSummary != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${matchSummary!.isStrong ? 'Strong' : 'Potential'} match: ${matchSummary!.bestScore.clamp(0, 100)}%',
                      style: TextStyle(
                        color: matchSummary!.isStrong
                            ? const Color(0xFF8AD9B4)
                            : const Color(0xFF73B3FF),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (isOwner)
              PopupMenuButton<_OwnerAction>(
                onSelected: onOwnerAction,
                icon: const Icon(
                  Icons.more_horiz_rounded,
                  color: Color(0xFFC8D5E8),
                ),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: _OwnerAction.edit, child: Text('Edit')),
                  PopupMenuItem(
                    value: _OwnerAction.recovered,
                    child: Text('Mark as Recovered'),
                  ),
                  PopupMenuItem(
                    value: _OwnerAction.delete,
                    child: Text('Delete'),
                  ),
                ],
              )
            else if (canClaim)
              FilledButton(
                onPressed: onClaim,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF4361EE),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('Claim'),
              )
            else
              _StatusPill(status: status),
          ],
        ),
      ),
    );
  }

  Widget _fallbackThumb() {
    return Container(
      width: 62,
      height: 62,
      color: const Color(0xFF2A3347),
      child: const Icon(Icons.inventory_2_outlined, color: Color(0xFF9FB0C8)),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final label = switch (status) {
      'pending' => 'Pending',
      'approved' => 'Approved',
      'available' => 'Available',
      'claimed' => 'Claimed',
      'returned' => 'Returned',
      'recovered' => 'Recovered',
      'resolved' => 'Recovered',
      _ => 'View',
    };
    final color = switch (status) {
      'pending' => const Color(0xFFFFB85A),
      'approved' => const Color(0xFF62D39A),
      'available' => const Color(0xFF8CB0FF),
      'claimed' => const Color(0xFF8CB0FF),
      'returned' => const Color(0xFF74DAA2),
      'recovered' => const Color(0xFF74DAA2),
      'resolved' => const Color(0xFF74DAA2),
      _ => const Color(0xFF96A8C2),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: color.withValues(alpha: 0.16),
        border: Border.all(color: color.withValues(alpha: 0.7)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _MainNavBar extends StatelessWidget {
  const _MainNavBar({
    required this.selectedIndex,
    required this.onSelect,
    required this.onOpenReport,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final void Function({ItemType initialType}) onOpenReport;

  @override
  Widget build(BuildContext context) {
    Widget navItem({
      required IconData icon,
      required String label,
      required int index,
    }) {
      final selected = selectedIndex == index;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onSelect(index),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 20,
                color: selected
                    ? const Color(0xFF4361EE)
                    : const Color(0xFFA8B5CB),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  color: selected
                      ? const Color(0xFF4361EE)
                      : const Color(0xFFA8B5CB),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: SizedBox(
        height: 82,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                height: 60,
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF2F7),
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x3A000000),
                      blurRadius: 14,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    navItem(icon: Icons.home_rounded, label: 'Home', index: 0),
                    navItem(
                      icon: Icons.local_activity_outlined,
                      label: 'Activity',
                      index: 1,
                    ),
                    const SizedBox(width: 58),
                    navItem(
                      icon: Icons.chat_bubble_outline_rounded,
                      label: 'Chats',
                      index: 2,
                    ),
                    navItem(
                      icon: Icons.person_outline_rounded,
                      label: 'Profile',
                      index: 3,
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              bottom: 4,
              child: GestureDetector(
                onTap: () => onOpenReport(initialType: ItemType.lost),
                child: Container(
                  width: 66,
                  height: 66,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFF60A5FF), Color(0xFF4361EE)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    border: Border.all(
                      color: const Color(0xFF8BD6FF),
                      width: 3,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x664361EE),
                        blurRadius: 20,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.add_rounded,
                    color: Colors.white,
                    size: 34,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _OwnerAction { edit, delete, recovered }

String _displayName(
  Map<String, dynamic>? profile,
  String? authName,
  String? email,
) {
  final fromProfile = _s(profile?['name']);
  if (fromProfile.isNotEmpty) return fromProfile;
  if ((authName ?? '').trim().isNotEmpty) return authName!.trim();
  final fromMail = _s(email).split('@').first;
  return fromMail.isEmpty ? 'User' : fromMail;
}

List<Map<String, dynamic>> _filterItems(
  List<Map<String, dynamic>> items,
  String selectedFilter,
  String query,
) {
  return items.where((item) {
      final status = _s(item['status']).toLowerCase();
      if (status == 'deleted') return false;

      final category = _s(item['category']).toLowerCase();
      final title =
          (_s(item['title']).isEmpty ? _s(item['category']) : _s(item['title']))
              .toLowerCase();
      final location =
          (_s(item['publicLocationName']) + _s(item['locationLabel']))
              .toLowerCase();
      final description = _s(item['description']).toLowerCase();

      final filterMatches = switch (selectedFilter) {
        'All' => true,
        'Electronics' =>
          category.contains('phone') ||
              category.contains('electronic') ||
              title.contains('iphone'),
        'IDs & Wallets' =>
          category.contains('wallet') ||
              title.contains('wallet') ||
              title.contains('id'),
        'Keys' => category.contains('key') || title.contains('key'),
        'Bags' =>
          category.contains('bag') ||
              category.contains('backpack') ||
              title.contains('bag'),
        _ => true,
      };
      if (!filterMatches) return false;

      if (query.isEmpty) return true;
      return title.contains(query) ||
          category.contains(query) ||
          location.contains(query) ||
          description.contains(query);
    }).toList()
    ..sort((a, b) => _dt(b['createdAt']).compareTo(_dt(a['createdAt'])));
}

bool _canClaim(Map<String, dynamic> item, String? currentUid) {
  final type = _s(item['type']).toLowerCase();
  final status = _s(item['status']).toLowerCase();
  final ownerId = _itemOwnerId(item);
  final blockedStatuses = <String>{
    'claimed',
    'approved',
    'returned',
    'recovered',
    'resolved',
    'deleted',
  };
  return type == 'found' &&
      !blockedStatuses.contains(status) &&
      ownerId.isNotEmpty &&
      ownerId != (currentUid ?? '');
}

String _itemOwnerId(Map<String, dynamic> item) {
  final reporterId = _s(item['reporterId']);
  if (reporterId.isNotEmpty) return reporterId;
  return _s(item['userId']);
}

DateTime _dt(dynamic value) {
  if (value == null) return DateTime.fromMillisecondsSinceEpoch(0);
  if (value.runtimeType.toString() == 'Timestamp') {
    return value.toDate() as DateTime;
  }
  if (value is DateTime) return value;
  if (value is String) {
    return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
  }
  return DateTime.fromMillisecondsSinceEpoch(0);
}

String _timeAgo(dynamic createdAt) {
  final time = _dt(createdAt);
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}

String _s(dynamic value) => (value ?? '').toString().trim();
