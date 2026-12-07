import { catching, err, flatMap, ok, type Result } from '../core/result';
import type { Logger } from '../core/logger';
import { storageError, type DataError } from './errors';
import type { KeyValueStore } from './keyValueStore';

export interface Note {
  readonly id: string;
  readonly text: string;
  readonly createdAt: number;
}

/**
 * Storage key and format of the persisted notes. Changing either without a migration loses every
 * existing install's notes (High risk, see .github/review-guidelines.md).
 */
export const NOTES_KEY = 'notes:v1';
export const MAX_NOTE_LENGTH = 280;

export interface NotesRepository {
  list(): Promise<Result<readonly Note[], DataError>>;
  add(text: string): Promise<Result<Note, DataError>>;
  remove(id: string): Promise<Result<void, DataError>>;
}

function parseNote(raw: unknown): Note | null {
  if (typeof raw !== 'object' || raw === null) {
    return null;
  }
  const { id, text, createdAt } = raw as Record<string, unknown>;
  return typeof id === 'string' &&
    typeof text === 'string' &&
    typeof createdAt === 'number'
    ? { id, text, createdAt }
    : null;
}

export function createNotesRepository(
  store: KeyValueStore,
  logger: Logger,
  now: () => number = Date.now,
  newId: () => string = () =>
    `${now()}-${Math.random().toString(36).slice(2, 8)}`,
): NotesRepository {
  // Entries are parsed one at a time: one malformed entry is logged and skipped, not fatal.
  const read = async (): Promise<Result<Note[], DataError>> =>
    flatMap(
      await catching(() => store.getItem(NOTES_KEY), storageError),
      (json): Result<Note[], DataError> => {
        if (json === null) {
          return ok([]);
        }
        let entries: unknown;
        try {
          entries = JSON.parse(json);
        } catch (e) {
          logger.warn('notes: stored JSON is corrupt, starting empty', e);
          return ok([]);
        }
        if (!Array.isArray(entries)) {
          logger.warn('notes: stored value is not a list, starting empty');
          return ok([]);
        }
        const notes: Note[] = [];
        for (const entry of entries) {
          const note = parseNote(entry);
          if (note) {
            notes.push(note);
          } else {
            logger.warn('notes: skipping malformed entry', entry);
          }
        }
        return ok(notes);
      },
    );

  const write = (notes: readonly Note[]) =>
    catching(
      () => store.setItem(NOTES_KEY, JSON.stringify(notes)),
      storageError,
    );

  return {
    list: async () => {
      const r = await read();
      return r.ok
        ? ok([...r.value].sort((a, b) => b.createdAt - a.createdAt))
        : r;
    },
    add: async text => {
      const trimmed = text.trim();
      if (trimmed.length === 0) {
        return err({ kind: 'invalid', message: 'A note needs some text.' });
      }
      if (trimmed.length > MAX_NOTE_LENGTH) {
        return err({
          kind: 'invalid',
          message: `Keep notes under ${MAX_NOTE_LENGTH} characters.`,
        });
      }
      const current = await read();
      if (!current.ok) {
        return current;
      }
      const note: Note = { id: newId(), text: trimmed, createdAt: now() };
      const saved = await write([...current.value, note]);
      return saved.ok ? ok(note) : saved;
    },
    remove: async id => {
      const current = await read();
      if (!current.ok) {
        return current;
      }
      return write(current.value.filter(n => n.id !== id));
    },
  };
}
