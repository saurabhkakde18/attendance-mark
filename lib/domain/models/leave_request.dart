/// Approval lifecycle for an employee leave application.
enum LeaveStatus {
  pending('pending', 'Pending'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected');

  const LeaveStatus(this.value, this.label);
  final String value;
  final String label;

  static LeaveStatus fromValue(String value) {
    return LeaveStatus.values.firstWhere(
      (s) => s.value == value,
      orElse: () => LeaveStatus.pending,
    );
  }
}

/// Represents a leave request spanning [startDate]..[endDate] inclusive.
class LeaveRequest {
  const LeaveRequest({
    required this.id,
    required this.employeeId,
    required this.startDate,
    required this.endDate,
    required this.totalDays,
    required this.paidDays,
    required this.unpaidDays,
    required this.reason,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.employeeName,
    this.employeeCode,
    this.reviewedBy,
    this.reviewedAt,
    this.reviewNote,
    this.syncStatus = 'pending',
  });

  final String id;
  final String employeeId;
  final String? employeeName;
  final String? employeeCode;
  final DateTime startDate;
  final DateTime endDate;
  final int totalDays;
  final int paidDays;
  final int unpaidDays;
  final String reason;
  final LeaveStatus status;
  final String? reviewedBy;
  final DateTime? reviewedAt;
  final String? reviewNote;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String syncStatus;

  LeaveRequest copyWith({
    String? id,
    String? employeeId,
    String? employeeName,
    String? employeeCode,
    DateTime? startDate,
    DateTime? endDate,
    int? totalDays,
    int? paidDays,
    int? unpaidDays,
    String? reason,
    LeaveStatus? status,
    String? reviewedBy,
    DateTime? reviewedAt,
    String? reviewNote,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? syncStatus,
  }) {
    return LeaveRequest(
      id: id ?? this.id,
      employeeId: employeeId ?? this.employeeId,
      employeeName: employeeName ?? this.employeeName,
      employeeCode: employeeCode ?? this.employeeCode,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      totalDays: totalDays ?? this.totalDays,
      paidDays: paidDays ?? this.paidDays,
      unpaidDays: unpaidDays ?? this.unpaidDays,
      reason: reason ?? this.reason,
      status: status ?? this.status,
      reviewedBy: reviewedBy ?? this.reviewedBy,
      reviewedAt: reviewedAt ?? this.reviewedAt,
      reviewNote: reviewNote ?? this.reviewNote,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'employee_id': employeeId,
      'start_date': startDate.toIso8601String().substring(0, 10),
      'end_date': endDate.toIso8601String().substring(0, 10),
      'total_days': totalDays,
      'paid_days': paidDays,
      'unpaid_days': unpaidDays,
      'reason': reason,
      'status': status.value,
      'reviewed_by': reviewedBy,
      'reviewed_at': reviewedAt?.toIso8601String(),
      'review_note': reviewNote,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'sync_status': syncStatus,
    };
  }

  factory LeaveRequest.fromMap(Map<String, Object?> map) {
    return LeaveRequest(
      id: map['id'] as String,
      employeeId: map['employee_id'] as String,
      employeeName: map['employee_name'] as String?,
      employeeCode: map['employee_code'] as String?,
      startDate: DateTime.parse(map['start_date'] as String),
      endDate: DateTime.parse(map['end_date'] as String),
      totalDays: (map['total_days'] as int?) ?? 1,
      paidDays: (map['paid_days'] as int?) ?? 0,
      unpaidDays: (map['unpaid_days'] as int?) ?? 0,
      reason: (map['reason'] as String?) ?? '',
      status: LeaveStatus.fromValue((map['status'] as String?) ?? 'pending'),
      reviewedBy: map['reviewed_by'] as String?,
      reviewedAt: map['reviewed_at'] != null
          ? DateTime.parse(map['reviewed_at'] as String)
          : null,
      reviewNote: map['review_note'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      syncStatus: (map['sync_status'] as String?) ?? 'synced',
    );
  }
}
