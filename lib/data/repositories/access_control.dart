import '../../domain/models/employee.dart';

/// Exception thrown when a user attempts an action outside their RBAC permissions.
class AccessDeniedException implements Exception {
  const AccessDeniedException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Exception thrown when attempting to mark IN while an open session already exists.
class DuplicatePunchException implements Exception {
  const DuplicatePunchException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Exception thrown for invalid domain inputs or business-rule violations.
class ValidationException implements Exception {
  const ValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Enforces role-based and record-level access rules across repositories.
class AccessControlGuard {
  const AccessControlGuard._();

  static void requireAuthenticated(Employee? actor) {
    if (actor == null || !actor.isActive) {
      throw const AccessDeniedException(
        'Active authenticated session required.',
      );
    }
  }

  static void requireAdmin(Employee? actor) {
    requireAuthenticated(actor);
    if (!actor!.isAdmin) {
      throw const AccessDeniedException(
        'Administrator privileges are required for this action.',
      );
    }
  }

  static void requireSelfOrAdmin(Employee? actor, String targetEmployeeId) {
    requireAuthenticated(actor);
    if (!actor!.isAdmin && actor.id != targetEmployeeId) {
      throw const AccessDeniedException(
        'You can only access your own records.',
      );
    }
  }
}
