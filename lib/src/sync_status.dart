/// Status of a sync operation.
enum SyncStatus {
  /// Item is pending sync.
  pending,

  /// Item is currently syncing.
  syncing,

  /// Item successfully synced.
  synced,

  /// Sync failed (will retry).
  failed,

  /// Conflict detected during sync.
  conflict,
}

/// Priority level for sync operations.
enum SyncPriority {
  /// Low priority - sync when possible.
  low,

  /// Normal priority.
  normal,

  /// High priority - sync ASAP.
  high,

  /// Critical - sync immediately.
  critical,
}

/// Type of change operation.
enum ChangeType {
  /// New item created.
  create,

  /// Existing item updated.
  update,

  /// Item deleted.
  delete,
}

/// Statistics about sync operations.
class SyncStats {
  /// Total items pending sync.
  final int pendingCount;

  /// Total items synced successfully.
  final int syncedCount;

  /// Total items with errors.
  final int errorCount;

  /// Total items with conflicts.
  final int conflictCount;

  /// Last successful sync timestamp.
  final DateTime? lastSyncTime;

  /// Whether sync is currently active.
  final bool isSyncing;

  const SyncStats({
    required this.pendingCount,
    required this.syncedCount,
    required this.errorCount,
    required this.conflictCount,
    this.lastSyncTime,
    required this.isSyncing,
  });

  /// Create empty stats.
  const SyncStats.empty()
      : pendingCount = 0,
        syncedCount = 0,
        errorCount = 0,
        conflictCount = 0,
        lastSyncTime = null,
        isSyncing = false;

  /// Create a copy with modified fields.
  SyncStats copyWith({
    int? pendingCount,
    int? syncedCount,
    int? errorCount,
    int? conflictCount,
    DateTime? lastSyncTime,
    bool? isSyncing,
  }) {
    return SyncStats(
      pendingCount: pendingCount ?? this.pendingCount,
      syncedCount: syncedCount ?? this.syncedCount,
      errorCount: errorCount ?? this.errorCount,
      conflictCount: conflictCount ?? this.conflictCount,
      lastSyncTime: lastSyncTime ?? this.lastSyncTime,
      isSyncing: isSyncing ?? this.isSyncing,
    );
  }

  Map<String, dynamic> toJson() => {
        'pendingCount': pendingCount,
        'syncedCount': syncedCount,
        'errorCount': errorCount,
        'conflictCount': conflictCount,
        'lastSyncTime': lastSyncTime?.toIso8601String(),
        'isSyncing': isSyncing,
      };
}
