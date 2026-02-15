import 'dart:async';
import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as path;
import 'package:uuid/uuid.dart';
import 'sync_record.dart';
import 'sync_status.dart';

/// Manages the queue of pending sync operations.
class SyncQueue {
  Database? _db;
  final _uuid = const Uuid();
  final StreamController<SyncRecord> _changeController =
      StreamController.broadcast();

  /// Stream of sync record changes.
  Stream<SyncRecord> get changes => _changeController.stream;

  /// Initialize the sync queue.
  Future<void> initialize() async {
    final dbPath = await getDatabasesPath();
    final dbFile = path.join(dbPath, 'flutter_sync_engine.db');

    _db = await openDatabase(
      dbFile,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE sync_queue (
            id TEXT PRIMARY KEY,
            collection TEXT NOT NULL,
            itemId TEXT NOT NULL,
            changeType TEXT NOT NULL,
            data TEXT NOT NULL,
            status TEXT NOT NULL,
            priority TEXT NOT NULL,
            createdAt TEXT NOT NULL,
            updatedAt TEXT NOT NULL,
            attempts INTEGER DEFAULT 0,
            error TEXT,
            serverVersion TEXT
          )
        ''');

        await db.execute('''
          CREATE INDEX idx_status ON sync_queue(status)
        ''');

        await db.execute('''
          CREATE INDEX idx_priority ON sync_queue(priority)
        ''');

        await db.execute('''
          CREATE INDEX idx_collection_itemId ON sync_queue(collection, itemId)
        ''');
      },
    );
  }

  /// Add a new item to the sync queue.
  Future<SyncRecord> enqueue({
    required String collection,
    required String itemId,
    required ChangeType changeType,
    required Map<String, dynamic> data,
    SyncPriority priority = SyncPriority.normal,
  }) async {
    if (_db == null) throw StateError('SyncQueue not initialized');

    // Check if item already in queue
    final existing = await _db!.query(
      'sync_queue',
      where: 'collection = ? AND itemId = ? AND status != ?',
      whereArgs: [collection, itemId, SyncStatus.synced.name],
      limit: 1,
    );

    final now = DateTime.now();

    if (existing.isNotEmpty) {
      // Update existing record
      final record = SyncRecord.fromJson({
        ...jsonDecode(existing.first['data'] as String),
        'id': existing.first['id'],
        'collection': collection,
        'itemId': itemId,
        'changeType': changeType.name,
        'data': data,
        'status': SyncStatus.pending.name,
        'priority': priority.name,
        'createdAt': existing.first['createdAt'],
        'updatedAt': now.toIso8601String(),
        'attempts': existing.first['attempts'],
      });

      await _db!.update(
        'sync_queue',
        {
          'changeType': changeType.name,
          'data': jsonEncode(data),
          'status': SyncStatus.pending.name,
          'priority': priority.name,
          'updatedAt': now.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [record.id],
      );

      _changeController.add(record);
      return record;
    }

    // Create new record
    final record = SyncRecord(
      id: _uuid.v4(),
      collection: collection,
      itemId: itemId,
      changeType: changeType,
      data: data,
      status: SyncStatus.pending,
      priority: priority,
      createdAt: now,
      updatedAt: now,
    );

    await _db!.insert('sync_queue', {
      'id': record.id,
      'collection': collection,
      'itemId': itemId,
      'changeType': changeType.name,
      'data': jsonEncode(data),
      'status': SyncStatus.pending.name,
      'priority': priority.name,
      'createdAt': now.toIso8601String(),
      'updatedAt': now.toIso8601String(),
      'attempts': 0,
    });

    _changeController.add(record);
    return record;
  }

  /// Get all pending records (ordered by priority and creation time).
  Future<List<SyncRecord>> getPending({int? limit}) async {
    if (_db == null) throw StateError('SyncQueue not initialized');

    final priorityOrder = {
      SyncPriority.critical.name: 0,
      SyncPriority.high.name: 1,
      SyncPriority.normal.name: 2,
      SyncPriority.low.name: 3,
    };

    final results = await _db!.query(
      'sync_queue',
      where: 'status = ?',
      whereArgs: [SyncStatus.pending.name],
      orderBy: 'createdAt ASC',
      limit: limit,
    );

    final records = results.map((row) {
      return SyncRecord(
        id: row['id'] as String,
        collection: row['collection'] as String,
        itemId: row['itemId'] as String,
        changeType: ChangeType.values.firstWhere(
          (e) => e.name == row['changeType'],
        ),
        data: Map<String, dynamic>.from(
          jsonDecode(row['data'] as String) as Map,
        ),
        status: SyncStatus.values.firstWhere(
          (e) => e.name == row['status'],
        ),
        priority: SyncPriority.values.firstWhere(
          (e) => e.name == row['priority'],
        ),
        createdAt: DateTime.parse(row['createdAt'] as String),
        updatedAt: DateTime.parse(row['updatedAt'] as String),
        attempts: row['attempts'] as int,
        error: row['error'] as String?,
        serverVersion: row['serverVersion'] as String?,
      );
    }).toList();

    // Sort by priority
    records.sort((a, b) {
      final priorityDiff = priorityOrder[a.priority.name]!
          .compareTo(priorityOrder[b.priority.name]!);
      if (priorityDiff != 0) return priorityDiff;
      return a.createdAt.compareTo(b.createdAt);
    });

    return records;
  }

  /// Update a sync record.
  Future<void> update(SyncRecord record) async {
    if (_db == null) throw StateError('SyncQueue not initialized');

    await _db!.update(
      'sync_queue',
      {
        'status': record.status.name,
        'updatedAt': record.updatedAt.toIso8601String(),
        'attempts': record.attempts,
        'error': record.error,
        'serverVersion': record.serverVersion,
      },
      where: 'id = ?',
      whereArgs: [record.id],
    );

    _changeController.add(record);
  }

  /// Remove a record from the queue.
  Future<void> remove(String id) async {
    if (_db == null) throw StateError('SyncQueue not initialized');
    await _db!.delete('sync_queue', where: 'id = ?', whereArgs: [id]);
  }

  /// Get stats about the queue.
  Future<SyncStats> getStats() async {
    if (_db == null) throw StateError('SyncQueue not initialized');

    final counts = await _db!.rawQuery('''
      SELECT status, COUNT(*) as count
      FROM sync_queue
      GROUP BY status
    ''');

    int pending = 0;
    int synced = 0;
    int errors = 0;
    int conflicts = 0;

    for (final row in counts) {
      final status = row['status'] as String;
      final count = row['count'] as int;

      switch (status) {
        case 'pending':
        case 'syncing':
          pending += count;
          break;
        case 'synced':
          synced += count;
          break;
        case 'failed':
          errors += count;
          break;
        case 'conflict':
          conflicts += count;
          break;
      }
    }

    // Get last sync time
    final lastSync = await _db!.rawQuery('''
      SELECT updatedAt FROM sync_queue
      WHERE status = ?
      ORDER BY updatedAt DESC
      LIMIT 1
    ''', [SyncStatus.synced.name]);

    DateTime? lastSyncTime;
    if (lastSync.isNotEmpty) {
      lastSyncTime = DateTime.parse(lastSync.first['updatedAt'] as String);
    }

    return SyncStats(
      pendingCount: pending,
      syncedCount: synced,
      errorCount: errors,
      conflictCount: conflicts,
      lastSyncTime: lastSyncTime,
      isSyncing: pending > 0,
    );
  }

  /// Clear all synced records (cleanup).
  Future<void> clearSynced() async {
    if (_db == null) throw StateError('SyncQueue not initialized');
    await _db!.delete(
      'sync_queue',
      where: 'status = ?',
      whereArgs: [SyncStatus.synced.name],
    );
  }

  /// Get a specific record by collection and item ID.
  Future<SyncRecord?> getByItem(String collection, String itemId) async {
    if (_db == null) throw StateError('SyncQueue not initialized');

    final results = await _db!.query(
      'sync_queue',
      where: 'collection = ? AND itemId = ?',
      whereArgs: [collection, itemId],
      orderBy: 'updatedAt DESC',
      limit: 1,
    );

    if (results.isEmpty) return null;

    final row = results.first;
    return SyncRecord(
      id: row['id'] as String,
      collection: row['collection'] as String,
      itemId: row['itemId'] as String,
      changeType: ChangeType.values.firstWhere(
        (e) => e.name == row['changeType'],
      ),
      data: Map<String, dynamic>.from(
        jsonDecode(row['data'] as String) as Map,
      ),
      status: SyncStatus.values.firstWhere(
        (e) => e.name == row['status'],
      ),
      priority: SyncPriority.values.firstWhere(
        (e) => e.name == row['priority'],
      ),
      createdAt: DateTime.parse(row['createdAt'] as String),
      updatedAt: DateTime.parse(row['updatedAt'] as String),
      attempts: row['attempts'] as int,
      error: row['error'] as String?,
      serverVersion: row['serverVersion'] as String?,
    );
  }

  /// Dispose resources.
  Future<void> dispose() async {
    await _db?.close();
    await _changeController.close();
  }
}
