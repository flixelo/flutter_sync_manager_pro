import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'sync_adapter.dart';
import 'sync_config.dart';
import 'sync_queue.dart';
import 'sync_record.dart';
import 'sync_status.dart';
import 'conflict_resolver.dart';

/// Main sync engine for offline-first data synchronization.
///
/// ## Example Usage
///
/// ```dart
/// final syncEngine = SyncEngine(
///   adapter: RestApiAdapter(baseUrl: 'https://api.example.com'),
///   config: SyncConfig(
///     autoSync: true,
///     syncInterval: Duration(minutes: 5),
///   ),
/// );
///
/// await syncEngine.initialize();
///
/// // Save data (works offline)
/// await syncEngine.save('todos', {
///   'id': '123',
///   'title': 'Buy milk',
///   'completed': false,
/// });
///
/// // Manually trigger sync
/// await syncEngine.sync();
/// ```
class SyncEngine {
  final SyncAdapter adapter;
  final SyncConfig config;
  final ConflictResolver conflictResolver;
  final SyncQueue _queue = SyncQueue();

  Timer? _autoSyncTimer;
  bool _isInitialized = false;
  bool _isSyncing = false;

  final StreamController<SyncStats> _statsController =
      StreamController.broadcast();

  /// Stream of sync statistics updates.
  Stream<SyncStats> get statsStream => _statsController.stream;

  /// Create a new sync engine.
  SyncEngine({
    required this.adapter,
    this.config = const SyncConfig(),
    this.conflictResolver = const ConflictResolver(),
  });

  /// Initialize the sync engine.
  Future<void> initialize() async {
    if (_isInitialized) return;

    await _queue.initialize();

    // Start auto-sync if enabled
    if (config.autoSync) {
      _startAutoSync();
    }

    _isInitialized = true;

    // Initial stats
    _emitStats();
  }

  /// Save an item (will sync when online).
  Future<void> save(
    String collection,
    Map<String, dynamic> data, {
    SyncPriority priority = SyncPriority.normal,
  }) async {
    _ensureInitialized();

    final itemId = data['id'] as String? ?? data['_id'] as String?;
    if (itemId == null) {
      throw ArgumentError('Data must contain an "id" or "_id" field');
    }

    // Check if item exists locally
    final existing = await _queue.getByItem(collection, itemId);
    final changeType = existing == null ? ChangeType.create : ChangeType.update;

    await _queue.enqueue(
      collection: collection,
      itemId: itemId,
      changeType: changeType,
      data: data,
      priority: priority,
    );

    // Store locally for immediate access
    await _storeLocal(collection, itemId, data);

    _emitStats();
    _log('Saved $collection/$itemId (will sync)');

    // Try immediate sync if high/critical priority
    if (priority == SyncPriority.high || priority == SyncPriority.critical) {
      sync();
    }
  }

  /// Delete an item (will sync when online).
  Future<void> delete(
    String collection,
    String itemId, {
    SyncPriority priority = SyncPriority.normal,
  }) async {
    _ensureInitialized();

    await _queue.enqueue(
      collection: collection,
      itemId: itemId,
      changeType: ChangeType.delete,
      data: {'id': itemId, '_deleted': true},
      priority: priority,
    );

    // Remove from local storage
    await _deleteLocal(collection, itemId);

    _emitStats();
    _log('Deleted $collection/$itemId (will sync)');

    if (priority == SyncPriority.high || priority == SyncPriority.critical) {
      sync();
    }
  }

  /// Get an item from local storage.
  Future<Map<String, dynamic>?> get(String collection, String itemId) async {
    _ensureInitialized();
    return await _getLocal(collection, itemId);
  }

  /// Get all items in a collection from local storage.
  Future<List<Map<String, dynamic>>> getAll(String collection) async {
    _ensureInitialized();
    return await _getAllLocal(collection);
  }

  /// Manually trigger a sync operation.
  Future<void> sync() async {
    _ensureInitialized();

    if (_isSyncing) {
      _log('Sync already in progress, skipping');
      return;
    }

    // Check connection
    final isOnline = await adapter.checkConnection();
    if (!isOnline) {
      _log('Offline, skipping sync');
      return;
    }

    _isSyncing = true;
    _emitStats();

    try {
      final pending = await _queue.getPending(limit: config.batchSize);

      if (pending.isEmpty) {
        _log('No items to sync');
        return;
      }

      _log('Syncing ${pending.length} items');

      // Get last sync time for delta sync
      final prefs = await SharedPreferences.getInstance();
      final lastSyncStr = prefs.getString('lastSyncTime');
      final lastSyncTime =
          lastSyncStr != null ? DateTime.parse(lastSyncStr) : null;

      // Create sync request
      final request = SyncRequest(
        changes: pending,
        lastSyncTime: config.enableDeltaSync ? lastSyncTime : null,
      );

      // Execute sync
      final response = await adapter
          .sync(request)
          .timeout(config.timeout, onTimeout: () {
        throw TimeoutException('Sync timed out');
      });

      // Process results
      await _processSyncResponse(response, pending);

      // Save new sync time
      await prefs.setString('lastSyncTime', response.serverTime.toIso8601String());

      _log('Sync completed successfully');
    } catch (e) {
      _log('Sync error: $e');
    } finally {
      _isSyncing = false;
      _emitStats();
    }
  }

  /// Get current sync statistics.
  Future<SyncStats> getStats() async {
    _ensureInitialized();
    return await _queue.getStats();
  }

  /// Clear all synced records (cleanup).
  Future<void> clearSyncedRecords() async {
    _ensureInitialized();
    await _queue.clearSynced();
    _emitStats();
  }

  /// Stop auto-sync.
  void stopAutoSync() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
  }

  /// Start auto-sync.
  void startAutoSync() {
    if (_autoSyncTimer != null) return;
    _startAutoSync();
  }

  /// Dispose resources.
  Future<void> dispose() async {
    _autoSyncTimer?.cancel();
    await _queue.dispose();
    await _statsController.close();
  }

  // Private methods

  void _ensureInitialized() {
    if (!_isInitialized) {
      throw StateError('SyncEngine not initialized. Call initialize() first.');
    }
  }

  void _startAutoSync() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer.periodic(config.syncInterval, (_) {
      sync();
    });
  }

  Future<void> _processSyncResponse(
    SyncResponse response,
    List<SyncRecord> pending,
  ) async {
    // Process successfully synced items
    for (final entry in response.syncedItems.entries) {
      final record = pending.firstWhere((r) => r.itemId == entry.key);
      await _queue.update(
        record.copyWith(
          status: SyncStatus.synced,
          serverVersion: entry.value,
          updatedAt: DateTime.now(),
        ),
      );
    }

    // Process conflicts
    for (final entry in response.conflicts.entries) {
      final record = pending.firstWhere((r) => r.itemId == entry.key);
      
      final conflict = SyncConflict(
        clientRecord: record,
        serverData: entry.value,
        serverVersion: entry.value['version'] as String? ?? '',
        detectedAt: DateTime.now(),
      );

      final resolution = await conflictResolver.resolve(conflict);

      if (resolution.shouldSync) {
        // Update record with resolved data and retry
        await _queue.update(
          record.copyWith(
            data: resolution.resolvedData,
            status: SyncStatus.pending,
            updatedAt: DateTime.now(),
          ),
        );
      } else {
        // Mark as conflict
        await _queue.update(
          record.copyWith(
            status: SyncStatus.conflict,
            error: resolution.message,
            updatedAt: DateTime.now(),
          ),
        );
      }
    }

    // Process errors
    for (final entry in response.errors.entries) {
      final record = pending.firstWhere((r) => r.itemId == entry.key);
      final newAttempts = record.attempts + 1;

      if (newAttempts >= config.maxRetries) {
        await _queue.update(
          record.copyWith(
            status: SyncStatus.failed,
            error: entry.value,
            attempts: newAttempts,
            updatedAt: DateTime.now(),
          ),
        );
      } else {
        await _queue.update(
          record.copyWith(
            status: SyncStatus.pending,
            error: entry.value,
            attempts: newAttempts,
            updatedAt: DateTime.now(),
          ),
        );
      }
    }

    // Apply server changes to local storage
    for (final change in response.serverChanges) {
      final collection = change['collection'] as String;
      final itemId = change['id'] as String;
      
      if (change['_deleted'] == true) {
        await _deleteLocal(collection, itemId);
      } else {
        await _storeLocal(collection, itemId, change);
      }
    }
  }

  Future<void> _emitStats() async {
    final stats = await _queue.getStats();
    _statsController.add(stats);
  }

  void _log(String message) {
    if (config.enableLogging) {
      print('[SyncEngine] $message');
    }
  }

  // Local storage helpers (using SharedPreferences for simplicity)
  // In production, you might want to use a proper local database

  Future<void> _storeLocal(
    String collection,
    String itemId,
    Map<String, dynamic> data,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'sync_local_${collection}_$itemId';
    await prefs.setString(key, jsonEncode(data));
  }

  Future<Map<String, dynamic>?> _getLocal(
    String collection,
    String itemId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'sync_local_${collection}_$itemId';
    final data = prefs.getString(key);
    return data != null ? jsonDecode(data) as Map<String, dynamic> : null;
  }

  Future<void> _deleteLocal(String collection, String itemId) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'sync_local_${collection}_$itemId';
    await prefs.remove(key);
  }

  Future<List<Map<String, dynamic>>> _getAllLocal(String collection) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = 'sync_local_${collection}_';
    final keys = prefs.getKeys().where((k) => k.startsWith(prefix));
    
    final items = <Map<String, dynamic>>[];
    for (final key in keys) {
      final data = prefs.getString(key);
      if (data != null) {
        items.add(jsonDecode(data) as Map<String, dynamic>);
      }
    }
    
    return items;
  }
}
