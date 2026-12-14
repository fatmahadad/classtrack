import { Env } from "./config";
import { getGoogleAccessToken } from "./google-auth";
import { WorkerErrorCode, WorkerHttpError } from "./errors";

const FIRESTORE_API = "https://firestore.googleapis.com/v1";
const DATABASE = "(default)";

export type FirestoreDocument = {
  name?: string;
  fields?: FirestoreFields;
  createTime?: string;
  updateTime?: string;
};

export type FirestoreFields = Record<string, FirestoreValue>;
export type FirestoreValue =
  | { stringValue: string }
  | { booleanValue: boolean }
  | { integerValue: string }
  | { doubleValue: number }
  | { timestampValue: string }
  | { nullValue: null }
  | { mapValue: { fields?: FirestoreFields } }
  | { arrayValue: { values?: FirestoreValue[] } };

export type FirestoreWrite = {
  update?: {
    name: string;
    fields: FirestoreFields;
  };
  delete?: string;
  updateMask?: { fieldPaths: string[] };
  currentDocument?: { exists?: boolean; updateTime?: string };
  updateTransforms?: Array<{
    fieldPath: string;
    setToServerValue: "REQUEST_TIME";
  }>;
};

export class FirestoreRestError extends WorkerHttpError {
  readonly firestoreStatus: string;
  readonly isCreateIfAbsentConflict: boolean;

  constructor(
    firestoreStatus: string,
    message: string,
    httpStatus: number,
    isCreateIfAbsentConflict = false,
  ) {
    super(
      mapFirestoreCode(firestoreStatus, isCreateIfAbsentConflict),
      message,
      httpStatus,
    );
    this.name = "FirestoreRestError";
    this.firestoreStatus = firestoreStatus;
    this.isCreateIfAbsentConflict = isCreateIfAbsentConflict;
  }
}

export type FirestoreRestOptions = {
  fetchImpl?: typeof fetch;
  getAccessToken?: (env: Env) => Promise<string>;
};

export class FirestoreRestClient {
  private readonly fetchImpl: typeof fetch;
  private readonly getAccessToken: (env: Env) => Promise<string>;

  constructor(
    private readonly env: Env,
    options: FirestoreRestOptions = {},
  ) {
    this.fetchImpl = options.fetchImpl ?? ((input, init) => fetch(input, init));
    this.getAccessToken = options.getAccessToken ?? getGoogleAccessToken;
  }

  async getDocument(path: string): Promise<Record<string, unknown> | null> {
    const snapshot = await this.getDocumentSnapshot(path);
    return snapshot?.data ?? null;
  }

  async getDocumentSnapshot(path: string): Promise<{
    data: Record<string, unknown>;
    updateTime: string;
  } | null> {
    const documentPath = assertDocumentPath(path);
    const response = await this.request("GET", documentPath);
    if (response.status === 404) return null;
    const body = await readJson(response);
    if (!response.ok) throw firestoreError(body, response.status);
    if (!isFirestoreDocument(body) || typeof body.updateTime !== "string") {
      throw new WorkerHttpError("internal", "Firestore returned a malformed document.");
    }
    return { data: fromFirestoreFields(body.fields ?? {}), updateTime: body.updateTime };
  }

  async createDocumentIfAbsent(
    path: string,
    fields: Record<string, unknown>,
    serverTimestampFields: string[] = [],
  ): Promise<void> {
    const documentPath = assertDocumentPath(path);
    const write: FirestoreWrite = {
      update: {
        name: this.documentName(documentPath),
        fields: toFirestoreFields(fields),
      },
      currentDocument: { exists: false },
    };
    if (serverTimestampFields.length > 0) {
      write.updateTransforms = serverTimestampFields.map((fieldPath) => ({
        fieldPath,
        setToServerValue: "REQUEST_TIME" as const,
      }));
    }

    const response = await this.request("POST", ":commit", {
      writes: [write],
    });
    const body = await readJson(response);
    if (!response.ok) {
      throw firestoreError(
        body,
        response.status,
        response.status === 400 || response.status === 409,
      );
    }
  }

  /**
   * Atomically fences a class-scoped write against the class deletion lock.
   * The class updateTime precondition and the requested write are committed in
   * one Firestore commit, so a deletion lock written after the initial read
   * makes this commit fail instead of allowing a late write.
   */
  async createDocumentIfClassOpen(
    classId: string,
    path: string,
    fields: Record<string, unknown>,
    serverTimestampFields: string[] = [],
  ): Promise<void> {
    const documentPath = assertDocumentPath(path);
    const write: FirestoreWrite = {
      update: {
        name: this.documentName(documentPath),
        fields: toFirestoreFields(fields),
      },
      currentDocument: { exists: false },
    };
    if (serverTimestampFields.length > 0) {
      write.updateTransforms = serverTimestampFields.map((fieldPath) => ({
        fieldPath,
        setToServerValue: "REQUEST_TIME" as const,
      }));
    }
    await this.commitClassScopedWrite(classId, write, true);
  }

  async createRejectedAttemptIfClassOpen(
    classId: string,
    path: string,
    fields: Record<string, unknown>,
    serverTimestampFields: string[] = [],
  ): Promise<void> {
    const documentPath = assertDocumentPath(path);
    const write: FirestoreWrite = {
      update: {
        name: this.documentName(documentPath),
        fields: toFirestoreFields(fields),
      },
      currentDocument: { exists: false },
    };
    if (serverTimestampFields.length > 0) {
      write.updateTransforms = serverTimestampFields.map((fieldPath) => ({
        fieldPath,
        setToServerValue: "REQUEST_TIME" as const,
      }));
    }
    await this.commitClassScopedWrite(classId, write, true);
  }

  async updateDocumentIfClassOpen(
    classId: string,
    path: string,
    fields: Record<string, unknown>,
  ): Promise<void> {
    const documentPath = assertDocumentPath(path);
    const write: FirestoreWrite = {
      update: {
        name: this.documentName(documentPath),
        fields: toFirestoreFields(fields),
      },
      updateMask: { fieldPaths: Object.keys(fields) },
      currentDocument: { exists: true },
    };
    await this.commitClassScopedWrite(classId, write);
  }

  async deleteDocumentIfClassOpen(
    classId: string,
    path: string,
    recordUpdateTime: string,
    idempotencyPath: string,
    markerUpdateTime: string,
    idempotencyFields: Record<string, unknown>,
  ): Promise<void> {
    const documentPath = assertDocumentPath(path);
    const markerDocumentPath = assertDocumentPath(idempotencyPath);
    await this.commitClassScopedWrite(classId, [{
      delete: this.documentName(documentPath),
      currentDocument: { updateTime: recordUpdateTime },
    }, {
      update: {
        name: this.documentName(markerDocumentPath),
        fields: toFirestoreFields(idempotencyFields),
      },
      updateMask: { fieldPaths: Object.keys(idempotencyFields) },
      currentDocument: { updateTime: markerUpdateTime },
    }]);
  }

  async completeDeletionRequestIfRecordAbsent(
    path: string,
    idempotencyPath: string,
    markerUpdateTime: string,
    idempotencyFields: Record<string, unknown>,
  ): Promise<void> {
    const documentPath = assertDocumentPath(path);
    const markerDocumentPath = assertDocumentPath(idempotencyPath);
    const response = await this.request("POST", ":commit", {
      writes: [{
        delete: this.documentName(documentPath),
        currentDocument: { exists: false },
      }, {
        update: {
          name: this.documentName(markerDocumentPath),
          fields: toFirestoreFields(idempotencyFields),
        },
        updateMask: { fieldPaths: Object.keys(idempotencyFields) },
        currentDocument: { updateTime: markerUpdateTime },
      }],
    });
    const body = await readJson(response);
    if (!response.ok) throw firestoreError(body, response.status);
  }

  async updateDocumentIfVersion(
    path: string,
    updateTime: string,
    fields: Record<string, unknown>,
  ): Promise<void> {
    const documentPath = assertDocumentPath(path);
    const response = await this.request("POST", ":commit", {
      writes: [{
        update: {
          name: this.documentName(documentPath),
          fields: toFirestoreFields(fields),
        },
        updateMask: { fieldPaths: Object.keys(fields) },
        currentDocument: { updateTime },
      }],
    });
    const body = await readJson(response);
    if (!response.ok) throw firestoreError(body, response.status);
  }

  private async commitClassScopedWrite(
    classId: string,
    operations: FirestoreWrite | FirestoreWrite[],
    createIfAbsent = false,
  ): Promise<void> {
    const classPath = buildDocumentPath("classrooms", classId);
    for (let attempt = 0; attempt < 5; attempt++) {
      const classSnapshot = await this.getDocumentSnapshot(classPath);
      if (!classSnapshot || classSnapshot.data.deleting === true) {
        throw new WorkerHttpError(
          "failed-precondition",
          "Class deletion is in progress or the class no longer exists.",
        );
      }

      const classDocumentName = this.documentName(classPath);
      const fence: FirestoreWrite = {
        update: {
          name: classDocumentName,
          fields: toFirestoreFields({ deleting: false }),
        },
        updateMask: { fieldPaths: ["deleting"] },
        currentDocument: { updateTime: classSnapshot.updateTime },
      };
      const response = await this.request("POST", ":commit", {
        writes: [fence, ...(Array.isArray(operations) ? operations : [operations])],
      });
      const body = await readJson(response);
      if (response.ok) return;

      const error = firestoreError(body, response.status);
      if (createIfAbsent && (error.firestoreStatus === "ALREADY_EXISTS" ||
          /exists/i.test(error.message))) {
        throw new FirestoreRestError(
          error.firestoreStatus,
          error.message,
          409,
          true,
        );
      }
      if (error.firestoreStatus === "FAILED_PRECONDITION" && attempt < 4) {
        // A parallel class-scoped write changed the fence. Re-read the class;
        // if deletion won, the next loop rejects instead of reusing stale data.
        continue;
      }
      throw error;
    }
    throw new WorkerHttpError(
      "upstream-unavailable",
      "The class is busy. Retry the operation.",
    );
  }

  async listDocuments(collectionPath: string): Promise<Array<{ id: string; data: Record<string, unknown> }>> {
    assertCollectionPath(collectionPath);
    const documents: Array<{ id: string; data: Record<string, unknown> }> = [];
    let pageToken: string | undefined;
    do {
      const query = new URLSearchParams({ pageSize: "1000" });
      if (pageToken) query.set("pageToken", pageToken);
      const response = await this.request("GET", `${collectionPath}?${query}`);
      const body = await readJson(response);
      if (!response.ok) throw firestoreError(body, response.status);
      const items = body.documents;
      if (items !== undefined && !Array.isArray(items)) {
        throw new WorkerHttpError("internal", "Firestore returned malformed documents.");
      }
      for (const item of (items ?? []) as unknown[]) {
        if (!item || typeof item !== "object" || Array.isArray(item) ||
            !isFirestoreDocument(item as Record<string, unknown>) ||
            typeof (item as FirestoreDocument).name !== "string") {
          throw new WorkerHttpError("internal", "Firestore returned a malformed document.");
        }
        const document = item as FirestoreDocument;
        const id = document.name!.split("/").pop();
        if (!id) throw new WorkerHttpError("internal", "Firestore returned a malformed document.");
        documents.push({ id: decodeURIComponent(id), data: fromFirestoreFields(document.fields ?? {}) });
      }
      pageToken = typeof body.nextPageToken === "string" ? body.nextPageToken : undefined;
    } while (pageToken);
    return documents;
  }

  async updateDocument(path: string, fields: Record<string, unknown>): Promise<void> {
    const documentPath = assertDocumentPath(path);
    const mask = Object.keys(fields).map((field) =>
      `updateMask.fieldPaths=${encodeURIComponent(field)}`).join("&");
    const response = await this.request("PATCH", `${documentPath}?${mask}`, {
      fields: toFirestoreFields(fields),
    });
    const body = await readJson(response);
    if (!response.ok) throw firestoreError(body, response.status);
  }

  async deleteDocument(path: string): Promise<void> {
    const documentPath = assertDocumentPath(path);
    const response = await this.request("DELETE", documentPath);
    if (!response.ok) {
      const body = await readJson(response);
      throw firestoreError(body, response.status);
    }
  }

  private async request(
    method: "GET" | "POST" | "PATCH" | "DELETE",
    suffix: string,
    body?: unknown,
  ): Promise<Response> {
    const token = await this.getAccessToken(this.env);
    const url = suffix === ":commit"
      ? `${this.baseUrl()}/documents:commit`
      : `${this.baseUrl()}/documents/${suffix}`;
    return this.fetchImpl(url, {
      method,
      headers: {
        authorization: `Bearer ${token}`,
        "content-type": "application/json",
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
  }

  private documentName(path: string): string {
    return `${this.resourceBase()}/documents/${path}`;
  }

  private baseUrl(): string {
    return `${FIRESTORE_API}/projects/${encodeURIComponent(
      this.env.FIREBASE_PROJECT_ID,
    )}/databases/${encodeURIComponent(DATABASE)}`;
  }

  private resourceBase(): string {
    return `projects/${this.env.FIREBASE_PROJECT_ID}/databases/${DATABASE}`;
  }
}

export function buildDocumentPath(...segments: string[]): string {
  if (segments.length === 0 || segments.length % 2 !== 0) {
    throw new WorkerHttpError("invalid-argument", "A document path is invalid.");
  }
  for (const segment of segments) {
    if (!segment || segment === "." || segment === ".." || segment.includes("/")) {
      throw new WorkerHttpError("invalid-argument", "A document path is invalid.");
    }
  }
  return segments.map(encodeURIComponent).join("/");
}

export function fromFirestoreValue(value: FirestoreValue): unknown {
  if ("stringValue" in value) return value.stringValue;
  if ("booleanValue" in value) return value.booleanValue;
  if ("integerValue" in value) {
    const integer = BigInt(value.integerValue);
    return integer >= BigInt(Number.MIN_SAFE_INTEGER) &&
        integer <= BigInt(Number.MAX_SAFE_INTEGER)
      ? Number(integer)
      : integer;
  }
  if ("doubleValue" in value) return value.doubleValue;
  if ("timestampValue" in value) return new Date(value.timestampValue);
  if ("nullValue" in value) return null;
  if ("mapValue" in value) return fromFirestoreFields(value.mapValue.fields ?? {});
  if ("arrayValue" in value) {
    return (value.arrayValue.values ?? []).map(fromFirestoreValue);
  }
  throw new WorkerHttpError("internal", "Firestore returned an unsupported value.");
}

export function fromFirestoreFields(fields: FirestoreFields): Record<string, unknown> {
  return Object.fromEntries(
    Object.entries(fields).map(([key, value]) => [key, fromFirestoreValue(value)]),
  );
}

export function toFirestoreValue(value: unknown): FirestoreValue {
  if (value === null) return { nullValue: null };
  if (typeof value === "string") return { stringValue: value };
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "bigint") return { integerValue: value.toString() };
  if (typeof value === "number") {
    if (!Number.isFinite(value)) {
      throw new WorkerHttpError("invalid-argument", "Firestore numbers must be finite.");
    }
    if (Number.isInteger(value)) {
      if (!Number.isSafeInteger(value)) {
        throw new WorkerHttpError(
          "invalid-argument",
          "Unsafe integers must be provided as bigint.",
        );
      }
      return { integerValue: value.toString() };
    }
    return { doubleValue: value };
  }
  if (value instanceof Date) return { timestampValue: value.toISOString() };
  if (Array.isArray(value)) {
    return { arrayValue: { values: value.map(toFirestoreValue) } };
  }
  if (typeof value === "object") {
    if (value === undefined) {
      throw new WorkerHttpError("invalid-argument", "Undefined is not a Firestore value.");
    }
    return {
      mapValue: {
        fields: toFirestoreFields(value as Record<string, unknown>),
      },
    };
  }
  throw new WorkerHttpError("invalid-argument", "Value cannot be written to Firestore.");
}

export function toFirestoreFields(
  fields: Record<string, unknown>,
): FirestoreFields {
  return Object.fromEntries(
    Object.entries(fields).map(([key, value]) => [key, toFirestoreValue(value)]),
  );
}

function assertDocumentPath(path: string): string {
  const segments = path.split("/");
  if (segments.length === 0 || segments.length % 2 !== 0 ||
      segments.some((segment) => !segment || segment === "." ||
        segment === ".." || segment.includes("/"))) {
    throw new WorkerHttpError("invalid-argument", "A document path is invalid.");
  }
  return path;
}

export function buildCollectionPath(...segments: string[]): string {
  if (segments.length === 0 || segments.length % 2 !== 1) {
    throw new WorkerHttpError("invalid-argument", "A collection path is invalid.");
  }
  for (const segment of segments) {
    if (!segment || segment === "." || segment === ".." || segment.includes("/")) {
      throw new WorkerHttpError("invalid-argument", "A collection path is invalid.");
    }
  }
  return segments.map(encodeURIComponent).join("/");
}

function assertCollectionPath(path: string): void {
  const segments = path.split("/");
  if (segments.length === 0 || segments.length % 2 !== 1 ||
      segments.some((segment) => !segment || segment === "." || segment === ".." || segment.includes("/"))) {
    throw new WorkerHttpError("invalid-argument", "A collection path is invalid.");
  }
}

async function readJson(response: Response): Promise<Record<string, unknown>> {
  try {
    const body: unknown = await response.json();
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      throw new Error();
    }
    return body as Record<string, unknown>;
  } catch {
    throw new WorkerHttpError("upstream-unavailable", "Firestore returned malformed JSON.");
  }
}

function isFirestoreDocument(body: Record<string, unknown>): body is FirestoreDocument {
  return body.name === undefined || typeof body.name === "string";
}

function firestoreError(
  body: Record<string, unknown>,
  httpStatus: number,
  createIfAbsent = false,
): FirestoreRestError {
  const error = body.error;
  const status = typeof error === "object" && error !== null &&
      typeof (error as Record<string, unknown>).status === "string"
    ? (error as Record<string, unknown>).status as string
    : "UNKNOWN";
  const message = typeof error === "object" && error !== null &&
      typeof (error as Record<string, unknown>).message === "string"
    ? (error as Record<string, unknown>).message as string
    : "Firestore request failed.";
  return new FirestoreRestError(
    status,
    message,
    mapHttpStatus(status, httpStatus, createIfAbsent),
    createIfAbsent && (status === "FAILED_PRECONDITION" ||
      status === "ALREADY_EXISTS" || /document already exists/i.test(message)),
  );
}

function mapFirestoreCode(
  status: string,
  createIfAbsent: boolean,
): WorkerErrorCode {
  if (createIfAbsent && (status === "FAILED_PRECONDITION" || status === "ALREADY_EXISTS")) {
    return "already-recorded";
  }
  switch (status) {
    case "UNAUTHENTICATED": return "unauthenticated";
    case "INVALID_ARGUMENT": return "invalid-argument";
    case "NOT_FOUND": return "not-found";
    case "PERMISSION_DENIED": return "permission-denied";
    case "FAILED_PRECONDITION": return "internal";
    case "RESOURCE_EXHAUSTED":
    case "UNAVAILABLE":
    case "DEADLINE_EXCEEDED":
      return "upstream-unavailable";
    default: return "internal";
  }
}

function mapHttpStatus(
  status: string,
  upstreamStatus: number,
  createIfAbsent: boolean,
): number {
  if (createIfAbsent && (status === "FAILED_PRECONDITION" || status === "ALREADY_EXISTS")) return 409;
  switch (status) {
    case "UNAUTHENTICATED": return 401;
    case "INVALID_ARGUMENT": return 400;
    case "NOT_FOUND": return 404;
    case "PERMISSION_DENIED": return 403;
    case "RESOURCE_EXHAUSTED": return 429;
    case "UNAVAILABLE": return 503;
    case "DEADLINE_EXCEEDED": return 504;
    default: return upstreamStatus >= 400 ? upstreamStatus : 502;
  }
}
