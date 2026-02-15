import 'sync_record.dart';

/// Strategy for resolving sync conflicts.
enum ConflictStrategy {
  /// Server version always wins.
  serverWins,

  /// Client version always wins.
  clientWins,

  /// Merge both versions (field-level merge).
  merge,

  /// Use custom resolver function.
  custom,

  /// Keep both as separate versions.
  keepBoth,

  /// Use newest version based on timestamp.
  newestWins,
}

/// Conflict between local and server data.
class SyncConflict {
  /// The sync record from client.
  final SyncRecord clientRecord;

  /// The data from server.
  final Map<String, dynamic> serverData;

  /// Server version/timestamp.
  final String serverVersion;

  /// When the conflict was detected.
  final DateTime detectedAt;

  const SyncConflict({
    required this.clientRecord,
    required this.serverData,
    required this.serverVersion,
    required this.detectedAt,
  });
}

/// Result of conflict resolution.
class ConflictResolution {
  /// The resolved data to use.
  final Map<String, dynamic> resolvedData;

  /// Whether sync should continue with this resolution.
  final bool shouldSync;

  /// Optional message about the resolution.
  final String? message;

  const ConflictResolution({
    required this.resolvedData,
    this.shouldSync = true,
    this.message,
  });
}

/// Custom conflict resolver function type.
typedef CustomConflictResolver = Future<ConflictResolution> Function(
  SyncConflict conflict,
);

/// Handles conflict resolution during sync operations.
class ConflictResolver {
  /// The strategy to use for resolving conflicts.
  final ConflictStrategy strategy;

  /// Custom resolver function (required if strategy is custom).
  final CustomConflictResolver? customResolver;

  const ConflictResolver({
    this.strategy = ConflictStrategy.serverWins,
    this.customResolver,
  }) : assert(
          strategy != ConflictStrategy.custom || customResolver != null,
          'customResolver is required when using custom strategy',
        );

  /// Resolve a conflict between client and server data.
  Future<ConflictResolution> resolve(SyncConflict conflict) async {
    switch (strategy) {
      case ConflictStrategy.serverWins:
        return ConflictResolution(
          resolvedData: conflict.serverData,
          message: 'Server version used',
        );

      case ConflictStrategy.clientWins:
        return ConflictResolution(
          resolvedData: conflict.clientRecord.data,
          message: 'Client version used',
        );

      case ConflictStrategy.merge:
        return ConflictResolution(
          resolvedData: _mergeData(
            conflict.clientRecord.data,
            conflict.serverData,
          ),
          message: 'Merged client and server versions',
        );

      case ConflictStrategy.custom:
        return await customResolver!(conflict);

      case ConflictStrategy.keepBoth:
        // Create a new version with both
        return ConflictResolution(
          resolvedData: {
            ...conflict.clientRecord.data,
            '_conflict': true,
            '_serverVersion': conflict.serverData,
          },
          shouldSync: false,
          message: 'Kept both versions for manual resolution',
        );

      case ConflictStrategy.newestWins:
        final clientTime = conflict.clientRecord.updatedAt;
        final serverTime = DateTime.parse(
          conflict.serverData['updatedAt'] as String? ??
              conflict.serverData['updated_at'] as String? ??
              DateTime.now().toIso8601String(),
        );

        return ConflictResolution(
          resolvedData: serverTime.isAfter(clientTime)
              ? conflict.serverData
              : conflict.clientRecord.data,
          message: serverTime.isAfter(clientTime)
              ? 'Server version is newer'
              : 'Client version is newer',
        );
    }
  }

  /// Merge client and server data (field-level merge).
  Map<String, dynamic> _mergeData(
    Map<String, dynamic> clientData,
    Map<String, dynamic> serverData,
  ) {
    final merged = Map<String, dynamic>.from(serverData);

    // Merge in client changes that don't conflict
    for (final entry in clientData.entries) {
      if (!serverData.containsKey(entry.key)) {
        merged[entry.key] = entry.value;
      } else if (serverData[entry.key] == entry.value) {
        // Same value, no conflict
        merged[entry.key] = entry.value;
      }
      // For conflicting values, server wins in merge
    }

    return merged;
  }
}
