import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/lease_contracts/providers/lease_contracts_provider.dart';

class SearchOverlay extends ConsumerStatefulWidget {
  const SearchOverlay({super.key});

  @override
  ConsumerState<SearchOverlay> createState() => _SearchOverlayState();
}

class _SearchOverlayState extends ConsumerState<SearchOverlay> {
  final TextEditingController _queryController = TextEditingController();

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _queryController.text.toLowerCase();
    final allLeases = ref.watch(leaseContractsProvider);

    final results = query.isEmpty
        ? []
        : allLeases.where((l) {
            return l.title.toLowerCase().contains(query) ||
                l.contractReference.toLowerCase().contains(query);
          }).toList();

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 600,
        height: 400,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          children: [
            // Search Input
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
              ),
              child: Row(
                children: [
                  const Icon(Icons.search, color: Color(0xFF94A3B8), size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _queryController,
                      autofocus: true,
                      onChanged: (val) => setState(() {}),
                      decoration: const InputDecoration(
                        hintText: 'Search leases by title or reference...',
                        border: InputBorder.none,
                        isDense: true,
                        hintStyle: TextStyle(color: Color(0xFF94A3B8)),
                      ),
                      style: const TextStyle(
                        fontSize: 18,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  if (query.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.close, color: Color(0xFF94A3B8)),
                      onPressed: () {
                        _queryController.clear();
                        setState(() {});
                      },
                    ),
                ],
              ),
            ),

            // Results
            Expanded(
              child: query.isEmpty
                  ? _buildEmptyState('Start typing to search...')
                  : results.isEmpty
                  ? _buildEmptyState('No leases found matching "$query"')
                  : ListView.builder(
                      itemCount: results.length,
                      itemBuilder: (context, index) {
                        final lease = results[index];
                        return ListTile(
                          hoverColor: const Color(0xFFF8FAFC),
                          leading: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEEF2FF),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.description_outlined,
                              color: Color(0xFF4F46E5),
                              size: 20,
                            ),
                          ),
                          title: Text(
                            lease.title,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                          subtitle: Text(
                            lease.contractReference.isNotEmpty
                                ? lease.contractReference
                                : 'No Reference',
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 12,
                            ),
                          ),
                          trailing: const Icon(
                            Icons.arrow_forward_ios,
                            size: 14,
                            color: Color(0xFFCBD5E1),
                          ),
                          onTap: () {
                            Navigator.of(context).pop();
                            // We are going to the contracts page.
                            // We could ideally pass the lease ID to view it, but the contracts page
                            // would need a way to grab it. For now we navigate to /contracts.
                            context.go('/contracts');
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(String message) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.search_off_rounded,
            size: 48,
            color: Color(0xFFE2E8F0),
          ),
          const SizedBox(height: 16),
          Text(
            message,
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 15),
          ),
        ],
      ),
    );
  }
}
