# AGENTS.md: XMoto.js

HTML5 port of [XMoto](http://xmoto.tuxfamily.org/) that plays the original
levels (XML). CoffeeScript, Three.js r187 for rendering, Planck.js 1.5 (Box2D)
for physics. The code is small: read it. The README covers usage, tests and
deployment; this file lists what isn't obvious from the code.

## Workflow

Never commit, push or deploy on your own. Leave the changes in the working
tree: the user reviews them and says, for each feature, when to commit, push
or deploy.

## Build and run

- No module system: `src/*.coffee` and `src/*/*.coffee` are joined into
  `bin/xmoto.js` by the watcher below. Every class is a global, so names must
  not collide. `bin/xmoto.js` is generated (never edit it, but commit it).
- `./node_modules/.bin/coffee -j bin/xmoto.js -wc src/*.coffee src/*/*.coffee`
  and `node server.js` (port 3001, or `PORT=...`). A new `.coffee` file needs
  a restart of the watcher (the glob is read once).
- Libraries in `lib/` are globals (`THREE`, `planck`, `$`, `_`).
  `lib/three-0.187.0.min.js` is a custom IIFE build, because Three.js only
  ships ES modules:
  `npx esbuild package/build/three.module.js --bundle --minify --format=iife --global-name=THREE`
  (from `npm pack three@0.187.0`).

## Map

- `main.coffee`: `$.xmoto(level, options)`, the entry point and game loop.
- `level.coffee`: owns everything. `init`/`update` order matters (draw order,
  camera before the elements that depend on the view). Also fullscreen and the
  timer (HUD text).
- `constants.coffee`: every tunable. With `?debug=true`, any constant can be
  overridden in the URL (`?debug=true&gravity=5&lighting.fog=0`).
- `physics.coffee`: fixed 100 steps/s. `Physics.position/angle` interpolate
  between the last two steps for drawing.
- `render/render.coffee`: the only drawing API used by the game (Y-up world
  coordinates). `render/three_backend.coffee` is the only file that knows
  Three.js. Keep it that way.
- `camera.coffee`, `camera_effects.coffee`: follow, zoom, perspective depth,
  culling, shakes.
- `level_elements/`: parsing and building of each part of a level (blocks,
  edges, layers, sky, lighting, limits, entities, sounds).
- `moto/`: moto, rider (ragdoll after a crash), replays and ghosts, and
  `particles.coffee` (Particles: dust, Dirt, Sparks, Motes: air specks).
- `services/`: synthesized sounds, moto flip, replay encoding.
- `data/`: original XMoto assets, read-only. `Themes/modern.xml` maps level
  names to files. File names are case-sensitive (the server runs Linux), and
  all paths are relative (`options.data_path`), because the game is also
  served from subfolders.

## Physics gotchas (Planck.js)

- Contact callbacks run while the world is locked: `destroyJoint` and
  `destroyBody` silently do nothing there. Use
  `world.queueUpdate(fn)`.
- A contact keeps the friction and restitution mixed when it was created.
  After changing a fixture, call `contact.resetFriction()` /
  `resetRestitution()` on its existing contacts.
- Planck doesn't turn `undefined` into 0 (Box2DWeb did): `applyTorque(undefined)`
  breaks the body. Watch conditionals without `else` that feed physics calls.
- Replays (inputs + a physics snapshot every 100 steps) need deterministic
  physics. Never add bodies to the main world that the moto doesn't need: even
  bodies that never touch it change the order of contacts. This is why `Dirt`
  has its own world.
- `moto.mirror` (1 or -1) flips the moto. Positions, angles and joint limits
  must take it into account.

## Sounds

The engine and the brakes are synthesized with Web Audio
(`services/engine_sound.coffee`, `brake_sound.coffee`): a gritty noise
following the skid speed, a thump when the suspensions compress fast, and a
knock at the end of their travel. The `engine_*` samples in `data/Sounds` are
not good enough; don't use them. `?sound=false` mutes the game.

## Checking changes

- Check visual changes in the browser on a few levels (ex. `?level=943` by
  day, `?level=5886` at night).
- `node test/check_levels.js --limit=60` (`XMOTO_URL` for another port)
  quickly checks that levels still load. `yarn test:levels` loads all ~3,400
  levels; it's slow, so run it only for parsing/loading changes.
- `yarn test:visual` compares screenshots of the current files with the last
  commit, or `--base=<commit>` (the clock, frames and `Math.random` are fixed).
  Run it before committing: the references are taken from the commit, never
  stored in git. Check that the differences are only the intended ones.

## Versions

Branches `pixijs-box2dweb`, `pixijs-planck` and `threejs-planck` are frozen
versions, deployed at js.xmoto.io/box2d, /planck and /threejs. Work happens on
`master`, deployed at the root of js.xmoto.io with `deploy.sh`.
