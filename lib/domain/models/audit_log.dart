/// Immutable audit trail entry recorded for all admin changes and corrections.
class AuditLog {
  const AuditLog({
    required this.id,
    required this.actorId,
    required this.actorName,
    required this.actionType,
    required this.targetTable,
    required this.targetId,
    required this.summary,
    required this.createdAt,
    this.oldValueJson,
    this.newValueJson,
    this.reason,
  });

  final String id;
  final String actorId;
  final String actorName;
  final String actionType;
  final String targetTable;
  final String targetId;
  final String summary;
  final String? oldValueJson;
  final String? newValueJson;
  final String? reason;
  final DateTime createdAt;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'actor_id': actorId,
      'actor_name': actorName,
      'action_type': actionType,
      'target_table': targetTable,
      'target_id': targetId,
      'summary': summary,
      'old_value_json': oldValueJson,
      'new_value_json': newValueJson,
      'reason': reason,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory AuditLog.fromMap(Map<String, Object?> map) {
    return AuditLog(
      id: map['id'] as String,
      actorId: map['actor_id'] as String,
      actorName: map['actor_name'] as String,
      actionType: map['action_type'] as String,
      targetTable: map['target_table'] as String,
      targetId: map['target_id'] as String,
      summary: map['summary'] as String,
      oldValueJson: map['old_value_json'] as String?,
      newValueJson: map['new_value_json'] as String?,
      reason: map['reason'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}
