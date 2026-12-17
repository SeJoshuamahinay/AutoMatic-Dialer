import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lenderly_dialer/commons/services/offline_visit_queue.dart';

/// AppBar button: opens the sync panel; the badge counts submissions not yet on Symphony.
class VisitSyncButton extends StatelessWidget {
  const VisitSyncButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: OfflineVisitQueue.instance,
      builder: (context, _) {
        final n = OfflineVisitQueue.instance.unsyncedCount;
        return IconButton(
          tooltip: 'Visit logs and drives',
          onPressed: () => showVisitSyncPanel(context),
          icon: Badge(
            isLabelVisible: n > 0,
            label: Text('$n'),
            child: Icon(n > 0 ? Icons.cloud_off_outlined : Icons.cloud_done_outlined),
          ),
        );
      },
    );
  }
}

/// Slides in from the right edge over the current screen.
Future<void> showVisitSyncPanel(BuildContext context) {
  OfflineVisitQueue.instance.sync().whenComplete(OfflineVisitQueue.instance.refreshHistory);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black45,
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, __, ___) => Align(
      alignment: Alignment.centerRight,
      child: Material(
        elevation: 8,
        child: SizedBox(
          width: MediaQuery.of(context).size.width * 0.88,
          height: double.infinity,
          child: const _VisitSyncPanel(),
        ),
      ),
    ),
    transitionBuilder: (_, anim, __, child) => SlideTransition(
      position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
      child: child,
    ),
  );
}

class _VisitSyncPanel extends StatelessWidget {
  const _VisitSyncPanel();

  static const _accent = Color(0xFF0F3D3E);
  static final _fmt = DateFormat('MMM d, h:mm a');

  @override
  Widget build(BuildContext context) {
    final queue = OfflineVisitQueue.instance;
    return SafeArea(
      child: ListenableBuilder(
        listenable: queue,
        builder: (context, _) {
          final unsynced = queue.unsyncedCount;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: _accent,
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Visit logs', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
                          Text(
                            unsynced == 0 ? 'All synced' : '$unsynced not synced',
                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      color: Colors.white,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _accent),
                  onPressed: queue.isSyncing || queue.historyLoading
                      ? null
                      : () => queue.sync().whenComplete(queue.refreshHistory),
                  icon: queue.isSyncing || queue.historyLoading
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.sync),
                  label: Text(queue.isSyncing || queue.historyLoading ? 'Syncing…' : 'Sync now'),
                ),
              ),
              if (queue.historyError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(queue.historyError!, style: TextStyle(color: Colors.orange.shade800, fontSize: 12)),
                ),
              Expanded(
                child: DefaultTabController(
                  length: 2,
                  child: Column(
                    children: [
                      const TabBar(
                        labelColor: _accent,
                        indicatorColor: _accent,
                        tabs: [Tab(text: 'Visit logs'), Tab(text: 'Drives')],
                      ),
                      Expanded(
                        child: TabBarView(children: [
                          _list(context, queue, drives: false),
                          _list(context, queue, drives: true),
                        ]),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Phone-side items first (not synced on top), then what Symphony has for the last 30 days.
  Widget _list(BuildContext context, OfflineVisitQueue queue, {required bool drives}) {
    final local = queue.items.where((i) => (i.kind == 'drive') == drives).toList();
    final server = drives ? queue.serverDrives : queue.serverVisits;
    // Symphony's copy wins once it has the item; keep a local synced one only until history loads it.
    final serverIds = server.map((r) => r['client_uuid']).whereType<String>().toSet();
    String? uuidOf(QueuedVisit i) => drives ? i.id : i.fields['client_uuid'];
    final shownLocal = local.where((i) => i.status != QueuedVisitStatus.synced || !serverIds.contains(uuidOf(i))).toList();

    if (shownLocal.isEmpty && server.isEmpty) {
      return Center(
        child: Text(
          queue.historyLoading ? 'Loading…' : (drives ? 'No drives yet.' : 'No visit logs yet.'),
          style: const TextStyle(color: Colors.black54),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      children: [
        for (final i in shownLocal) ...[_tile(context, queue, i), const SizedBox(height: 8)],
        for (final r in server) ...[drives ? _driveTile(r) : _visitTile(r), const SizedBox(height: 8)],
      ],
    );
  }

  Widget _shell(Color color, String label, List<Widget> body) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: body.first),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
              child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ]),
          ...body.skip(1),
        ]),
      );

  String _when(Object? v) {
    final d = v == null ? null : DateTime.tryParse(v.toString());
    return d == null ? '—' : _fmt.format(d);
  }

  Widget _visitTile(Map<String, dynamic> r) {
    final approved = r['approved'];
    return _shell(Colors.green.shade700, 'Synced', [
      Text((r['borrower'] ?? 'Visit') as String, style: const TextStyle(fontWeight: FontWeight.w600)),
      Text('${r['visitation_type'] ?? ''} · ${_when(r['visited_at'])}', style: const TextStyle(color: Colors.black54, fontSize: 12)),
      if (approved != null || r['fraud_flag'] == true)
        Text(
          [if (approved != null) (approved == true ? 'Approved' : 'Declined'), if (r['fraud_flag'] == true) 'Fraud flag', if (r['primary_reason'] != null) r['primary_reason']].join(' · '),
          style: const TextStyle(color: Colors.black54, fontSize: 12),
        ),
    ]);
  }

  Widget _driveTile(Map<String, dynamic> r) {
    final status = (r['status'] ?? '') as String;
    final pay = (r['gas_cost'] as num?)?.toStringAsFixed(2);
    final held = r['review_status'] == 'held';
    return _shell(held ? Colors.red.shade700 : Colors.green.shade700, held ? 'On hold' : 'Synced', [
      Text((r['borrower'] ?? r['destination'] ?? 'Drive') as String, style: const TextStyle(fontWeight: FontWeight.w600)),
      Text(
        '${status.isEmpty ? '' : '${status[0].toUpperCase()}${status.substring(1)} · '}${r['distance_km'] ?? '—'} km${pay == null ? '' : ' · ₱$pay'}',
        style: const TextStyle(color: Colors.black54, fontSize: 12),
      ),
      Text(
        'Started ${_when(r['started_at'])}${r['arrived_at'] != null ? ' · arrived ${_when(r['arrived_at'])}' : ''}${(r['address_changes'] ?? 0) > 0 ? ' · address changed ×${r['address_changes']}' : ''}',
        style: const TextStyle(color: Colors.black45, fontSize: 12),
      ),
    ]);
  }

  Widget _tile(BuildContext context, OfflineVisitQueue queue, QueuedVisit v) {
    final (label, color) = switch (v.status) {
      QueuedVisitStatus.synced => ('Synced', Colors.green.shade700),
      QueuedVisitStatus.failed => ('Needs attention', Colors.red.shade700),
      QueuedVisitStatus.pending => ('Not synced', Colors.orange.shade800),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(v.title, style: const TextStyle(fontWeight: FontWeight.w600))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          if (v.subtitle.isNotEmpty) Text(v.subtitle, style: const TextStyle(color: Colors.black54, fontSize: 12)),
          const SizedBox(height: 4),
          Text(
            v.status == QueuedVisitStatus.synced && v.syncedAt != null
                ? 'Saved ${_fmt.format(v.createdAt)} · synced ${_fmt.format(v.syncedAt!)}'
                : 'Saved ${_fmt.format(v.createdAt)}${v.attempts > 0 ? ' · ${v.attempts} attempt(s)' : ''}',
            style: const TextStyle(color: Colors.black45, fontSize: 12),
          ),
          if (v.error != null && v.status != QueuedVisitStatus.synced)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(v.error!, style: TextStyle(color: color, fontSize: 12)),
            ),
          if (v.status != QueuedVisitStatus.synced)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (v.status == QueuedVisitStatus.failed)
                  TextButton(onPressed: () => _confirmDiscard(context, queue, v), child: const Text('Discard')),
                TextButton(onPressed: queue.isSyncing ? null : () => queue.retry(v.id), child: const Text('Retry')),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _confirmDiscard(BuildContext context, OfflineVisitQueue queue, QueuedVisit v) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Discard this visit log?'),
        content: const Text('It was rejected by the server and will be deleted from this device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Discard')),
        ],
      ),
    );
    if (ok == true) await queue.discard(v.id);
  }
}
