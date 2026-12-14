# ClassTrack

ClassTrack is a responsive Material 3 Flutter app for classroom attendance and quizzes, with teacher and student experiences.

## Run

```sh
flutter pub get
flutter run
```

Without Firebase platform configuration, the sign-in and registration screens run in demo mode. Use any valid email and a password of at least six characters; for a teacher demo sign-in, include `teacher` in the email. When Firebase is configured, sign-in uses Firebase Authentication and reads `users/{uid}` from Cloud Firestore. Registration creates the Auth user and profile document with `name`, `email`, `role` (`teacher` or `student`), and student `studentId`.

Configure Firebase for each target using FlutterFire (`flutterfire configure`) and initialize with the generated platform options. The current bootstrap attempts default Firebase initialization and falls back to the local demo service if no platform options are present.

## Firestore starting points

- `users/{uid}`: `name`, `email`, `role`, `studentId` (students)
- `classrooms/{classId}`: `name`, `code`, `teacherName`, `time`
- `attendance/{attendanceId}`: `classId`, `createdAt`, `latitude`, `longitude`
- `classrooms/{classId}` teacher fields: `name`, `semester`, `joinCode`, `studentCount`, `ownerId`
- `classrooms/{classId}/students/{studentDoc}`: `userId`, `name`, `studentId`, `addedAt`
- `attendance_sessions/{sessionId}`: `classId`, `className`, `mode`, `radiusMeters`, `durationMinutes`, `latitude`, `longitude`, `createdAt`, `expiresAt`, `closed`, `teacherId`, `quizId`
- `attendance_records/{recordId}`: `sessionId`, `userId`, `name`, `studentId`, `status`, `distanceMeters`, `score`, `submittedAt`
- `quizzes/{quizId}`: `classId`, `teacherId`, `questions` (five question maps with four options and `correctIndex`)

Student attendance and quiz submissions use callable Cloud Functions. Deploy callable functions with these contracts before using Firebase-backed attendance:

- `getServerTime` returns `{ serverTimeMillis }` so student countdowns can correct for device clock skew.
- `submitPunchIn` accepts `{ sessionId, latitude, longitude, accuracyMeters }` and returns `{ status, distanceMeters, message }`.
- `submitQuizAttendance` accepts `{ sessionId, answers, latitude, longitude, accuracyMeters }` and returns `{ status, score, distanceMeters, message }`.

The server should validate session expiry, enrollment, duplicate submissions, geofence distance, and quiz answers, then create an `attendance_records/{recordId}` document containing `sessionId`, `userId`, `name`, `studentId`, `className`, `mode`, `status`, `distanceMeters`, `score`, and `submittedAt`. Restrict Firestore access with security rules before production deployment.

## UI structure

- `lib/core`: theme, routing, constants, localized strings
- `lib/models`: user and classroom models
- `lib/services`: Firebase auth, Firestore repository, device location
- `lib/providers`: auth, classroom, theme, locale state
- `lib/screens`: auth, shared, teacher and student screens
- `lib/widgets`: reusable state and brand widgets
