import 'sync_status.dart';

/// A record of a change that needs to be synced.
class SyncRecord {
  /// Unique identifier for this sync record.
  final String id;

  /// Collection/table name.
  final String collection;

  /// Item ID being synced.
  final String itemId;

  /// Type of change (create, update, delete).
  final ChangeType changeType;

  /// The data payload.
  final Map<String, dynamic> data;

  /// Current sync status.
  final SyncStatus status;

  /// Priority level.
  final SyncPriority priority;

  /// When this record was created.
  final DateTime createdAt;

  /// When this record was last updated.
  final DateTime updatedAt;

  /// Number of sync attempts.
  final int attempts;

  /// Last error message (if any).
  final String? error;

  /// Server version/timestamp (for conflict detection).
  final String? serverVersion;

  const SyncRecord({
    required this.id,
    required this.collection,
    required this.itemId,
    required this.changeType,
    required this.data,
    required this.status,
    this.priority = SyncPriority.normal,
    required this.createdAt,
    required this.updatedAt,
    this.attempts = 0,
    this.error,
    this.serverVersion,
  });

  /// Create a copy with modified fields.
  SyncRecord copyWith({
    String? id,
    String? collection,
    String? itemId,
    ChangeType? changeType,
    Map<String, dynamic>? data,
    SyncStatus? status,
    SyncPriority? priority,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? attempts,
    String? error,
    String? serverVersion,
  }) {
    return SyncRecord(
      id: id ?? this.id,
      collection: collection ?? this.collection,
      itemId: itemId ?? this.itemId,
      changeType: changeType ?? this.changeType,
      data: data ?? this.data,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      attempts: attempts ?? this.attempts,
      error: error ?? this.error,
      serverVersion: serverVersion ?? this.serverVersion,
    );
  }

  /// Convert to JSON.
  Map<String, dynamic> toJson() => {
        'id': id,
        'collection': collection,
        'itemId': itemId,
        'changeType': changeType.name,
        'data': data,
        'status': status.name,
        'priority': priority.name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'attempts': attempts,
        'error': error,
        'serverVersion': serverVersion,
      };

  /// Create from JSON.
  factory SyncRecord.fromJson(Map<String, dynamic> json) {
    return SyncRecord(
      id: json['id'] as String,
      collection: json['collection'] as String,
      itemId: json['itemId'] as String,
      changeType: ChangeType.values.firstWhere(
        (e) => e.name == json['changeType'],
      ),
      data: Map<String, dynamic>.from(json['data'] as Map),
      status: SyncStatus.values.firstWhere(
        (e) => e.name == json['status'],
      ),
      priority: SyncPriority.values.firstWhere(
        (e) => e.name == json['priority'],
        orElse: () => SyncPriority.normal,
      ),
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      attempts: json['attempts'] as int? ?? 0,
      error: json['error'] as String?,
      serverVersion: json['serverVersion'] as String?,
    );
  }
}
