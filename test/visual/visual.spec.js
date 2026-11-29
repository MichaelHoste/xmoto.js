// Takes 3 screenshots per reference level and compares them to the saved ones:
//   1-start  — first frame, camera on the moto (t = 0)
//   2-later  — after 2s of simulated time (physics, animated textures, sky wind)
//   3-end    — same time, camera on the end-of-level flower (other parallax offsets)
const { test, expect } = require('@playwright/test');
const levels = require('./levels.json');
const { installDeterminism, loadLevel, frameAt, lookAt, endOfLevelPosition } = require('./harness');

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
