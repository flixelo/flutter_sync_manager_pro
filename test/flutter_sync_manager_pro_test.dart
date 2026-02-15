import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_sync_manager_pro/flutter_sync_manager_pro.dart';

// Mock adapter for testing
class MockSyncAdapter extends SyncAdapter {
  bool isConnected = true;
  final List<SyncRequest> receivedRequests = [];
  SyncResponse? mockResponse;
  Exception? throwOnSync;

  @override
  Future<SyncResponse> sync(SyncRequest request) async {
    receivedRequests.add(request);
    
    if (throwOnSync != null) {
      throw throwOnSync!;
    }
    
    if (mockResponse != null) {
      return mockResponse!;
    }

    // Default: mark all as synced
    return SyncResponse(
      syncedItems: {
        for (var change in request.changes) change.itemId: 'v1',
      },
      conflicts: {},
      errors: {},
      serverTime: DateTime.now(),
      serverChanges: [],
    );
  }

  @override
  Future<bool> checkConnection() async {
    return isConnected;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SyncEngine', () {
    late MockSyncAdapter mockAdapter;
    late SyncEngine syncEngine;

    setUp(() {
      mockAdapter = MockSyncAdapter();
      syncEngine = SyncEngine(
        adapter: mockAdapter,
        config: SyncConfig(
          autoSync: false,
          enableLogging: true,
        ),
      );
    });

    tearDown(() async {
      await syncEngine.dispose();
    });

    test('initialize successfully', () async {
      await syncEngine.initialize();
      expect(syncEngine, isNotNull);
    });

    test('save item creates sync record', () async {
      await syncEngine.initialize();

      await syncEngine.save('todos', {
        'id': '123',
        'title': 'Test Todo',
      });

      final stats = await syncEngine.getStats();
      expect(stats.pendingCount, 1);
    });

    test('get item returns saved data', () async {
      await syncEngine.initialize();

      await syncEngine.save('todos', {
        'id': '123',
        'title': 'Test Todo',
      });

      final item = await syncEngine.get('todos', '123');
      expect(item, isNotNull);
      expect(item!['title'], 'Test Todo');
    });

    test('getAll returns all items in collection', () async {
      await syncEngine.initialize();

      await syncEngine.save('todos', {'id': '1', 'title': 'Todo 1'});
      await syncEngine.save('todos', {'id': '2', 'title': 'Todo 2'});

      final items = await syncEngine.getAll('todos');
      expect(items.length, 2);
    });

    test('delete removes item', () async {
      await syncEngine.initialize();

      await syncEngine.save('todos', {'id': '123', 'title': 'Test'});
      await syncEngine.delete('todos', '123');

      final item = await syncEngine.get('todos', '123');
      expect(item, isNull);
    });

    test('sync sends pending items to adapter', () async {
      await syncEngine.initialize();

      await syncEngine.save('todos', {'id': '123', 'title': 'Test'});
      await syncEngine.sync();

      expect(mockAdapter.receivedRequests.length, 1);
      expect(mockAdapter.receivedRequests[0].changes.length, 1);
      expect(mockAdapter.receivedRequests[0].changes[0].itemId, '123');
    });

    test('successful sync updates stats', () async {
      await syncEngine.initialize();

      await syncEngine.save('todos', {'id': '123', 'title': 'Test'});
      await syncEngine.sync();

      final stats = await syncEngine.getStats();
      expect(stats.syncedCount, greaterThan(0));
      expect(stats.pendingCount, 0);
    });

    test('skips sync when offline', () async {
      await syncEngine.initialize();
      mockAdapter.isConnected = false;

      await syncEngine.save('todos', {'id': '123', 'title': 'Test'});
      await syncEngine.sync();

      // Should not have sent request
      expect(mockAdapter.receivedRequests.length, 0);

      // Item still pending
      final stats = await syncEngine.getStats();
      expect(stats.pendingCount, 1);
    });

    test('handles sync errors gracefully', () async {
      await syncEngine.initialize();
      mockAdapter.throwOnSync = Exception('Network error');

      await syncEngine.save('todos', {'id': '123', 'title': 'Test'});

      // Should not throw
      await syncEngine.sync();

      // Item still pending after error
      final stats = await syncEngine.getStats();
      expect(stats.pendingCount, 1);
    });

    test('high priority triggers immediate sync', () async {
      await syncEngine.initialize();

      await syncEngine.save(
        'todos',
        {'id': '123', 'title': 'Urgent'},
        priority: SyncPriority.high,
      );

      // Wait a bit for async sync to trigger
      await Future.delayed(Duration(milliseconds: 100));

      expect(mockAdapter.receivedRequests.length, greaterThan(0));
    });

    test('stats stream emits updates', () async {
      await syncEngine.initialize();

      final statsUpdates = <SyncStats>[];
      final subscription = syncEngine.statsStream.listen(statsUpdates.add);

      await syncEngine.save('todos', {'id': '123', 'title': 'Test'});
      await Future.delayed(Duration(milliseconds: 100));

      expect(statsUpdates.length, greaterThan(0));
      expect(statsUpdates.last.pendingCount, greaterThan(0));

      await subscription.cancel();
    });

    test('clearSyncedRecords removes synced items', () async {
      await syncEngine.initialize();

      await syncEngine.save('todos', {'id': '123', 'title': 'Test'});
      await syncEngine.sync();
      await syncEngine.clearSyncedRecords();

      final stats = await syncEngine.getStats();
      expect(stats.syncedCount, 0);
    });
  });

  group('ConflictResolver', () {
    test('serverWins strategy uses server data', () async {
      final resolver = ConflictResolver(strategy: ConflictStrategy.serverWins);

      final conflict = SyncConflict(
        clientRecord: SyncRecord(
          id: '1',
          collection: 'todos',
          itemId: '123',
          changeType: ChangeType.update,
          data: {'title': 'Client Version'},
          status: SyncStatus.pending,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        serverData: {'title': 'Server Version'},
        serverVersion: 'v2',
        detectedAt: DateTime.now(),
      );

      final resolution = await resolver.resolve(conflict);
      expect(resolution.resolvedData['title'], 'Server Version');
    });

    test('clientWins strategy uses client data', () async {
      final resolver = ConflictResolver(strategy: ConflictStrategy.clientWins);

      final conflict = SyncConflict(
        clientRecord: SyncRecord(
          id: '1',
          collection: 'todos',
          itemId: '123',
          changeType: ChangeType.update,
          data: {'title': 'Client Version'},
          status: SyncStatus.pending,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        serverData: {'title': 'Server Version'},
        serverVersion: 'v2',
        detectedAt: DateTime.now(),
      );

      final resolution = await resolver.resolve(conflict);
      expect(resolution.resolvedData['title'], 'Client Version');
    });

    test('merge strategy combines data', () async {
      final resolver = ConflictResolver(strategy: ConflictStrategy.merge);

      final conflict = SyncConflict(
        clientRecord: SyncRecord(
          id: '1',
          collection: 'todos',
          itemId: '123',
          changeType: ChangeType.update,
          data: {'title': 'Client', 'clientField': 'value'},
          status: SyncStatus.pending,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        serverData: {'title': 'Server', 'serverField': 'value'},
        serverVersion: 'v2',
        detectedAt: DateTime.now(),
      );

      final resolution = await resolver.resolve(conflict);
      expect(resolution.resolvedData['serverField'], 'value');
      expect(resolution.resolvedData['clientField'], 'value');
    });

    test('custom strategy uses provided resolver', () async {
      final resolver = ConflictResolver(
        strategy: ConflictStrategy.custom,
        customResolver: (conflict) async {
          return ConflictResolution(
            resolvedData: {'title': 'Custom Resolution'},
            message: 'Custom logic applied',
          );
        },
      );

      final conflict = SyncConflict(
        clientRecord: SyncRecord(
          id: '1',
          collection: 'todos',
          itemId: '123',
          changeType: ChangeType.update,
          data: {'title': 'Client'},
          status: SyncStatus.pending,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        serverData: {'title': 'Server'},
        serverVersion: 'v2',
        detectedAt: DateTime.now(),
      );

      final resolution = await resolver.resolve(conflict);
      expect(resolution.resolvedData['title'], 'Custom Resolution');
      expect(resolution.message, 'Custom logic applied');
    });
  });

  group('SyncRecord', () {
    test('toJson and fromJson work correctly', () {
      final record = SyncRecord(
        id: '1',
        collection: 'todos',
        itemId: '123',
        changeType: ChangeType.create,
        data: {'title': 'Test'},
        status: SyncStatus.pending,
        priority: SyncPriority.high,
        createdAt: DateTime(2024, 1, 1),
        updatedAt: DateTime(2024, 1, 2),
        attempts: 2,
      );

      final json = record.toJson();
      final restored = SyncRecord.fromJson(json);

      expect(restored.id, record.id);
      expect(restored.collection, record.collection);
      expect(restored.itemId, record.itemId);
      expect(restored.changeType, record.changeType);
      expect(restored.status, record.status);
      expect(restored.priority, record.priority);
      expect(restored.attempts, record.attempts);
    });
  });

  group('SyncConfig', () {
    test('creates with default values', () {
      final config = SyncConfig();
      expect(config.autoSync, true);
      expect(config.enableDeltaSync, true);
      expect(config.maxRetries, 3);
    });

    test('copyWith preserves unchanged values', () {
      final config = SyncConfig(autoSync: true, maxRetries: 5);
      final copy = config.copyWith(autoSync: false);

      expect(copy.autoSync, false);
      expect(copy.maxRetries, 5);
    });
  });

  group('SyncStats', () {
    test('toJson works correctly', () {
      final stats = SyncStats(
        pendingCount: 5,
        syncedCount: 10,
        errorCount: 2,
        conflictCount: 1,
        lastSyncTime: DateTime(2024, 1, 1),
        isSyncing: true,
      );

      final json = stats.toJson();
      expect(json['pendingCount'], 5);
      expect(json['syncedCount'], 10);
      expect(json['errorCount'], 2);
      expect(json['conflictCount'], 1);
      expect(json['isSyncing'], true);
    });

    test('creates empty stats', () {
      final stats = SyncStats.empty();
      expect(stats.pendingCount, 0);
      expect(stats.syncedCount, 0);
      expect(stats.errorCount, 0);
      expect(stats.conflictCount, 0);
      expect(stats.lastSyncTime, isNull);
      expect(stats.isSyncing, false);
    });
  });
}
