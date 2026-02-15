/// Configuration for the sync engine.
class SyncConfig {
  /// Enable automatic syncing when online.
  final bool autoSync;

  /// Interval between automatic sync attempts.
  final Duration syncInterval;

  /// Maximum number of retry attempts for failed syncs.
  final int maxRetries;

  /// Delay between retry attempts (exponential backoff).
  final Duration retryDelay;

  /// Enable delta sync (only sync changes).
  final bool enableDeltaSync;

  /// Maximum number of items to sync in a single batch.
  final int batchSize;

  /// Timeout for sync operations.
  final Duration timeout;

  /// Enable background sync (works even when app is backgrounded).
  final bool enableBackgroundSync;

  /// Enable logging for debugging.
  final bool enableLogging;

  const SyncConfig({
    this.autoSync = true,
    this.syncInterval = const Duration(minutes: 5),
    this.maxRetries = 3,
    this.retryDelay = const Duration(seconds: 5),
    this.enableDeltaSync = true,
    this.batchSize = 50,
    this.timeout = const Duration(seconds: 30),
    this.enableBackgroundSync = true,
    this.enableLogging = false,
  });

  /// Create a copy with modified fields.
  SyncConfig copyWith({
    bool? autoSync,
    Duration? syncInterval,
    int? maxRetries,
    Duration? retryDelay,
    bool? enableDeltaSync,
    int? batchSize,
    Duration? timeout,
    bool? enableBackgroundSync,
    bool? enableLogging,
  }) {
    return SyncConfig(
      autoSync: autoSync ?? this.autoSync,
      syncInterval: syncInterval ?? this.syncInterval,
      maxRetries: maxRetries ?? this.maxRetries,
      retryDelay: retryDelay ?? this.retryDelay,
      enableDeltaSync: enableDeltaSync ?? this.enableDeltaSync,
      batchSize: batchSize ?? this.batchSize,
      timeout: timeout ?? this.timeout,
      enableBackgroundSync: enableBackgroundSync ?? this.enableBackgroundSync,
      enableLogging: enableLogging ?? this.enableLogging,
    );
  }
}
