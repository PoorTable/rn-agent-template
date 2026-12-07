/**
 * Errors never cross layer boundaries as exceptions: data functions return a Result, and the UI
 * renders the failure. Chain with `map`/`flatMap`, unwrap with `fold`.
 */
export type Result<T, E> =
  | { readonly ok: true; readonly value: T }
  | { readonly ok: false; readonly error: E };

export const ok = <T>(value: T): Result<T, never> => ({ ok: true, value });
export const err = <E>(error: E): Result<never, E> => ({ ok: false, error });

export function map<T, U, E>(
  r: Result<T, E>,
  f: (value: T) => U,
): Result<U, E> {
  return r.ok ? ok(f(r.value)) : r;
}

export function flatMap<T, U, E>(
  r: Result<T, E>,
  f: (value: T) => Result<U, E>,
): Result<U, E> {
  return r.ok ? f(r.value) : r;
}

export function fold<T, E, R>(
  r: Result<T, E>,
  onOk: (value: T) => R,
  onErr: (error: E) => R,
): R {
  return r.ok ? onOk(r.value) : onErr(r.error);
}

/** Runs an async call at a data boundary and turns a thrown error into `err(toError(e))`. */
export async function catching<T, E>(
  call: () => Promise<T>,
  toError: (e: unknown) => E,
): Promise<Result<T, E>> {
  try {
    return ok(await call());
  } catch (e) {
    return err(toError(e));
  }
}
