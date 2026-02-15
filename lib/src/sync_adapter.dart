import 'sync_record.dart';
import 'sync_status.dart';

/// Request to sync changes to backend.
class SyncRequest {
  /// Changes to sync.
  final List<SyncRecord> changes;

  /// Last known sync timestamp (for delta sync).
  final DateTime? lastSyncTime;

  /// Client identifier.
  final String? clientId;

  const SyncRequest({
    required this.changes,
    this.lastSyncTime,
    this.clientId,
  });

  Map<String, dynamic> toJson() => {
        'changes': changes.map((c) => c.toJson()).toList(),
        'lastSyncTime': lastSyncTime?.toIso8601String(),
        'clientId': clientId,
      };
}

/// Response from backend sync.
class SyncResponse {
  /// Successfully synced items with their server versions.
  final Map<String, String> syncedItems;

  /// Items that had conflicts.
  final Map<String, Map<String, dynamic>> conflicts;

  /// Items that failed to sync with error messages.
  final Map<String, String> errors;

  /// New server timestamp for delta sync.
  final DateTime serverTime;

  /// Changes from server that client needs to apply.
  final List<Map<String, dynamic>> serverChanges;

  const SyncResponse({
    required this.syncedItems,
    required this.conflicts,
    required this.errors,
    required this.serverTime,
    this.serverChanges = const [],
  });

  factory SyncResponse.fromJson(Map<String, dynamic> json) {
    return SyncResponse(
      syncedItems: Map<String, String>.from(
        json['syncedItems'] as Map? ?? {},
      ),
      conflicts: (json['conflicts'] as Map? ?? {}).map(
        (key, value) => MapEntry(
          key as String,
          Map<String, dynamic>.from(value as Map),
        ),
      ),
      errors: Map<String, String>.from(json['errors'] as Map? ?? {}),
      serverTime: DateTime.parse(json['serverTime'] as String),
      serverChanges: (json['serverChanges'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'syncedItems': syncedItems,
        'conflicts': conflicts,
        'errors': errors,
        'serverTime': serverTime.toIso8601String(),
        'serverChanges': serverChanges,
      };
}

/// Abstract adapter for syncing with backend.
///
/// Implement this class to connect SyncEngine to your backend.
///
/// Example:
/// ```dart
/// class MyAdapter extends SyncAdapter {
///   final String apiUrl;
///
///   MyAdapter(this.apiUrl);
///
///   @override
///   Future<SyncResponse> sync(SyncRequest request) async {
///     final response = await http.post(
///       Uri.parse('$apiUrl/sync'),
///       body: jsonEncode(request.toJson()),
///     );
///     return SyncResponse.fromJson(jsonDecode(response.body));
///   }
///
///   @override
///   Future<bool> checkConnection() async {
///     try {
///       final response = await http.get(Uri.parse('$apiUrl/health'));
///       return response.statusCode == 200;
///     } catch (e) {
///       return false;
///     }
///   }
/// }
/// ```
abstract class SyncAdapter {
  /// Sync changes with the backend.
  Future<SyncResponse> sync(SyncRequest request);

  /// Check if backend is reachable.
  Future<bool> checkConnection();

  /// Optional: Fetch specific item from server.
  Future<Map<String, dynamic>?> fetchItem(
    String collection,
    String itemId,
  ) async {
    return null;
  }

  /// Optional: Fetch all items from a collection.
  Future<List<Map<String, dynamic>>> fetchCollection(
    String collection, {
    DateTime? since,
  }) async {
    return [];
  }
}
