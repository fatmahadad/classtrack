import 'package:flutter/foundation.dart';
import '../models/classroom.dart';
import '../services/classroom_repository.dart';

class ClassroomProvider extends ChangeNotifier {
  ClassroomProvider(this.repository);
  final ClassroomRepository repository;
  List<Classroom> classes = [];
  bool loading = false;
  String? error;
  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      classes = await repository.getClasses();
    } catch (_) {
      error =
          'We could not load your classes. Check your connection and try again.';
    }
    loading = false;
    notifyListeners();
  }
}
