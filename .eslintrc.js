module.exports = {
  root: true,
  extends: '@react-native',
  ignorePatterns: ['coverage/', 'reports/', 'ios/', 'android/', 'vendor/'],
  rules: {
    // App code logs through src/core/logger.ts (see CLAUDE.md).
    'no-console': 'error',
    // Don't let a focused test slip into main.
    'jest/no-focused-tests': 'error',
  },
  overrides: [
    { files: ['src/core/logger.ts'], rules: { 'no-console': 'off' } },
  ],
};
