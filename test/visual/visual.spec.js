// Takes 3 screenshots per reference level and compares them to the references (see run.js):
//   1-start  — first frame, camera on the moto (t = 0)
//   2-later  — after 2s of simulated time (physics, animated textures, sky wind)
//   3-end    — same time, camera on the end-of-level flower (other parallax offsets)
//
// Then the same in depth (2.5D blocks, lighting, depth-* screenshots), with a
// last one with the camera turned around the moto instead of 3-end:
//   3-turned — same time, camera turned 15° to the right and 8° down
const { test, expect } = require('@playwright/test');
const levels = require('./levels.json');
const depth_levels = require('./depth_levels.json');
const { installDeterminism, loadLevel, frameAt, lookAt, turnCamera, endOfLevelPosition } = require('./harness');

for (const { level, covers } of levels) {
  const name = level.replace(/\.lvl$/, '');

  test(name, async ({ page }) => {
    test.info().annotations.push({ type: 'covers', description: covers });

    await page.addInitScript(installDeterminism);

    const { errors } = await loadLevel(page, level);
    expect(errors, 'level should load without errors').toEqual([]);

    const canvas = page.locator('#xmoto > canvas:not(#xmoto-debug)');

    await frameAt(page, 0);
    await expect(canvas).toHaveScreenshot(`${name}-1-start.png`);

    await frameAt(page, 2000);
    await expect(canvas).toHaveScreenshot(`${name}-2-later.png`);

    if (await lookAt(page, await endOfLevelPosition(page))) {
      await expect(canvas).toHaveScreenshot(`${name}-3-end.png`);
    }
  });
}

for (const { level, covers } of depth_levels) {
  const name = 'depth-' + level.replace(/\.lvl$/, '');

  test(name, async ({ page }) => {
    test.info().annotations.push({ type: 'covers', description: covers });

    await page.addInitScript(installDeterminism);

    const { errors } = await loadLevel(page, level, { extrude: true, lighting: true });
    expect(errors, 'level should load without errors').toEqual([]);

    const canvas = page.locator('#xmoto > canvas:not(#xmoto-debug)');

    await frameAt(page, 0);
    await expect(canvas).toHaveScreenshot(`${name}-1-start.png`);

    await frameAt(page, 2000);
    await expect(canvas).toHaveScreenshot(`${name}-2-later.png`);

    await turnCamera(page, 15, 8);
    await expect(canvas).toHaveScreenshot(`${name}-3-turned.png`);
  });
}
