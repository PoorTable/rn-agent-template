import { useCallback, useEffect, useRef, useState } from 'react';
import { describeDataError } from '../../data/errors';
import type { Note, NotesRepository } from '../../data/notesRepository';

export type NotesState =
  | { readonly status: 'loading' }
  | { readonly status: 'ready'; readonly notes: readonly Note[] }
  | { readonly status: 'error'; readonly message: string };

export interface UseNotes {
  readonly state: NotesState;
  /** The last add/remove error, cleared by the next successful change. */
  readonly actionError: string | null;
  add(text: string): Promise<boolean>;
  remove(id: string): Promise<void>;
  reload(): Promise<void>;
}

export function useNotes(repository: NotesRepository): UseNotes {
  const [state, setState] = useState<NotesState>({ status: 'loading' });
  const [actionError, setActionError] = useState<string | null>(null);
  const mounted = useRef(true);

  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
    };
  }, []);

  const reload = useCallback(async () => {
    const r = await repository.list();
    if (!mounted.current) {
      return;
    }
    setState(
      r.ok
        ? { status: 'ready', notes: r.value }
        : { status: 'error', message: describeDataError(r.error) },
    );
  }, [repository]);

  useEffect(() => {
    reload();
  }, [reload]);

  const add = useCallback(
    async (text: string) => {
      const r = await repository.add(text);
      if (!mounted.current) {
        return r.ok;
      }
      setActionError(r.ok ? null : describeDataError(r.error));
      if (r.ok) {
        await reload();
      }
      return r.ok;
    },
    [repository, reload],
  );

  const remove = useCallback(
    async (id: string) => {
      const r = await repository.remove(id);
      if (!mounted.current) {
        return;
      }
      setActionError(r.ok ? null : describeDataError(r.error));
      if (r.ok) {
        await reload();
      }
    },
    [repository, reload],
  );

  return { state, actionError, add, remove, reload };
}
