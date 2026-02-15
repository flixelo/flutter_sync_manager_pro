import 'dart:convert';
import 'package:http/http.dart' as http;
import '../sync_adapter.dart';

/// Firebase adapter for syncing with Firebase Realtime Database or Firestore.
///
/// ## Example with Firebase Realtime Database
///
/// ```dart
/// final adapter = FirebaseAdapter.realtimeDatabase(
///   projectId: 'my-project',
///   databaseUrl: 'https://my-project.firebaseio.com',
///   authToken: 'YOUR_ID_TOKEN',
/// );
///
/// final syncEngine = SyncEngine(adapter: adapter);
/// ```
///
/// ## Example with Firestore
///
/// ```dart
/// final adapter = FirebaseAdapter.firestore(
///   projectId: 'my-project',
///   authToken: 'YOUR_ID_TOKEN',
/// );
///
/// final syncEngine = SyncEngine(adapter: adapter);
/// ```
///
/// **Note**: For production use, consider using the official Firebase SDKs
/// (firebase_core, cloud_firestore, firebase_database) instead of this
/// REST-based adapter. This adapter is provided as an example of how to
/// implement a custom adapter.
class FirebaseAdapter extends SyncAdapter {
  /// Firebase project ID.
  final String projectId;

  /// Firebase auth token (ID token).
  final String authToken;

  /// Firebase service type.
  final FirebaseService service;

  /// Realtime Database URL (for RTDB).
  final String? databaseUrl;

  /// Timeout for HTTP requests.
  final Duration timeout;

  /// HTTP client.
  final http.Client client;

  FirebaseAdapter._({
    required this.projectId,
    required this.authToken,
    required this.service,
    this.databaseUrl,
    this.timeout = const Duration(seconds: 30),
    http.Client? client,
  }) : client = client ?? http.Client();

  /// Create adapter for Firebase Realtime Database.
  factory FirebaseAdapter.realtimeDatabase({
    required String projectId,
    required String databaseUrl,
    required String authToken,
    Duration timeout = const Duration(seconds: 30),
    http.Client? client,
  }) {
    return FirebaseAdapter._(
      projectId: projectId,
      authToken: authToken,
      service: FirebaseService.realtimeDatabase,
      databaseUrl: databaseUrl,
      timeout: timeout,
      client: client,
    );
  }

  /// Create adapter for Cloud Firestore.
  factory FirebaseAdapter.firestore({
    required String projectId,
    required String authToken,
    Duration timeout = const Duration(seconds: 30),
    http.Client? client,
  }) {
    return FirebaseAdapter._(
      projectId: projectId,
      authToken: authToken,
      service: FirebaseService.firestore,
      timeout: timeout,
      client: client,
    );
  }

  @override
  Future<SyncResponse> sync(SyncRequest request) async {
    // This is a simplified implementation
    // In production, you'd batch operations more efficiently
    
    final syncedItems = <String, String>{};
    final conflicts = <String, Map<String, dynamic>>{};
    final errors = <String, String>{};

    for (final change in request.changes) {
      try {
        switch (change.changeType.name) {
          case 'create':
          case 'update':
            final version = await _writeItem(
              change.collection,
              change.itemId,
              change.data,
            );
            syncedItems[change.itemId] = version;
            break;
          case 'delete':
            await _deleteItem(change.collection, change.itemId);
            syncedItems[change.itemId] = 'deleted';
            break;
        }
      } catch (e) {
        errors[change.itemId] = e.toString();
      }
    }

    return SyncResponse(
      syncedItems: syncedItems,
      conflicts: conflicts,
      errors: errors,
      serverTime: DateTime.now(),
      serverChanges: [],
    );
  }

  @override
  Future<bool> checkConnection() async {
    try {
      if (service == FirebaseService.realtimeDatabase) {
        final url = Uri.parse('$databaseUrl/.json?auth=$authToken');
        final response = await client
            .get(url)
            .timeout(const Duration(seconds: 5));
        return response.statusCode == 200;
      } else {
        // For Firestore, just check if we can reach the API
        final url = Uri.parse(
          'https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents',
        );
        final response = await client
            .get(url, headers: {'Authorization': 'Bearer $authToken'})
            .timeout(const Duration(seconds: 5));
        return response.statusCode == 200 || response.statusCode == 403;
      }
    } catch (e) {
      return false;
    }
  }

  @override
  Future<Map<String, dynamic>?> fetchItem(
    String collection,
    String itemId,
  ) async {
    if (service == FirebaseService.realtimeDatabase) {
      final url = Uri.parse('$databaseUrl/$collection/$itemId.json?auth=$authToken');
      final response = await client.get(url).timeout(timeout);
      
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data != null ? data as Map<String, dynamic> : null;
      }
      return null;
    } else {
      final url = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents/$collection/$itemId',
      );
      final response = await client
          .get(url, headers: {'Authorization': 'Bearer $authToken'})
          .timeout(timeout);
      
      if (response.statusCode == 200) {
        return _parseFirestoreDocument(jsonDecode(response.body));
      }
      return null;
    }
  }

  @override
  Future<List<Map<String, dynamic>>> fetchCollection(
    String collection, {
    DateTime? since,
  }) async {
    if (service == FirebaseService.realtimeDatabase) {
      final url = Uri.parse('$databaseUrl/$collection.json?auth=$authToken');
      final response = await client.get(url).timeout(timeout);
      
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map) {
          return data.values
              .map((e) => e as Map<String, dynamic>)
              .toList();
        }
      }
      return [];
    } else {
      final url = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents/$collection',
      );
      final response = await client
          .get(url, headers: {'Authorization': 'Bearer $authToken'})
          .timeout(timeout);
      
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final documents = data['documents'] as List? ?? [];
        return documents
            .map((doc) => _parseFirestoreDocument(doc))
            .toList();
      }
      return [];
    }
  }

  Future<String> _writeItem(
    String collection,
    String itemId,
    Map<String, dynamic> data,
  ) async {
    if (service == FirebaseService.realtimeDatabase) {
      final url = Uri.parse('$databaseUrl/$collection/$itemId.json?auth=$authToken');
      final response = await client
          .put(url, body: jsonEncode(data))
          .timeout(timeout);
      
      if (response.statusCode == 200) {
        return DateTime.now().millisecondsSinceEpoch.toString();
      }
      throw Exception('Write failed: ${response.statusCode}');
    } else {
      final url = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents/$collection?documentId=$itemId',
      );
      final firestoreData = _convertToFirestoreFormat(data);
      final response = await client
          .patch(
            url,
            headers: {
              'Authorization': 'Bearer $authToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'fields': firestoreData}),
          )
          .timeout(timeout);
      
      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        return result['updateTime'] as String;
      }
      throw Exception('Write failed: ${response.statusCode}');
    }
  }

  Future<void> _deleteItem(String collection, String itemId) async {
    if (service == FirebaseService.realtimeDatabase) {
      final url = Uri.parse('$databaseUrl/$collection/$itemId.json?auth=$authToken');
      await client.delete(url).timeout(timeout);
    } else {
      final url = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents/$collection/$itemId',
      );
      await client
          .delete(url, headers: {'Authorization': 'Bearer $authToken'})
          .timeout(timeout);
    }
  }

  Map<String, dynamic> _parseFirestoreDocument(Map<String, dynamic> doc) {
    final fields = doc['fields'] as Map<String, dynamic>? ?? {};
    final result = <String, dynamic>{};
    
    for (final entry in fields.entries) {
      final value = entry.value as Map<String, dynamic>;
      // Extract the value based on its type
      if (value.containsKey('stringValue')) {
        result[entry.key] = value['stringValue'];
      } else if (value.containsKey('integerValue')) {
        result[entry.key] = int.parse(value['integerValue'] as String);
      } else if (value.containsKey('booleanValue')) {
        result[entry.key] = value['booleanValue'];
      } else if (value.containsKey('mapValue')) {
        result[entry.key] = _parseFirestoreDocument(value['mapValue'] as Map<String, dynamic>);
      }
      // Add more type handlers as needed
    }
    
    return result;
  }

  Map<String, dynamic> _convertToFirestoreFormat(Map<String, dynamic> data) {
    final result = <String, dynamic>{};
    
    for (final entry in data.entries) {
      final value = entry.value;
      if (value is String) {
        result[entry.key] = {'stringValue': value};
      } else if (value is int) {
        result[entry.key] = {'integerValue': value.toString()};
      } else if (value is bool) {
        result[entry.key] = {'booleanValue': value};
      } else if (value is Map) {
        result[entry.key] = {
          'mapValue': {'fields': _convertToFirestoreFormat(Map<String, dynamic>.from(value))}
        };
      }
      // Add more type handlers as needed
    }
    
    return result;
  }

  void dispose() {
    client.close();
  }
}

/// Firebase service type.
enum FirebaseService {
  realtimeDatabase,
  firestore,
}
