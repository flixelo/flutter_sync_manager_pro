import 'dart:convert';
import 'package:http/http.dart' as http;
import '../sync_adapter.dart';

/// REST API adapter for syncing with a RESTful backend.
///
/// ## Example Usage
///
/// ```dart
/// final adapter = RestApiAdapter(
///   baseUrl: 'https://api.example.com',
///   headers: {'Authorization': 'Bearer YOUR_TOKEN'},
/// );
///
/// final syncEngine = SyncEngine(adapter: adapter);
/// ```
///
/// ## Expected API Endpoints
///
/// ### POST /sync
/// Request body:
/// ```json
/// {
///   "changes": [
///     {
///       "id": "record-id",
///       "collection": "todos",
///       "itemId": "123",
///       "changeType": "create",
///       "data": {"id": "123", "title": "Buy milk"},
///       ...
///     }
///   ],
///   "lastSyncTime": "2024-01-01T00:00:00.000Z",
///   "clientId": "device-123"
/// }
/// ```
///
/// Response body:
/// ```json
/// {
///   "syncedItems": {"123": "v1"},
///   "conflicts": {},
///   "errors": {},
///   "serverTime": "2024-01-01T00:05:00.000Z",
///   "serverChanges": []
/// }
/// ```
class RestApiAdapter extends SyncAdapter {
  /// Base URL for the API (e.g., 'https://api.example.com').
  final String baseUrl;

  /// Additional headers to include in requests.
  final Map<String, String> headers;

  /// Timeout for HTTP requests.
  final Duration timeout;

  /// HTTP client (can be injected for testing).
  final http.Client client;

  RestApiAdapter({
    required this.baseUrl,
    this.headers = const {},
    this.timeout = const Duration(seconds: 30),
    http.Client? client,
  }) : client = client ?? http.Client();

  @override
  Future<SyncResponse> sync(SyncRequest request) async {
    final url = Uri.parse('$baseUrl/sync');
    
    try {
      final response = await client
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              ...headers,
            },
            body: jsonEncode(request.toJson()),
          )
          .timeout(timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return SyncResponse.fromJson(data);
      } else {
        throw Exception('Sync failed with status ${response.statusCode}: ${response.body}');
      }
    } catch (e) {
      throw Exception('Sync request failed: $e');
    }
  }

  @override
  Future<bool> checkConnection() async {
    final url = Uri.parse('$baseUrl/health');
    
    try {
      final response = await client
          .get(url, headers: headers)
          .timeout(const Duration(seconds: 5));
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  @override
  Future<Map<String, dynamic>?> fetchItem(
    String collection,
    String itemId,
  ) async {
    final url = Uri.parse('$baseUrl/$collection/$itemId');
    
    try {
      final response = await client
          .get(url, headers: headers)
          .timeout(timeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 404) {
        return null;
      } else {
        throw Exception('Fetch failed with status ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Fetch request failed: $e');
    }
  }

  @override
  Future<List<Map<String, dynamic>>> fetchCollection(
    String collection, {
    DateTime? since,
  }) async {
    var url = Uri.parse('$baseUrl/$collection');
    
    if (since != null) {
      url = url.replace(queryParameters: {
        'since': since.toIso8601String(),
      });
    }
    
    try {
      final response = await client
          .get(url, headers: headers)
          .timeout(timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is List) {
          return data.map((e) => e as Map<String, dynamic>).toList();
        } else if (data is Map && data.containsKey('items')) {
          return (data['items'] as List)
              .map((e) => e as Map<String, dynamic>)
              .toList();
        }
        throw Exception('Unexpected response format');
      } else {
        throw Exception('Fetch collection failed with status ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Fetch collection request failed: $e');
    }
  }

  /// Dispose the HTTP client.
  void dispose() {
    client.close();
  }
}
