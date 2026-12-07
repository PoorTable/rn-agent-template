/** All app logging goes through here (never bare console.log), so it can be routed or silenced. */
export interface Logger {
  warn(message: string, detail?: unknown): void;
  error(message: string, detail?: unknown): void;
}

export const consoleLogger: Logger = {
  warn: (message, detail) => console.warn(message, detail),
  error: (message, detail) => console.error(message, detail),
};

export const silentLogger: Logger = { warn: () => {}, error: () => {} };
