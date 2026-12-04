/// Public or company-declared holiday displayed in orange on the calendar.
class Holiday {
  const Holiday({
    required this.id,
    required this.holidayDate,
    required this.title,
    this.description = '',
    required this.updatedAt,
    this.syncStatus = 'pending',
  });

  final String id;

  /// Date in `YYYY-MM-DD` format.
  final String holidayDate;
  final String title;
  final String description;
  final DateTime updatedAt;
  final String syncStatus;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'holiday_date': holidayDate,
      'title': title,
      'description': description,
      'updated_at': updatedAt.toIso8601String(),
      'sync_status': syncStatus,
    };
  }

  factory Holiday.fromMap(Map<String, Object?> map) {
    return Holiday(
      id: map['id'] as String,
      holidayDate: map['holiday_date'] as String,
      title: map['title'] as String,
      description: (map['description'] as String?) ?? '',
      updatedAt: DateTime.parse(map['updated_at'] as String),
      syncStatus: (map['sync_status'] as String?) ?? 'synced',
    );
  }
}
