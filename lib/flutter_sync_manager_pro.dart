/// Offline-first data synchronization engine for Flutter.
///
/// ## Features
///
/// - **Offline-first**: Work offline, sync automatically when online
/// - **Delta sync**: Only sync changes, not entire datasets
/// - **Conflict resolution**: Smart merge strategies for concurrent edits
/// - **Background sync**: Non-blocking synchronization
/// - **Priority-based**: Critical data syncs first
/// - **Queue management**: Reliable sync queue with retry
/// - **Generic adapters**: Works with any backend (REST, Firebase, GraphQL)
///
/// ## Quick Start
///
/// ```dart
/// import 'package:flutter_sync_manager_pro/flutter_sync_manager_pro.dart';
///
/// // Initialize with your backend adapter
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
/// // Save data (works offline!)
/// await syncEngine.save('saved_items', {
///   'id': '123',
///   'name': 'My Item',
///   'favorite': true,
/// });
///
/// // Get data (from local cache)
/// final item = await syncEngine.get('saved_items', '123');
///
/// // Automatically syncs to server when online
/// ```
///
/// ## Conflict Resolution
///
/// ```dart
/// final syncEngine = SyncEngine(
///   adapter: adapter,
///   conflictResolver: ConflictResolver(
///     strategy: ConflictStrategy.serverWins, // or clientWins, merge, custom
///   ),
/// );
/// ```
///
/// ## Custom Backend
///
/// ```dart
/// class MyCustomAdapter extends SyncAdapter {
///   @override
///   Future<SyncResponse> sync(SyncRequest request) async {
///     // Your custom sync logic
///     final response = await myApi.sync(request.changes);
///     return SyncResponse.fromJson(response);
///   }
/// }
/// ```
library flutter_sync_manager_pro;

export 'src/sync_engine.dart';
export 'src/sync_config.dart';
export 'src/sync_adapter.dart';
export 'src/sync_queue.dart';
export 'src/sync_record.dart';
export 'src/conflict_resolver.dart';
export 'src/sync_status.dart';
export 'src/adapters/rest_api_adapter.dart';
export 'src/adapters/firebase_adapter.dart';
