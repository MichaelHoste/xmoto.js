// Visual-regression tests: `yarn test:visual` (see run.js, which sets VISUAL_ROOT
// and VISUAL_REFERENCES)
const { defineConfig } = require('@playwright/test');
const { ROOT, CHROMIUM_ARGS } = require('./harness');

// Own port (not 3001) so the tests always serve *this* checkout's files,
// even when a dev server from another checkout/worktree is running.
const PORT = process.env.VISUAL_PORT || 3101;

// Files to test (the current ones, or the ones of a commit to take the references)
const SERVER_ROOT = process.env.VISUAL_ROOT || ROOT;

module.exports = defineConfig({
  testDir:   __dirname,
  testMatch: 'visual.spec.js',
  outputDir: 'results', // diffs of failing tests

  snapshotPathTemplate: `${process.env.VISUAL_REFERENCES || '{testDir}/references'}/{arg}{ext}`,

  fullyParallel: true,
  workers:       process.env.VISUAL_WORKERS ? Number(process.env.VISUAL_WORKERS) : 4,
  timeout:       60000,
  reporter:      [['list'], ['html', { outputFolder: 'report', open: 'never' }]],

  expect: {
    toHaveScreenshot: {
      threshold:         0.1, // per-pixel color tolerance (0..1)
      maxDiffPixelRatio: process.env.VISUAL_MAX_DIFF_RATIO ? Number(process.env.VISUAL_MAX_DIFF_RATIO) : 0.001, // share of pixels allowed to differ
    },
  },

  use: {
    baseURL:           `http://localhost:${PORT}`,
    viewport:          { width: 1000, height: 800 },
    deviceScaleFactor: 1,
    launchOptions:     { args: CHROMIUM_ARGS },
  },

  webServer: {
    command:             'node server.js',
    cwd:                 SERVER_ROOT,
    env:                 { PORT: String(PORT) },
    url:                 `http://localhost:${PORT}/test/level_loader.html`,
    reuseExistingServer: false,
  },
});
