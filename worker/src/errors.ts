export type WorkerErrorCode =
  | "unauthenticated"
  | "invalid-argument"
  | "not-found"
  | "permission-denied"
  | "deadline-exceeded"
  | "failed-precondition"
  | "already-recorded"
  | "upstream-unavailable"
  | "internal";

const DEFAULT_STATUS: Record<WorkerErrorCode, number> = {
  unauthenticated: 401,
  "invalid-argument": 400,
  "not-found": 404,
  "permission-denied": 403,
  "deadline-exceeded": 410,
  "failed-precondition": 412,
  "already-recorded": 409,
  "upstream-unavailable": 503,
  internal: 500,
};

export class WorkerHttpError extends Error {
  readonly code: WorkerErrorCode;
  readonly status: number;

  constructor(
    code: WorkerErrorCode,
    message: string,
    status = DEFAULT_STATUS[code],
  ) {
    super(message);
    this.name = "WorkerHttpError";
    this.code = code;
    this.status = status;
  }
}

export function isWorkerHttpError(error: unknown): error is WorkerHttpError {
  return error instanceof WorkerHttpError;
}
