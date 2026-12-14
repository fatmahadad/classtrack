enum UserRole { teacher, student }

class UserProfile {
  const UserProfile(
      {required this.id,
      required this.name,
      required this.email,
      required this.role,
      this.studentId,
      this.photoUrl,
      this.notificationsEnabled = true});
  final String id, name, email;
  final UserRole role;
  final String? studentId;
  final String? photoUrl;
  final bool notificationsEnabled;

  UserProfile copyWith({
    String? photoUrl,
    bool clearPhotoUrl = false,
    bool? notificationsEnabled,
  }) =>
      UserProfile(
        id: id,
        name: name,
        email: email,
        role: role,
        studentId: studentId,
        photoUrl: clearPhotoUrl ? null : photoUrl ?? this.photoUrl,
        notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      );
  factory UserProfile.fromMap(String id, Map<String, dynamic> map) =>
      UserProfile(
          id: id,
          name: map['name'] as String? ?? 'ClassTrack user',
          email: map['email'] as String? ?? '',
          role: map['role'] == 'teacher' ? UserRole.teacher : UserRole.student,
          studentId: map['studentId'] as String?,
          photoUrl: map['photoUrl'] as String?,
          notificationsEnabled: map['notificationsEnabled'] as bool? ?? true);
}
