# Backend Implementation Guide

This guide shows you how to implement a backend server that works with flutter_sync_engine.

## Overview

Your backend needs to handle sync requests from the Flutter app and respond with sync results. The sync engine is backend-agnostic, so you can implement it in any language/framework.

## Required Endpoint

### POST /sync

This is the main sync endpoint that handles all synchronization.

#### Request Schema

```json
{
  "changes": [
    {
      "id": "string",              // Sync record ID (UUID)
      "collection": "string",      // Collection/table name
      "itemId": "string",          // Item ID in your database
      "changeType": "string",      // "create", "update", or "delete"
      "data": {},                  // The actual data
      "createdAt": "string",       // ISO 8601 timestamp
      "updatedAt": "string",       // ISO 8601 timestamp
      "attempts": number,          // Number of sync attempts
      "priority": "string",        // "low", "normal", "high", "critical"
      "serverVersion": "string?"   // Server version if known
    }
  ],
  "lastSyncTime": "string?",       // ISO 8601 timestamp for delta sync
  "clientId": "string?"            // Client device identifier
}
```

#### Response Schema

```json
{
  "syncedItems": {
    "itemId": "serverVersion"      // Map of successfully synced items
  },
  "conflicts": {
    "itemId": {                    // Map of conflicted items
      "id": "string",
      "data": {},                  // Current server data
      "version": "string",         // Server version
      "updatedAt": "string"
    }
  },
  "errors": {
    "itemId": "error message"      // Map of failed items
  },
  "serverTime": "string",          // ISO 8601 timestamp
  "serverChanges": [               // Changes from server to client
    {
      "collection": "string",
      "id": "string",
      "data": {},
      "updatedAt": "string",
      "_deleted": boolean?         // True if deleted
    }
  ]
}
```

## Implementation Examples

### Node.js + Express + MongoDB

```javascript
const express = require('express');
const { MongoClient } = require('mongodb');

const app = express();
app.use(express.json());

app.post('/sync', async (req, res) => {
  const { changes, lastSyncTime } = req.body;
  
  const syncedItems = {};
  const conflicts = {};
  const errors = {};
  const serverChanges = [];
  
  const db = await MongoClient.connect(process.env.MONGO_URL);
  
  try {
    // Process each change
    for (const change of changes) {
      try {
        const collection = db.collection(change.collection);
        
        switch (change.changeType) {
          case 'create':
          case 'update':
            // Check for conflicts
            const existing = await collection.findOne({ 
              id: change.itemId 
            });
            
            if (existing && existing.version !== change.serverVersion) {
              // Conflict detected
              conflicts[change.itemId] = {
                id: existing.id,
                data: existing,
                version: existing.version,
                updatedAt: existing.updatedAt
              };
            } else {
              // No conflict, save
              const version = Date.now().toString();
              await collection.updateOne(
                { id: change.itemId },
                { 
                  $set: { 
                    ...change.data, 
                    version,
                    updatedAt: new Date().toISOString()
                  } 
                },
                { upsert: true }
              );
              
              syncedItems[change.itemId] = version;
            }
            break;
            
          case 'delete':
            await collection.deleteOne({ id: change.itemId });
            syncedItems[change.itemId] = 'deleted';
            break;
        }
      } catch (error) {
        errors[change.itemId] = error.message;
      }
    }
    
    // Delta sync: get changes since lastSyncTime
    if (lastSyncTime) {
      for (const collectionName of ['todos', 'notes']) {
        const collection = db.collection(collectionName);
        const changes = await collection.find({
          updatedAt: { $gt: lastSyncTime }
        }).toArray();
        
        for (const doc of changes) {
          serverChanges.push({
            collection: collectionName,
            id: doc.id,
            data: doc,
            updatedAt: doc.updatedAt,
            _deleted: doc._deleted || false
          });
        }
      }
    }
    
    res.json({
      syncedItems,
      conflicts,
      errors,
      serverTime: new Date().toISOString(),
      serverChanges
    });
    
  } finally {
    await db.close();
  }
});

app.listen(3000, () => {
  console.log('Sync server running on port 3000');
});
```

### Python + Flask + PostgreSQL

```python
from flask import Flask, request, jsonify
from datetime import datetime
import psycopg2

app = Flask(__name__)

@app.route('/sync', methods=['POST'])
def sync():
    data = request.json
    changes = data.get('changes', [])
    last_sync_time = data.get('lastSyncTime')
    
    synced_items = {}
    conflicts = {}
    errors = {}
    server_changes = []
    
    conn = psycopg2.connect(
        host=os.environ['DB_HOST'],
        database=os.environ['DB_NAME'],
        user=os.environ['DB_USER'],
        password=os.environ['DB_PASS']
    )
    
    try:
        cursor = conn.cursor()
        
        for change in changes:
            try:
                collection = change['collection']
                item_id = change['itemId']
                change_type = change['changeType']
                item_data = change['data']
                
                if change_type in ['create', 'update']:
                    # Check for conflicts
                    cursor.execute(
                        f"SELECT * FROM {collection} WHERE id = %s",
                        (item_id,)
                    )
                    existing = cursor.fetchone()
                    
                    if existing and existing['version'] != change.get('serverVersion'):
                        # Conflict
                        conflicts[item_id] = {
                            'id': existing['id'],
                            'data': dict(existing),
                            'version': existing['version'],
                            'updatedAt': existing['updated_at'].isoformat()
                        }
                    else:
                        # No conflict, save
                        version = str(int(datetime.now().timestamp() * 1000))
                        
                        cursor.execute(
                            f"""
                            INSERT INTO {collection} (id, data, version, updated_at)
                            VALUES (%s, %s, %s, %s)
                            ON CONFLICT (id) DO UPDATE
                            SET data = %s, version = %s, updated_at = %s
                            """,
                            (item_id, item_data, version, datetime.now(),
                             item_data, version, datetime.now())
                        )
                        
                        synced_items[item_id] = version
                        
                elif change_type == 'delete':
                    cursor.execute(
                        f"DELETE FROM {collection} WHERE id = %s",
                        (item_id,)
                    )
                    synced_items[item_id] = 'deleted'
                    
            except Exception as e:
                errors[item_id] = str(e)
        
        # Delta sync
        if last_sync_time:
            for table in ['todos', 'notes']:
                cursor.execute(
                    f"""
                    SELECT * FROM {table}
                    WHERE updated_at > %s
                    """,
                    (datetime.fromisoformat(last_sync_time),)
                )
                
                for row in cursor.fetchall():
                    server_changes.append({
                        'collection': table,
                        'id': row['id'],
                        'data': dict(row),
                        'updatedAt': row['updated_at'].isoformat(),
                        '_deleted': row.get('deleted', False)
                    })
        
        conn.commit()
        
        return jsonify({
            'syncedItems': synced_items,
            'conflicts': conflicts,
            'errors': errors,
            'serverTime': datetime.now().isoformat(),
            'serverChanges': server_changes
        })
        
    finally:
        cursor.close()
        conn.close()

if __name__ == '__main__':
    app.run(debug=True)
```

### PHP + Laravel

```php
<?php

namespace App\Http\Controllers;

use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Carbon\Carbon;

class SyncController extends Controller
{
    public function sync(Request $request)
    {
        $changes = $request->input('changes', []);
        $lastSyncTime = $request->input('lastSyncTime');
        
        $syncedItems = [];
        $conflicts = [];
        $errors = [];
        $serverChanges = [];
        
        foreach ($changes as $change) {
            try {
                $collection = $change['collection'];
                $itemId = $change['itemId'];
                $changeType = $change['changeType'];
                $data = $change['data'];
                
                if (in_array($changeType, ['create', 'update'])) {
                    // Check for conflicts
                    $existing = DB::table($collection)
                        ->where('id', $itemId)
                        ->first();
                    
                    if ($existing && $existing->version !== ($change['serverVersion'] ?? null)) {
                        // Conflict
                        $conflicts[$itemId] = [
                            'id' => $existing->id,
                            'data' => $existing,
                            'version' => $existing->version,
                            'updatedAt' => $existing->updated_at
                        ];
                    } else {
                        // No conflict, save
                        $version = (string) (Carbon::now()->timestamp * 1000);
                        
                        DB::table($collection)->updateOrInsert(
                            ['id' => $itemId],
                            array_merge($data, [
                                'version' => $version,
                                'updated_at' => Carbon::now()
                            ])
                        );
                        
                        $syncedItems[$itemId] = $version;
                    }
                } elseif ($changeType === 'delete') {
                    DB::table($collection)->where('id', $itemId)->delete();
                    $syncedItems[$itemId] = 'deleted';
                }
                
            } catch (\Exception $e) {
                $errors[$itemId] = $e->getMessage();
            }
        }
        
        // Delta sync
        if ($lastSyncTime) {
            foreach (['todos', 'notes'] as $table) {
                $changes = DB::table($table)
                    ->where('updated_at', '>', Carbon::parse($lastSyncTime))
                    ->get();
                
                foreach ($changes as $row) {
                    $serverChanges[] = [
                        'collection' => $table,
                        'id' => $row->id,
                        'data' => $row,
                        'updatedAt' => $row->updated_at,
                        '_deleted' => $row->deleted ?? false
                    ];
                }
            }
        }
        
        return response()->json([
            'syncedItems' => $syncedItems,
            'conflicts' => $conflicts,
            'errors' => $errors,
            'serverTime' => Carbon::now()->toIso8601String(),
            'serverChanges' => $serverChanges
        ]);
    }
}
```

## Optional Endpoints

### GET /health

Health check endpoint for connection testing.

```javascript
app.get('/health', (req, res) => {
  res.json({ status: 'ok', timestamp: new Date().toISOString() });
});
```

### GET /:collection/:id

Fetch a single item.

```javascript
app.get('/:collection/:id', async (req, res) => {
  const { collection, id } = req.params;
  const item = await db.collection(collection).findOne({ id });
  
  if (item) {
    res.json(item);
  } else {
    res.status(404).json({ error: 'Not found' });
  }
});
```

### GET /:collection

Fetch all items in a collection.

```javascript
app.get('/:collection', async (req, res) => {
  const { collection } = req.params;
  const since = req.query.since;
  
  let query = {};
  if (since) {
    query.updatedAt = { $gt: since };
  }
  
  const items = await db.collection(collection).find(query).toArray();
  res.json({ items });
});
```

## Conflict Detection

To detect conflicts, you need to track versions:

1. When saving an item, generate a version (timestamp, UUID, or incremental)
2. Return the version in sync response
3. Client stores the version
4. On next sync, client sends the version it knows
5. Server compares with current version
6. If different, it's a conflict

```javascript
// Generate version
const version = Date.now().toString(); // or use UUID

// Check conflict
if (existing && existing.version !== clientVersion) {
  // Conflict!
}
```

## Delta Sync

For efficient syncing, only send changes since last sync:

```javascript
if (lastSyncTime) {
  // Find all changes after lastSyncTime
  const changes = await db.collection('todos').find({
    updatedAt: { $gt: new Date(lastSyncTime) }
  }).toArray();
  
  // Add to serverChanges
  serverChanges.push(...changes);
}
```

## Security Considerations

### Authentication

Always require authentication:

```javascript
const authenticateToken = (req, res, next) => {
  const token = req.headers['authorization']?.split(' ')[1];
  
  if (!token) {
    return res.status(401).json({ error: 'No token' });
  }
  
  jwt.verify(token, process.env.JWT_SECRET, (err, user) => {
    if (err) {
      return res.status(403).json({ error: 'Invalid token' });
    }
    req.user = user;
    next();
  });
};

app.post('/sync', authenticateToken, syncHandler);
```

### User Isolation

Ensure users only sync their own data:

```javascript
// Add user_id filter
const existing = await collection.findOne({
  id: change.itemId,
  user_id: req.user.id  // Important!
});
```

### Rate Limiting

Prevent abuse:

```javascript
const rateLimit = require('express-rate-limit');

const limiter = rateLimit({
  windowMs: 1 * 60 * 1000, // 1 minute
  max: 10 // 10 requests per minute
});

app.post('/sync', limiter, syncHandler);
```

### Input Validation

Validate all inputs:

```javascript
const { body, validationResult } = require('express-validator');

app.post('/sync', [
  body('changes').isArray(),
  body('changes.*.collection').isString(),
  body('changes.*.itemId').isString(),
  body('changes.*.changeType').isIn(['create', 'update', 'delete']),
], (req, res) => {
  const errors = validationResult(req);
  if (!errors.isEmpty()) {
    return res.status(400).json({ errors: errors.array() });
  }
  
  // Process sync...
});
```

## Testing Your Backend

Use this curl command to test:

```bash
curl -X POST http://localhost:3000/sync \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer YOUR_TOKEN" \
  -d '{
    "changes": [{
      "id": "test-1",
      "collection": "todos",
      "itemId": "123",
      "changeType": "create",
      "data": {
        "id": "123",
        "title": "Test Todo",
        "completed": false
      },
      "createdAt": "2024-01-01T00:00:00.000Z",
      "updatedAt": "2024-01-01T00:00:00.000Z"
    }]
  }'
```

Expected response:

```json
{
  "syncedItems": {
    "123": "v1"
  },
  "conflicts": {},
  "errors": {},
  "serverTime": "2024-01-01T00:00:00.000Z",
  "serverChanges": []
}
```

## Performance Tips

1. **Use indexes**: Index `id`, `user_id`, `updated_at` columns
2. **Batch operations**: Process multiple changes in one transaction
3. **Connection pooling**: Reuse database connections
4. **Caching**: Cache frequently accessed data
5. **Compression**: Enable gzip compression for responses
6. **Pagination**: Limit serverChanges to reasonable size
7. **Async processing**: For large syncs, use background jobs

## Monitoring

Log important sync events:

```javascript
console.log({
  event: 'sync',
  user: req.user.id,
  changesCount: changes.length,
  syncedCount: Object.keys(syncedItems).length,
  conflictsCount: Object.keys(conflicts).length,
  errorsCount: Object.keys(errors).length,
  duration: Date.now() - startTime
});
```

Track metrics:
- Sync requests per minute
- Average sync duration
- Conflict rate
- Error rate
- Data throughput

## Troubleshooting

### High Conflict Rate
- Review conflict resolution strategy
- Check if timestamps are accurate
- Consider using version vectors

### Slow Syncs
- Add database indexes
- Reduce batch size
- Implement pagination
- Use delta sync

### High Error Rate
- Check error messages
- Validate input data
- Review server logs
- Check database constraints

## Next Steps

1. Implement the `/sync` endpoint
2. Add authentication
3. Test with curl
4. Connect from Flutter app
5. Monitor and optimize

For more help, see the main README.md or open an issue on GitHub.
