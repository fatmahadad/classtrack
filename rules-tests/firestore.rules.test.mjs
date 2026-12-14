import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { after, before, beforeEach, test } from 'node:test';

const require = createRequire(import.meta.url);
const {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} = require('@firebase/rules-unit-testing');
const {
  arrayUnion,
  collection,
  deleteDoc,
  deleteField,
  doc,
  getDoc,
  getDocs,
  increment,
  limit,
  runTransaction,
  setDoc,
  updateDoc,
  writeBatch,
  query,
  where,
} = require('firebase/firestore');

const PROJECT_ID = 'demo-classtrack';
const EMULATOR_HOST = '127.0.0.1';
const EMULATOR_PORT = 8080;
const here = path.dirname(fileURLToPath(import.meta.url));
const rules = fs.readFileSync(path.resolve(here, '../firestore.rules'), 'utf8');

let testEnv;

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      host: EMULATOR_HOST,
      port: EMULATOR_PORT,
      rules,
    },
  });
});

after(async () => {
  await testEnv?.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await seedFixtures();
});

async function seedFixtures() {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const fixtures = [
      ['users/teacher-a', { name: 'Teacher A', role: 'teacher' }],
      ['users/teacher-b', { name: 'Teacher B', role: 'teacher' }],
      ['users/student-a', {
        name: 'Student A',
        role: 'student',
        studentId: 'S100',
        notificationsEnabled: false,
      }],
      ['users/student-b', {
        name: 'Student B',
        role: 'student',
        studentId: 'S200',
      }],
      ['users/student-no-id', { name: 'Student Without ID', role: 'student' }],
      ['classrooms/class-a', {
        name: 'Class A',
        ownerId: 'teacher-a',
        studentCount: 1,
      }],
      ['classrooms/class-b', {
        name: 'Class B',
        ownerId: 'teacher-b',
        studentCount: 0,
      }],
      ['classrooms/class-a/students/S100', {
        studentId: 'S100',
        name: 'Allowed Student A',
        status: 'allowed',
      }],
      ['classrooms/class-a/students/S200', {
        studentId: 'S200',
        userId: 'student-b',
        name: 'Student B',
        status: 'allowed',
      }],
      ['classrooms/class-a/students/S300', {
        studentId: 'S300',
        name: 'Pending Student',
        status: 'pending',
      }],
      ['classrooms/class-a/students/teacher-managed', {
        studentId: 'S400',
        name: 'Roster Managed By Teacher',
        status: 'allowed',
      }],
      ['quizzes/quiz-a', {
        classId: 'class-a',
        teacherId: 'teacher-a',
        title: 'Quiz A',
      }],
      ['quizzes/quiz-b', {
        classId: 'class-b',
        teacherId: 'teacher-b',
        title: 'Quiz B',
      }],
      ['attendance_sessions/session-a', {
        classId: 'class-a',
        teacherId: 'teacher-a',
        status: 'active',
      }],
      ['attendance_sessions/session-b', {
        classId: 'class-b',
        teacherId: 'teacher-b',
        status: 'active',
      }],
      ['attendance_records/record-a', {
        userId: 'student-a',
        sessionId: 'session-a',
        status: 'present',
      }],
      ['attendance_records/record-b', {
        userId: 'student-b',
        sessionId: 'session-a',
        status: 'present',
      }],
      ['attendance_attempts/session-a_student-a', {
        userId: 'student-a',
        sessionId: 'session-a',
        classId: 'class-a',
        status: 'rejected',
      }],
    ];

    for (const [documentPath, data] of fixtures) {
      await setDoc(doc(db, documentPath), data);
    }
  });
}

function studentA() {
  return testEnv.authenticatedContext('student-a').firestore();
}

function studentB() {
  return testEnv.authenticatedContext('student-b').firestore();
}

function studentWithoutId() {
  return testEnv.authenticatedContext('student-no-id').firestore();
}

function teacherA() {
  return testEnv.authenticatedContext('teacher-a').firestore();
}

function teacherB() {
  return testEnv.authenticatedContext('teacher-b').firestore();
}

test('userCanReadOwnProfileButNotAnotherUsersProfile', async () => {
  const db = studentA();
  await assertSucceeds(getDoc(doc(db, 'users/student-a')));
  await assertFails(getDoc(doc(db, 'users/student-b')));
});

test('userCannotAddChangeOrDeleteStudentId', async () => {
  const db = studentA();
  await assertFails(updateDoc(doc(db, 'users/student-a'), { studentId: 'S999' }));
  await assertFails(updateDoc(doc(db, 'users/student-a'), { studentId: deleteField() }));
  await assertFails(updateDoc(doc(studentWithoutId(), 'users/student-no-id'), {
    studentId: 'S300',
  }));
});

test('userCannotChangeRole', async () => {
  await assertFails(updateDoc(doc(studentA(), 'users/student-a'), { role: 'teacher' }));
  await assertFails(updateDoc(doc(teacherA(), 'users/teacher-a'), { role: 'student' }));
});

test('userCanUpdateNotificationsTokensAndArchiveFields', async () => {
  const db = studentA();
  await assertSucceeds(updateDoc(doc(db, 'users/student-a'), {
    notificationsEnabled: true,
    fcmTokens: arrayUnion('rules-test-token'),
    archivedClassIds: ['class-a'],
    removedClassIds: ['class-b'],
    archivedSessionIds: ['session-a'],
    restoredSessionIds: ['session-b'],
    archivedAttendanceRecordIds: ['record-a'],
  }));

  const profile = await getDoc(doc(db, 'users/student-a'));
  assert.equal(profile.data().notificationsEnabled, true);
  assert.deepEqual(profile.data().fcmTokens, ['rules-test-token']);
  assert.deepEqual(profile.data().archivedClassIds, ['class-a']);
  assert.deepEqual(profile.data().removedClassIds, ['class-b']);
  assert.deepEqual(profile.data().archivedSessionIds, ['session-a']);
  assert.deepEqual(profile.data().restoredSessionIds, ['session-b']);
  assert.deepEqual(profile.data().archivedAttendanceRecordIds, ['record-a']);
});

test('userCannotUpdateAnotherUsersProfile', async () => {
  await assertFails(updateDoc(doc(studentA(), 'users/student-b'), {
    notificationsEnabled: true,
  }));
});

test('pendingAttendanceDeleteRequestPersistsPerUserAndSurvivesNewClientContext', async () => {
  const pendingRequest = {
    userId: 'student-a',
    recordId: 'session-a_student-a',
    requestId: 'delete-request-000000000001',
  };
  await assertSucceeds(updateDoc(doc(studentA(), 'users/student-a'), {
    pendingAttendanceDeleteRequests: {
      'session-a_student-a': pendingRequest,
    },
  }));

  // A fresh authenticated context models a restarted client reading the
  // durable request state from the user's Firestore profile.
  const restartedClient = studentA();
  const profile = await getDoc(doc(restartedClient, 'users/student-a'));
  assert.equal(
    profile.data().pendingAttendanceDeleteRequests['session-a_student-a'].requestId,
    pendingRequest.requestId,
  );
  await assertFails(getDoc(doc(studentB(), 'users/student-a')));
  await assertFails(updateDoc(doc(studentB(), 'users/student-b'), {
    pendingAttendanceDeleteRequests: {
      'session-a_student-a': pendingRequest,
    },
  }));
});

test('selfRegistrationAllowsStudentButRejectsTeacher', async () => {
  const studentDb = testEnv.authenticatedContext('new-student').firestore();
  const teacherDb = testEnv.authenticatedContext('new-teacher').firestore();
  await assertSucceeds(setDoc(doc(studentDb, 'users/new-student'), {
    role: 'student',
    studentId: 'NEW-1',
  }));
  await assertFails(setDoc(doc(teacherDb, 'users/new-teacher'), {
    role: 'teacher',
  }));
});

test('adminProvisionedTeacherCanReadProfileAndUseTeacherPermissions', async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'users/admin-teacher'), {
      name: 'Admin Provisioned Teacher',
      role: 'teacher',
    });
  });

  const db = testEnv.authenticatedContext('admin-teacher').firestore();
  await assertSucceeds(getDoc(doc(db, 'users/admin-teacher')));
  await assertSucceeds(setDoc(doc(db, 'classrooms/admin-created-class'), {
    ownerId: 'admin-teacher',
    name: 'Admin Created Class',
    studentCount: 0,
  }));
});

test('teacherCanCreateClassOnlyWithZeroCountAndNoMutationMarker', async () => {
  const db = teacherA();
  await assertSucceeds(setDoc(doc(db, 'classrooms/new-zero-count'), {
    ownerId: 'teacher-a',
    name: 'Zero Count Class',
    semester: 'Fall',
    joinCode: 'ZERO01',
    studentCount: 0,
  }));
  await assertFails(setDoc(doc(db, 'classrooms/new-fabricated-count'), {
    ownerId: 'teacher-a',
    name: 'Fabricated Count Class',
    studentCount: 4,
  }));
  await assertFails(setDoc(doc(db, 'classrooms/new-fabricated-marker'), {
    ownerId: 'teacher-a',
    name: 'Fabricated Marker Class',
    studentCount: 0,
    studentCountMutation: {
      action: 'join',
      rosterId: 'S100',
      userId: 'teacher-a',
    },
  }));
  await assertFails(setDoc(doc(db, 'classrooms/new-fabricated-deletion-state'), {
    ownerId: 'teacher-a',
    studentCount: 0,
    deleting: false,
    deletionJobId: 'fake-job',
  }));
});

test('unauthenticatedUserCannotReadProtectedDocuments', async () => {
  const db = testEnv.unauthenticatedContext().firestore();
  const paths = [
    'users/student-a',
    'classrooms/class-a',
    'classrooms/class-a/students/S100',
    'quizzes/quiz-a',
    'attendance_sessions/session-a',
    'attendance_records/record-a',
  ];

  for (const documentPath of paths) {
    await assertFails(getDoc(doc(db, documentPath)), `${documentPath} must be protected`);
  }
});

test('studentCanReadOwnAllowedRosterButNotAnotherStudentsRoster', async () => {
  const db = studentA();
  await assertSucceeds(getDoc(doc(db, 'classrooms/class-a/students/S100')));
  await assertFails(getDoc(doc(db, 'classrooms/class-a/students/S200')));
});

async function linkStudentAToOwnRoster(db = studentA()) {
  const rosterRef = doc(db, 'classrooms/class-a/students/S100');
  const classRef = doc(db, 'classrooms/class-a');
  return runTransaction(db, async (transaction) => {
    await transaction.get(rosterRef);
    await transaction.get(classRef);
    transaction.update(rosterRef, {
      userId: 'student-a',
      name: 'Student A',
    });
    transaction.update(classRef, {
      studentCount: increment(1),
      studentCountMutation: {
        action: 'join',
        rosterId: 'S100',
        userId: 'student-a',
      },
    });
  });
}

test('studentCanLinkSelfToOwnAllowedRosterAtomically', async () => {
  await assertSucceeds(linkStudentAToOwnRoster());
});

test('studentCannotCreateRosterOrLinkAnUnallowedRoster', async () => {
  const db = studentA();
  await assertFails(setDoc(doc(db, 'classrooms/class-a/students/S999'), {
    studentId: 'S999',
    userId: 'student-a',
    status: 'allowed',
  }));
  await assertFails(updateDoc(doc(db, 'classrooms/class-a/students/S300'), {
    userId: 'student-a',
    name: 'Student A',
  }));
});

test('studentCannotModifyOrDeleteAnotherStudentsRoster', async () => {
  const db = studentA();
  await assertFails(updateDoc(doc(db, 'classrooms/class-a/students/S200'), {
    name: 'Changed by another student',
  }));
  await assertFails(deleteDoc(doc(db, 'classrooms/class-a/students/S200')));
});

test('studentCannotDeleteTheirOwnLinkedRosterWithoutDecrementingCount', async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'classrooms/class-a/students/student-a'), {
      studentId: 'S100',
      userId: 'student-a',
      status: 'allowed',
    });
  });

  await assertFails(deleteDoc(doc(studentA(), 'classrooms/class-a/students/student-a')));
});

test('ownerTeacherCanCreateUpdateAndDeleteClassRoster', async () => {
  const db = teacherA();
  await assertSucceeds(setDoc(doc(db, 'classrooms/class-a/students/S500'), {
    studentId: 'S500',
    status: 'allowed',
  }));
  await assertFails(setDoc(doc(db, 'classrooms/class-a/students/S502'), {
    studentId: 'S502',
    status: 'allowed',
    userId: 'student-b',
  }));
  await assertSucceeds(updateDoc(doc(db, 'classrooms/class-a/students/teacher-managed'), {
    status: 'removed',
  }));
  await assertSucceeds(deleteDoc(doc(db, 'classrooms/class-a/students/teacher-managed')));
});

test('otherTeacherCannotManageRosterInClassTheyDoNotOwn', async () => {
  const db = teacherB();
  await assertFails(setDoc(doc(db, 'classrooms/class-a/students/S501'), {
    studentId: 'S501',
    status: 'allowed',
  }));
  await assertFails(updateDoc(doc(db, 'classrooms/class-a/students/teacher-managed'), {
    status: 'removed',
  }));
  await assertFails(deleteDoc(doc(db, 'classrooms/class-a/students/teacher-managed')));
});

test('studentCanReadClassBeforeJoining', async () => {
  await assertSucceeds(getDoc(doc(studentA(), 'classrooms/class-b')));
});

test('studentCountIncrementsOnlyWithNewRosterEnrollment', async () => {
  const studentClassRef = doc(studentB(), 'classrooms/class-a');
  await assertFails(updateDoc(studentClassRef, {
    studentCount: increment(1),
  }));

  await assertSucceeds(linkStudentAToOwnRoster());
  await assertFails(updateDoc(studentClassRef, {
    studentCount: increment(1),
  }));

  const classroom = await getDoc(studentClassRef);
  assert.equal(classroom.data().studentCount, 2);
});

test('addingAllowedRosterDoesNotIncrementStudentCount', async () => {
  const db = teacherA();
  await assertSucceeds(setDoc(doc(db, 'classrooms/class-a/students/S500'), {
    studentId: 'S500',
    status: 'allowed',
  }));
  const classroom = await getDoc(doc(db, 'classrooms/class-a'));
  assert.equal(classroom.data().studentCount, 1);
});

test('deletingLinkedRosterAndDecrementingCountAtomicallySucceedsOnce', async () => {
  const db = teacherA();
  const batch = writeBatch(db);
  batch.delete(doc(db, 'classrooms/class-a/students/S200'));
  batch.update(doc(db, 'classrooms/class-a'), {
    studentCount: increment(-1),
    studentCountMutation: {
      action: 'remove',
      rosterId: 'S200',
      userId: 'student-b',
    },
  });
  await assertSucceeds(batch.commit());

  const duplicate = writeBatch(db);
  duplicate.delete(doc(db, 'classrooms/class-a/students/S200'));
  duplicate.update(doc(db, 'classrooms/class-a'), {
    studentCount: increment(-1),
    studentCountMutation: {
      action: 'remove',
      rosterId: 'S200',
      userId: 'student-b',
    },
  });
  await assertFails(duplicate.commit());
  const classroom = await getDoc(doc(db, 'classrooms/class-a'));
  assert.equal(classroom.data().studentCount, 0);
});

test('deletingUnlinkedRosterCannotDecreaseStudentCount', async () => {
  const db = teacherA();
  const batch = writeBatch(db);
  batch.delete(doc(db, 'classrooms/class-a/students/S100'));
  batch.update(doc(db, 'classrooms/class-a'), {
    studentCount: increment(-1),
    studentCountMutation: {
      action: 'remove',
      rosterId: 'S100',
      userId: 'student-a',
    },
  });
  await assertFails(batch.commit());
  assert.ok((await getDoc(doc(db, 'classrooms/class-a/students/S100'))).exists());
  assert.equal((await getDoc(doc(db, 'classrooms/class-a'))).data().studentCount, 1);
});

async function deleteLinkedRosterWithCount(db, classId, rosterId, userId) {
  const classRef = doc(db, `classrooms/${classId}`);
  const rosterRef = doc(db, `classrooms/${classId}/students/${rosterId}`);
  return runTransaction(db, async (transaction) => {
    const classSnapshot = await transaction.get(classRef);
    const rosterSnapshot = await transaction.get(rosterRef);
    if (!classSnapshot.exists() || !rosterSnapshot.exists()) return;
    transaction.delete(rosterRef);
    transaction.update(classRef, {
      studentCount: increment(-1),
      studentCountMutation: {
        action: 'remove',
        rosterId,
        userId,
      },
    });
  });
}

test('clientsCannotLockOrDeleteClassWhileBackendDeletionIsRequired', async () => {
  const db = teacherA();
  const classRef = doc(db, 'classrooms/class-a');
  await assertFails(updateDoc(classRef, { deleting: true }));
  await assertFails(updateDoc(classRef, { deleting: false, deletionJobId: null }));
  await assertFails(deleteDoc(classRef));
  assert.equal((await getDoc(classRef)).exists(), true);
});

test('deletingClassRejectsClientWritesAndDeletionJobsAreOwnerReadOnly', async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await updateDoc(doc(adminDb, 'classrooms/class-a'), {
      deleting: true, deletionJobId: 'class-a',
    });
    await setDoc(doc(adminDb, 'class_deletion_jobs/class-a'), {
      ownerUid: 'teacher-a', status: 'running', phase: 'roster', generation: 1,
    });
  });
  const ownerDb = teacherA();
  await assertFails(updateDoc(doc(ownerDb, 'classrooms/class-a'), {
    deleting: false,
    deletionJobId: deleteField(),
  }));
  await assertSucceeds(getDoc(doc(ownerDb, 'class_deletion_jobs/class-a')));
  await assertFails(getDoc(doc(teacherB(), 'class_deletion_jobs/class-a')));
  await assertFails(getDoc(doc(studentA(), 'class_deletion_jobs/class-a')));
  await assertFails(setDoc(doc(ownerDb, 'class_deletion_jobs/fake'), {ownerUid: 'teacher-a'}));
  await assertFails(updateDoc(doc(ownerDb, 'class_deletion_jobs/class-a'), {status: 'completed'}));
  await assertFails(deleteDoc(doc(ownerDb, 'class_deletion_jobs/class-a')));

  await assertFails(setDoc(doc(ownerDb, 'classrooms/class-a/students/new-roster'), {
    studentId: 'NEW', status: 'allowed',
  }));
  await assertFails(updateDoc(doc(ownerDb, 'classrooms/class-a/students/S100'), {name: 'Changed'}));
  await assertFails(deleteDoc(doc(ownerDb, 'classrooms/class-a/students/S100')));
  const studentDb = studentB();
  const studentRemoval = writeBatch(studentDb);
  studentRemoval.delete(doc(studentDb, 'classrooms/class-a/students/S200'));
  studentRemoval.update(doc(studentDb, 'classrooms/class-a'), {
    studentCount: increment(-1),
    studentCountMutation: {action: 'remove', rosterId: 'S200', userId: 'student-b'},
  });
  await assertFails(studentRemoval.commit());
  await assertFails(setDoc(doc(ownerDb, 'quizzes/locked-quiz'), {
    classId: 'class-a', teacherId: 'teacher-a',
  }));
  await assertFails(updateDoc(doc(ownerDb, 'quizzes/quiz-a'), {title: 'Changed'}));
  await assertFails(deleteDoc(doc(ownerDb, 'quizzes/quiz-a')));
  await assertFails(setDoc(doc(ownerDb, 'attendance_sessions/locked-session'), {
    classId: 'class-a', teacherId: 'teacher-a',
  }));
  await assertFails(updateDoc(doc(ownerDb, 'attendance_sessions/session-a'), {status: 'closed'}));
  await assertFails(deleteDoc(doc(ownerDb, 'attendance_sessions/session-a')));
});

test('nonOwnerCannotLockDeleteOrRemoveAnotherTeachersClassRoster', async () => {
  const db = teacherB();
  const classRef = doc(db, 'classrooms/class-a');
  await assertFails(updateDoc(classRef, { deleting: true }));
  await assertFails(deleteDoc(doc(db, 'classrooms/class-a/students/S200')));
  await assertFails(deleteDoc(classRef));
  assert.equal((await getDoc(classRef)).exists(), true);
  await testEnv.withSecurityRulesDisabled(async (context) => {
    assert.equal(
      (await getDoc(doc(context.firestore(), 'classrooms/class-a/students/S200'))).exists(),
      true,
    );
  });
});

test('linkedRosterCannotBeDeletedWithoutMatchingAtomicCountDecrement', async () => {
  const db = teacherA();
  const classRef = doc(db, 'classrooms/class-a');
  const rosterRef = doc(db, 'classrooms/class-a/students/S200');
  await assertFails(deleteDoc(rosterRef));

  const deleteOnly = writeBatch(db);
  deleteOnly.delete(rosterRef);
  await assertFails(deleteOnly.commit());

  const decrementOnly = writeBatch(db);
  decrementOnly.update(classRef, {
    studentCount: increment(-1),
    studentCountMutation: {
      action: 'remove',
      rosterId: 'S200',
      userId: 'student-b',
    },
  });
  await assertFails(decrementOnly.commit());

  assert.equal((await getDoc(rosterRef)).exists(), true);
  assert.equal((await getDoc(classRef)).data().studentCount, 1);
});

test('clientCannotLockOrDeleteAClassWithMoreThanOneRosterPage', async () => {
  const db = teacherA();
  const classRef = doc(db, 'classrooms/chunk-class');
  const rosterIds = Array.from({ length: 451 }, (_, index) => `unlinked-${index}`);
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, 'classrooms/chunk-class'), {
      ownerId: 'teacher-a',
      name: 'Chunk Class',
      studentCount: 0,
    });
    for (let start = 0; start < rosterIds.length; start += 450) {
      const batch = writeBatch(adminDb);
      for (const rosterId of rosterIds.slice(start, start + 450)) {
        batch.set(doc(adminDb, `classrooms/chunk-class/students/${rosterId}`), {
          studentId: rosterId,
          status: 'allowed',
        });
      }
      await batch.commit();
    }
  });

  await assertFails(updateDoc(classRef, { deleting: true }));
  await assertFails(deleteDoc(classRef));

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const allRoster = await getDocs(
      collection(context.firestore(), 'classrooms/chunk-class/students'),
    );
    assert.equal(allRoster.size, 451);
  });
});

test('teacherCannotChangeStudentCountButCanEditOtherClassFields', async () => {
  const db = teacherA();
  await assertSucceeds(updateDoc(doc(db, 'classrooms/class-a'), {
    name: 'Updated Class A',
  }));
  await assertFails(updateDoc(doc(db, 'classrooms/class-a'), {
    studentCount: increment(1),
  }));
  await assertFails(updateDoc(doc(db, 'classrooms/class-a'), {
    name: 'Still not a counter operation',
    studentCount: increment(-1),
  }));
});

test('concurrentJoinsCanLinkAndCountOnlyOnce', async () => {
  const db = studentA();
  const outcomes = await Promise.allSettled([
    linkStudentAToOwnRoster(db),
    linkStudentAToOwnRoster(db),
  ]);
  assert.equal(outcomes.filter((result) => result.status === 'fulfilled').length, 1);
  assert.equal((await getDoc(doc(db, 'classrooms/class-a'))).data().studentCount, 2);
});

test('teacherCanCreateReadUpdateAndDeleteOwnQuizOnly', async () => {
  const ownerDb = teacherA();
  await assertSucceeds(setDoc(doc(ownerDb, 'quizzes/quiz-new'), {
    classId: 'class-a',
    teacherId: 'teacher-a',
    title: 'New Quiz',
  }));
  await assertFails(setDoc(doc(ownerDb, 'quizzes/quiz-wrong-class'), {
    classId: 'class-b',
    teacherId: 'teacher-a',
    title: 'Wrong Class',
  }));

  await assertSucceeds(getDoc(doc(ownerDb, 'quizzes/quiz-a')));
  await assertSucceeds(getDoc(doc(studentB(), 'quizzes/quiz-a')));
  await assertFails(getDoc(doc(studentA(), 'quizzes/quiz-a')));

  await assertSucceeds(updateDoc(doc(ownerDb, 'quizzes/quiz-a'), { title: 'Updated Quiz' }));
  await assertFails(updateDoc(doc(teacherB(), 'quizzes/quiz-a'), { title: 'Not Owner' }));
  await assertFails(deleteDoc(doc(teacherB(), 'quizzes/quiz-a')));
  await assertSucceeds(deleteDoc(doc(ownerDb, 'quizzes/quiz-a')));
});

test('attendanceSessionPermissionsMatchRoleMembershipAndTeacherIdRules', async () => {
  const ownerDb = teacherA();
  await assertSucceeds(setDoc(doc(ownerDb, 'attendance_sessions/session-new'), {
    classId: 'class-a',
    teacherId: 'teacher-a',
    status: 'active',
  }));
  await assertFails(setDoc(doc(teacherB(), 'attendance_sessions/session-wrong-class'), {
    classId: 'class-a',
    teacherId: 'teacher-b',
  }));

  await assertSucceeds(getDoc(doc(ownerDb, 'attendance_sessions/session-a')));
  await assertSucceeds(getDoc(doc(studentB(), 'attendance_sessions/session-a')));
  await assertFails(getDoc(doc(studentA(), 'attendance_sessions/session-a')));

  await assertFails(updateDoc(doc(teacherB(), 'attendance_sessions/session-a'), {
    status: 'closed',
  }));
  await assertFails(deleteDoc(doc(teacherB(), 'attendance_sessions/session-a')));
  await assertSucceeds(updateDoc(doc(ownerDb, 'attendance_sessions/session-a'), {
    status: 'closed',
  }));
  await assertSucceeds(deleteDoc(doc(ownerDb, 'attendance_sessions/session-a')));
});

test('attendanceRecordsAllowOwnerOrSessionTeacherReadAndDenyAllClientWrites', async () => {
  const studentDb = studentA();
  await assertSucceeds(getDoc(doc(studentDb, 'attendance_records/record-a')));
  await assertFails(getDoc(doc(studentDb, 'attendance_records/record-b')));
  await assertSucceeds(getDoc(doc(teacherA(), 'attendance_records/record-b')));
  await assertFails(getDoc(doc(teacherB(), 'attendance_records/record-a')));

  await assertFails(setDoc(doc(studentDb, 'attendance_records/record-new'), {
    userId: 'student-a',
    sessionId: 'session-a',
  }));
  await assertFails(updateDoc(doc(studentDb, 'attendance_records/record-a'), {
    status: 'late',
  }));
  await assertFails(deleteDoc(doc(teacherA(), 'attendance_records/record-a')));
});

test('attendanceRecordDeletionRequestsAreBackendOnly', async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'attendance_record_deletion_requests/request-1234567890abcdef'), {
      recordId: 'session-a_student-a',
      userId: 'student-a',
      classId: 'class-a',
      status: 'deleted',
    });
  });

  const marker = doc(studentA(), 'attendance_record_deletion_requests/request-1234567890abcdef');
  await assertFails(getDoc(marker));
  await assertFails(setDoc(doc(studentA(), 'attendance_record_deletion_requests/request-student-write'), {
    recordId: 'session-a_student-a',
    userId: 'student-a',
    classId: 'class-a',
    status: 'deleted',
  }));
  await assertFails(getDoc(doc(teacherA(), 'attendance_record_deletion_requests/request-1234567890abcdef')));
  await assertFails(setDoc(doc(teacherA(), 'attendance_record_deletion_requests/request-teacher-write'), {
    recordId: 'session-a_student-a',
    userId: 'student-a',
    classId: 'class-a',
    status: 'deleted',
  }));
});

test('attendanceAttemptsAreBackendOnlyAndSeparateFromFinalRecords', async () => {
  await assertFails(getDoc(doc(studentA(), 'attendance_attempts/session-a_student-a')));
  await assertSucceeds(getDoc(doc(teacherA(), 'attendance_attempts/session-a_student-a')));
  await assertFails(getDoc(doc(teacherB(), 'attendance_attempts/session-a_student-a')));
  await assertSucceeds(getDocs(query(
    collection(teacherA(), 'attendance_attempts'),
    where('sessionId', '==', 'session-a'),
    where('classId', '==', 'class-a'),
  )));
  await assertFails(getDocs(query(
    collection(teacherB(), 'attendance_attempts'),
    where('sessionId', '==', 'session-a'),
    where('classId', '==', 'class-a'),
  )));
  await assertFails(setDoc(doc(studentA(), 'attendance_attempts/fabricated'), {
    userId: 'student-a', status: 'present',
  }));
  await assertFails(deleteDoc(doc(teacherA(), 'attendance_attempts/session-a_student-a')));
});
