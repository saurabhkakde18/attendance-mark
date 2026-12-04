/// Queued offline mutation waiting for internet synchronization.
class SyncRecord {
  const SyncRecord({
    required this.id,
    required this.entityTable,
    required this.entityId,
    required this.operation,
    required this.payloadJson,
    required this.status,
    required this.attempts,
    required this.createdAt,
    this.lastError,
    this.syncedAt,
  });

  final String id;
  final String entityTable;
  final String entityId;
  final String operation;
  final String payloadJson;
  final String status;
  final int attempts;
  final String? lastError;
  final DateTime createdAt;
  final DateTime? syncedAt;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'entity_table': entityTable,
      'entity_id': entityId,
      'operation': operation,
      'payload_json': payloadJson,
      'status': status,
      'attempts': attempts,
      'last_error': lastError,
      'created_at': createdAt.toIso8601String(),
      'synced_at': syncedAt?.toIso8601String(),
    };
  }

  factory SyncRecord.fromMap(Map<String, Object?> map) {
    return SyncRecord(
      id: map['id'] as String,
      entityTable: map['entity_table'] as String,
      entityId: map['entity_id'] as String,
      operation: map['operation'] as String,
      payloadJson: map['payload_json'] as String,
      status: (map['status'] as String?) ?? 'pending',
      attempts: (map['attempts'] as int?) ?? 0,
      lastError: map['last_error'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      syncedAt: map['synced_at'] != null
          ? DateTime.parse(map['synced_at'] as String)
          : null,
    );
  }
}
