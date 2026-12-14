import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/classroom.dart';

class ClassroomRepository {
  ClassroomRepository({required this.firebaseReady});
  final bool firebaseReady;
  Future<List<Classroom>> getClasses() async {
    if (firebaseReady) {
      final snapshot =
          await FirebaseFirestore.instance.collection('classrooms').get();
      return snapshot.docs
          .map((d) => Classroom(
              id: d.id,
              name: d.data()['name'] ?? 'Class',
              code: d.data()['code'] ?? '',
              teacher: d.data()['teacherName'] ?? '',
              time: d.data()['time'] ?? '',
              color: 0xFF1E4FD8))
          .toList();
    }
    return const [];
  }

  Future<void> markAttendance(String classId,
      {double? latitude, double? longitude}) async {
    if (firebaseReady) {
      await FirebaseFirestore.instance.collection('attendance').add({
        'classId': classId,
        'createdAt': FieldValue.serverTimestamp(),
        'latitude': latitude,
        'longitude': longitude
      });
    } else {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before recording attendance.');
    }
  }
}
