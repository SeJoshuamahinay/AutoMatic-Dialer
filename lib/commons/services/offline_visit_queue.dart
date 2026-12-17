import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'api_client.dart';
import 'shared_prefs_storage_service.dart';

enum QueuedVisitStatus { pending, failed, synced }

enum SubmitOutcome { synced, queued, rejected }

class SubmitResult {
  final SubmitOutcome outcome;
  final String? message;
  const SubmitResult(this.outcome, [this.message]);
}

/// A visitation submission kept on the device until Symphony has accepted it.
class QueuedVisit {
  final String id;
  final String endpoint;
  final bool isRequestFindings;
  /// 'visit' (multipart form with a photo) or 'drive' (small JSON call: start, change address, arrive).
  final String kind;
  /// JSON body for a 'drive' item.
  final Map<String, dynamic>? jsonBody;
  /// A drive item that must reach Symphony after this one (arrive after start).
  final String? parentId;
  final Map<String, String> fields;
  final String? attachmentPath;
  final String title;
  final String subtitle;
  final DateTime createdAt;
  QueuedVisitStatus status;
  String? error;
  int attempts;
  DateTime? syncedAt;
  /// The server's `data` from the last successful drive call (not saved to disk).
  Map<String, dynamic>? result;

  QueuedVisit({
    required this.id,
    required this.endpoint,
    required this.isRequestFindings,
    this.kind = 'visit',
    this.jsonBody,
    this.parentId,
    required this.fields,
    required this.attachmentPath,
    required this.title,
    required this.subtitle,
    required this.createdAt,
    this.status = QueuedVisitStatus.pending,
    this.error,
    this.attempts = 0,
    this.syncedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'endpoint': endpoint,
        'is_request_findings': isRequestFindings,
        'kind': kind,
        'json_body': jsonBody,
        'parent_id': parentId,
        'fields': fields,
        'attachment_path': attachmentPath,
        'title': title,
        'subtitle': subtitle,
        'created_at': createdAt.toIso8601String(),
        'status': status.name,
        'error': error,
        'attempts': attempts,
        'synced_at': syncedAt?.toIso8601String(),
      };

  factory QueuedVisit.fromJson(Map<String, dynamic> j) => QueuedVisit(
        id: j['id'] as String,
        endpoint: j['endpoint'] as String,
        isRequestFindings: j['is_request_findings'] == true,
        kind: (j['kind'] ?? 'visit') as String,
        jsonBody: j['json_body'] == null ? null : Map<String, dynamic>.from(j['json_body'] as Map),
        parentId: j['parent_id'] as String?,
        fields: Map<String, String>.from(j['fields'] as Map),
        attachmentPath: j['attachment_path'] as String?,
        title: (j['title'] ?? '') as String,
        subtitle: (j['subtitle'] ?? '') as String,
        createdAt: DateTime.parse(j['created_at'] as String),
        status: QueuedVisitStatus.values.firstWhere(
          (s) => s.name == j['status'],
          orElse: () => QueuedVisitStatus.pending,
        ),
        error: j['error'] as String?,
        attempts: (j['attempts'] ?? 0) as int,
        syncedAt: j['synced_at'] == null ? null : DateTime.parse(j['synced_at'] as String),
      );
}

/// Visitation case logs and request findings are written here first, then uploaded.
/// A slow or missing connection leaves them "not synced" on the device instead of losing
/// the form; they upload on reconnect, on app start, or from the Sync button.
class OfflineVisitQueue extends ChangeNotifier {
  OfflineVisitQueue._();
  static final OfflineVisitQueue instance = OfflineVisitQueue._();

  static const _keepSyncedFor = Duration(days: 7);

  final List<QueuedVisit> _items = [];
  Directory? _dir;
  bool _syncing = false;
  bool get isSyncing => _syncing;
  Timer? _retryTimer;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  /// Newest first.
  List<QueuedVisit> get items => List.unmodifiable(_items);
  int get unsyncedCount => _items.where((i) => i.status != QueuedVisitStatus.synced).length;

  Future<void> init() async {
    final docs = await getApplicationDocumentsDirectory();
    _dir = await Directory('${docs.path}/visit_queue').create(recursive: true);
    await _load();
    await _prune();
    _connectivitySub ??= Connectivity().onConnectivityChanged.listen((results) {
      if (results.any((r) => r != ConnectivityResult.none)) unawaited(sync());
    });
    _retryTimer ??= Timer.periodic(const Duration(minutes: 2), (_) {
      if (unsyncedCount > 0) unawaited(sync());
    });
    unawaited(sync());
  }

  File get _file => File('${_dir!.path}/queue.json');

  Future<void> _load() async {
    _items.clear();
    if (!await _file.exists()) return;
    try {
      final list = jsonDecode(await _file.readAsString()) as List<dynamic>;
      _items.addAll(list.map((e) => QueuedVisit.fromJson(e as Map<String, dynamic>)));
      _items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } catch (e) {
      debugPrint('OfflineVisitQueue: unreadable queue file, starting empty ($e)');
    }
  }

  Future<void> _save() async {
    await _file.writeAsString(jsonEncode(_items.map((i) => i.toJson()).toList()));
    notifyListeners();
  }

  Future<void> _prune() async {
    final cutoff = DateTime.now().subtract(_keepSyncedFor);
    final old = _items.where((i) => i.status == QueuedVisitStatus.synced && (i.syncedAt ?? i.createdAt).isBefore(cutoff)).toList();
    for (final i in old) {
      _items.remove(i);
    }
    if (old.isNotEmpty) await _save();
  }

  /// Saves the submission on the device, then tries to upload it right away.
  /// [fields] must not contain `client_uuid`; it is added for the plain visit log so a retry
  /// of something the server already saved is not duplicated.
  Future<SubmitResult> submit({
    required String endpoint,
    required bool isRequestFindings,
    required Map<String, String> fields,
    required String attachmentSourcePath,
    required String title,
    required String subtitle,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final id = const Uuid().v4();
    final ext = attachmentSourcePath.contains('.') ? attachmentSourcePath.substring(attachmentSourcePath.lastIndexOf('.')) : '';
    final kept = await File(attachmentSourcePath).copy('${_dir!.path}/$id$ext');

    final item = QueuedVisit(
      id: id,
      endpoint: endpoint,
      isRequestFindings: isRequestFindings,
      fields: {...fields, if (!isRequestFindings) 'client_uuid': id},
      attachmentPath: kept.path,
      title: title,
      subtitle: subtitle,
      createdAt: DateTime.now(),
    );
    _items.insert(0, item);
    await _save();

    await _upload(item, timeout);
    if (item.status == QueuedVisitStatus.synced) return const SubmitResult(SubmitOutcome.synced);
    if (item.status == QueuedVisitStatus.failed) {
      // Rejected by the server (validation): let the person fix the form instead of parking it.
      final message = item.error;
      await discard(item.id);
      return SubmitResult(SubmitOutcome.rejected, message);
    }
    return const SubmitResult(SubmitOutcome.queued);
  }

  /// Saves a drive step (start, change address, arrive) on the device, then tries to send it now.
  /// Returns the item: `synced`, `pending` (no connection, it will send later) or `failed` (rejected;
  /// it is removed from the queue and `error` holds the reason).
  Future<QueuedVisit> enqueueJson({
    required String endpoint,
    required Map<String, dynamic> body,
    required String title,
    required String subtitle,
    String? id,
    String? parentId,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final item = QueuedVisit(
      id: id ?? const Uuid().v4(),
      endpoint: endpoint,
      isRequestFindings: false,
      kind: 'drive',
      jsonBody: body,
      parentId: parentId,
      fields: const {},
      attachmentPath: null,
      title: title,
      subtitle: subtitle,
      createdAt: DateTime.now(),
    );
    _items.insert(0, item);
    await _save();

    // A step whose earlier step has not reached Symphony yet cannot be sent: it waits in the queue.
    final parent = parentId == null ? null : _items.where((i) => i.id == parentId).firstOrNull;
    if (parent == null || parent.status == QueuedVisitStatus.synced) {
      await _upload(item, timeout);
    } else {
      item.error = 'Waiting for the drive start to sync.';
      await _save();
    }
    if (item.status == QueuedVisitStatus.failed) await discard(item.id);
    return item;
  }

  // ── Server history ─────────────────────────────────────────────────────────

  List<Map<String, dynamic>> serverVisits = const [];
  List<Map<String, dynamic>> serverDrives = const [];
  bool historyLoading = false;
  String? historyError;

  /// Pulls the collector's own visit logs and drives (last 30 days) from Symphony, so history shows
  /// even on a new phone or after a reinstall.
  Future<void> refreshHistory() async {
    if (historyLoading) return;
    historyLoading = true;
    historyError = null;
    notifyListeners();
    try {
      final userId = (await SharedPrefsStorageService.getUserSession())?.userId;
      if (userId == null) throw Exception('No user session.');
      Future<List<Map<String, dynamic>>> get(String path) async {
        final r = await ApiClient.get('$path?user_id=$userId&days=30');
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        return ((jsonDecode(r.body) as Map<String, dynamic>)['data'] as List<dynamic>)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }

      serverVisits = await get('/api/lenderly/dialer/visit-history');
      serverDrives = await get('/api/lenderly/dialer/drives/history');
    } catch (e) {
      historyError = 'Could not load history from the server.';
    } finally {
      historyLoading = false;
      notifyListeners();
    }
  }

  /// Uploads everything not yet synced, oldest first. Safe to call often.
  Future<void> sync() async {
    if (_syncing || _dir == null) return;
    _syncing = true;
    notifyListeners();
    try {
      final todo = _items.where((i) => i.status != QueuedVisitStatus.synced).toList().reversed;
      for (final item in todo) {
        final parent = item.parentId == null ? null : _items.where((i) => i.id == item.parentId).firstOrNull;
        if (parent != null && parent.status == QueuedVisitStatus.failed) {
          item.status = QueuedVisitStatus.failed;
          item.error = 'The drive start was rejected, so this step cannot be sent.';
          await _save();
          continue;
        }
        if (parent != null && parent.status != QueuedVisitStatus.synced) continue;
        await _upload(item, const Duration(seconds: 60));
        // Offline: stop here, the rest would time out the same way.
        if (item.status == QueuedVisitStatus.pending && item.error != null) break;
      }
      await _prune();
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  Future<void> retry(String id) async {
    final item = _items.where((i) => i.id == id).firstOrNull;
    if (item == null) return;
    item.status = QueuedVisitStatus.pending;
    item.error = null;
    await _upload(item, const Duration(seconds: 60));
  }

  Future<void> discard(String id) async {
    final item = _items.where((i) => i.id == id).firstOrNull;
    if (item == null) return;
    _items.remove(item);
    await _deleteAttachment(item);
    await _save();
  }

  Future<void> _deleteAttachment(QueuedVisit item) async {
    final path = item.attachmentPath;
    if (path == null) return;
    final f = File(path);
    if (await f.exists()) await f.delete();
  }

  Future<void> _upload(QueuedVisit item, Duration timeout) async {
    item.attempts++;
    try {
      final path = item.attachmentPath;
      final response = item.kind == 'drive'
          ? await ApiClient.post(item.endpoint, body: item.jsonBody, timeout: timeout)
          : await ApiClient.postMultipart(
              item.endpoint,
              fields: item.fields,
              files: [if (path != null && await File(path).exists()) await http.MultipartFile.fromPath('attachment', path)],
              timeout: timeout,
            );

      final code = response.statusCode;
      if (code == 200 || code == 201) {
        if (item.kind == 'drive') {
          try {
            item.result = Map<String, dynamic>.from((jsonDecode(response.body) as Map<String, dynamic>)['data'] as Map);
          } catch (_) {}
        }
        item.status = QueuedVisitStatus.synced;
        item.error = null;
        item.syncedAt = DateTime.now();
        await _deleteAttachment(item);
      } else if ((item.isRequestFindings || item.kind == 'drive') && code == 422 && response.body.toLowerCase().contains('already')) {
        // An earlier attempt got through but its answer was lost.
        item.status = QueuedVisitStatus.synced;
        item.error = null;
        item.syncedAt = DateTime.now();
        await _deleteAttachment(item);
      } else if (code >= 500 || code == 408 || code == 429) {
        item.status = QueuedVisitStatus.pending;
        item.error = 'Server busy (HTTP $code). Will retry.';
      } else {
        item.status = QueuedVisitStatus.failed;
        item.error = _message(response.body, 'Rejected by server (HTTP $code).');
      }
    } catch (e) {
      // Timeout, no connection, expired session, outdated app: keep it, try again later.
      item.status = QueuedVisitStatus.pending;
      item.error = e is TimeoutException ? 'Connection too slow. Will retry.' : 'No connection. Will retry.';
    }
    await _save();
  }

  static String _message(String raw, String fallback) {
    try {
      final body = jsonDecode(raw) as Map<String, dynamic>;
      final errors = body['errors'];
      if (errors is Map && errors.isNotEmpty) {
        final first = errors.values.first;
        if (first is List && first.isNotEmpty) return first.first.toString();
      }
      final msg = body['message']?.toString();
      if (msg != null && msg.trim().isNotEmpty) return msg;
    } catch (_) {}
    return fallback;
  }
}
