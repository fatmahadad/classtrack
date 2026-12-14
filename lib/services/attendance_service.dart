import 'package:geolocator/geolocator.dart';
import 'classroom_repository.dart';

/// Attendance boundary for the UI. The repository implementation can be
/// swapped for a callable Cloud Function without changing screen code.
class AttendanceService {
  AttendanceService(this._repository);
  final ClassroomRepository _repository;

  Future<void> checkIn(String classId, Position position) =>
      _repository.markAttendance(
        classId,
        latitude: position.latitude,
        longitude: position.longitude,
      );
}
