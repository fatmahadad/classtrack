import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../models/student_models.dart';
import '../services/location_service.dart';
import '../services/student_repository.dart';

/// Coordinates location and trusted attendance calls for the student screen.
class StudentAttendanceProvider extends ChangeNotifier {
  StudentAttendanceProvider({
    required LocationService locationService,
    required StudentRepository repository,
  })  : _locationService = locationService,
        _repository = repository;

  final LocationService _locationService;
  final StudentRepository _repository;

  Position? position;
  String? locationError;
  bool gettingLocation = false;
  bool submitting = false;

  Future<Position?> refreshLocation() async {
    gettingLocation = true;
    locationError = null;
    notifyListeners();
    try {
      position = await _locationService.getCurrentPosition();
      return position;
    } catch (error) {
      position = null;
      locationError = error.toString().replaceFirst('Exception: ', '');
      return null;
    } finally {
      gettingLocation = false;
      notifyListeners();
    }
  }

  Future<StudentAttendanceOutcome> submitPunchIn(String sessionId) async {
    final currentPosition = position;
    if (currentPosition == null) {
      return StudentAttendanceOutcome(
        status: 'rejected',
        message: locationError ?? 'Get your location before punching in.',
      );
    }
    submitting = true;
    notifyListeners();
    try {
      return await _repository.submitPunchIn(
        sessionId: sessionId,
        position: currentPosition,
      );
    } finally {
      submitting = false;
      notifyListeners();
    }
  }

  Future<StudentAttendanceOutcome> submitQuiz(
    String sessionId,
    List<Object?> answers, {
    bool expired = false,
  }) async {
    final currentPosition = position;
    if (currentPosition == null) {
      return StudentAttendanceOutcome(
        status: 'rejected',
        message: locationError ?? 'Location is unavailable.',
      );
    }
    submitting = true;
    notifyListeners();
    try {
      return await _repository.submitQuiz(
        sessionId: sessionId,
        answers: List<Object?>.unmodifiable(answers),
        position: currentPosition,
        expired: expired,
      );
    } finally {
      submitting = false;
      notifyListeners();
    }
  }
}
