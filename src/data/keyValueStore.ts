/**
 * The persistence boundary. The app ships with an in-memory store; swap in AsyncStorage, MMKV or
 * SecureStore behind this interface (a native dependency: the PR that adds it is High risk).
 */
export interface KeyValueStore {
  getItem(key: string): Promise<string | null>;
  setItem(key: string, value: string): Promise<void>;
  removeItem(key: string): Promise<void>;
}

export function createMemoryStore(
  initial: Record<string, string> = {},
): KeyValueStore {
  const data = new Map(Object.entries(initial));
  return {
    getItem: async key => data.get(key) ?? null,
    setItem: async (key, value) => {
      data.set(key, value);
    },
    removeItem: async key => {
      data.delete(key);
    },
  };
}
