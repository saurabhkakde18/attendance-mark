/// Represents a single IN/OUT punch session for an employee.
class AttendanceSession {
  const AttendanceSession({
    required this.id,
    required this.employeeId,
    required this.workDate,
    required this.inTime,
    required this.createdAt,
    required this.updatedAt,
    this.outTime,
    this.durationSeconds = 0,
    this.isManualCorrection = false,
    this.notes,
    this.syncStatus = 'pending',
  });

  final String id;
  final String employeeId;

  /// Local calendar date key in `YYYY-MM-DD` format.
  final String workDate;
  final DateTime inTime;
  final DateTime? outTime;
  final int durationSeconds;
  final bool isManualCorrection;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String syncStatus;

  bool get isOpen => outTime == null;

  /// Returns exact seconds worked for this session as of [referenceNow].
  int effectiveDurationSeconds([DateTime? referenceNow]) {
    if (outTime != null) {
      return durationSeconds > 0
          ? durationSeconds
          : outTime!.difference(inTime).inSeconds.clamp(0, 86400 * 7);
    }
    final now = referenceNow ?? DateTime.now();
    return now.difference(inTime).inSeconds.clamp(0, 86400 * 7);
  }

  AttendanceSession copyWith({
    String? id,
    String? employeeId,
    String? workDate,
    DateTime? inTime,
    DateTime? outTime,
    bool clearOutTime = false,
    int? durationSeconds,
    bool? isManualCorrection,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? syncStatus,
  }) {
    return AttendanceSession(
      id: id ?? this.id,
      employeeId: employeeId ?? this.employeeId,
      workDate: workDate ?? this.workDate,
      inTime: inTime ?? this.inTime,
      outTime: clearOutTime ? null : (outTime ?? this.outTime),
      durationSeconds: durationSeconds ?? this.durationSeconds,
      isManualCorrection: isManualCorrection ?? this.isManualCorrection,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'employee_id': employeeId,
      'work_date': workDate,
      'in_time': inTime.toIso8601String(),
      'out_time': outTime?.toIso8601String(),
      'duration_seconds': durationSeconds,
      'is_manual_correction': isManualCorrection ? 1 : 0,
      'notes': notes,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'sync_status': syncStatus,
    };
  }

  factory AttendanceSession.fromMap(Map<String, Object?> map) {
    return AttendanceSession(
      id: map['id'] as String,
      employeeId: map['employee_id'] as String,
      workDate: map['work_date'] as String,
      inTime: DateTime.parse(map['in_time'] as String),
      outTime: map['out_time'] != null
          ? DateTime.parse(map['out_time'] as String)
          : null,
      durationSeconds: (map['duration_seconds'] as int?) ?? 0,
      isManualCorrection: ((map['is_manual_correction'] as int?) ?? 0) == 1,
      notes: map['notes'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      syncStatus: (map['sync_status'] as String?) ?? 'synced',
    );
  }
}
