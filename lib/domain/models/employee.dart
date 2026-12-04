/// Roles supported by Attendence Mark for role-based access control.
enum UserRole {
  admin('admin'),
  employee('employee');

  const UserRole(this.value);
  final String value;

  static UserRole fromValue(String value) {
    return UserRole.values.firstWhere(
      (role) => role.value == value,
      orElse: () => UserRole.employee,
    );
  }
}

/// Represents an employee or administrator account.
class Employee {
  const Employee({
    required this.id,
    required this.employeeCode,
    required this.fullName,
    this.email = '',
    this.phone = '',
    this.address = '',
    required this.department,
    required this.designation,
    required this.role,
    required this.joinedDate,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
    this.photoPath,
    this.syncStatus = 'pending',
  });

  final String id;
  final String employeeCode;
  final String fullName;
  final String email;
  final String phone;
  final String address;
  final String department;
  final String designation;
  final UserRole role;
  final String? photoPath;
  final DateTime joinedDate;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String syncStatus;

  bool get isAdmin => role == UserRole.admin;

  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return 'EM';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Employee copyWith({
    String? id,
    String? employeeCode,
    String? fullName,
    String? email,
    String? phone,
    String? address,
    String? department,
    String? designation,
    UserRole? role,
    String? photoPath,
    bool clearPhotoPath = false,
    DateTime? joinedDate,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? syncStatus,
  }) {
    return Employee(
      id: id ?? this.id,
      employeeCode: employeeCode ?? this.employeeCode,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      department: department ?? this.department,
      designation: designation ?? this.designation,
      role: role ?? this.role,
      photoPath: clearPhotoPath ? null : (photoPath ?? this.photoPath),
      joinedDate: joinedDate ?? this.joinedDate,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'employee_code': employeeCode,
      'full_name': fullName,
      'email': email,
      'phone': phone,
      'address': address,
      'department': department,
      'designation': designation,
      'role': role.value,
      'photo_path': photoPath,
      'joined_date': joinedDate.toIso8601String().substring(0, 10),
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'sync_status': syncStatus,
    };
  }

  factory Employee.fromMap(Map<String, Object?> map) {
    return Employee(
      id: map['id'] as String,
      employeeCode: map['employee_code'] as String,
      fullName: map['full_name'] as String,
      email: (map['email'] as String?) ?? '',
      phone: (map['phone'] as String?) ?? '',
      address: (map['address'] as String?) ?? '',
      department: (map['department'] as String?) ?? 'General',
      designation: (map['designation'] as String?) ?? 'Staff',
      role: UserRole.fromValue((map['role'] as String?) ?? 'employee'),
      photoPath: map['photo_path'] as String?,
      joinedDate: DateTime.parse(map['joined_date'] as String),
      isActive: ((map['is_active'] as int?) ?? 1) == 1,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      syncStatus: (map['sync_status'] as String?) ?? 'synced',
    );
  }
}
