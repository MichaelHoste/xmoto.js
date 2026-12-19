# AGENTS.md: XMoto.js

HTML5 port of [XMoto](http://xmoto.tuxfamily.org/) that plays the original
levels (XML). CoffeeScript, PixiJS 8 for rendering. The README covers usage,
tests and deployment. This branch (`original-physics`) starts from
`pixijs-planck` (the version before Three.js) and replaces the physics of the
bike with a port of the original X-Moto physics.

## Workflow

Never commit, push or deploy on your own. Leave the changes in the working
tree: the user reviews them and says, for each feature, when to commit, push
or deploy.

## Physics of the bike

- `src/moto/bike_physics.coffee` is a port of `PlayerLocalBiker`
  (src/xmscene/BikePlayer.cpp of github.com/xmoto/xmoto), with the values of
  `bin/Physics/original.xml` (`Constants.physics`). `src/moto/ode.coffee` is
  the part of ODE (the version vendored by X-Moto) that it needs, and
  `src/moto/collision_system.coffee` is X-Moto's `CollisionSystem`.
- They reproduce the original to the last bit (32-bit floats with
  `Math.fround` where X-Moto uses `float`, ODE's row order and random
  shuffle). `yarn test:physics` compares them, step by step, with the
  original code compiled in C++ (`test/physics/reference_simulator`). Run it
  after any change in these 3 files.
- A physics step allocates as little as possible (100 per second: the garbage
  made Firefox pause on a phone): the rows and contacts of ODE are reused
  (`OdeWorld#row`, `BikePhysics#add_contact`), the collision checks have no
  closure and write their results in buffers (`normalize_into`,
  `intersect_line_circle_into`, `collide_circle` returns a reused list).
  Changes like these must keep the results bit for bit.
- Only the wheels touch the level (lines, solid on their left side: blocks are
  clockwise). The rider doesn't push the bike: he is pulled by springs and
  his head kills him. The world runs at 60% of the real time.
- Planck.js only holds the static level now (debug drawing). The bike isn't
  in it.
- Replays: only X-Moto's `.rpl` (see below): the positions of the bike, not
  the keys, so a change of the physics never breaks them.

## Levels: scripts and features

- `src/scripting/game_scene.coffee` is the port of the rules of X-Moto's
  `Scene` (Scene.cpp): each step of 1/100s runs the game clock (with the
  penalties), the zones and entities touched by the player, the script timers,
  `Tick()`, the blocks/entities moved by the script, then the physics, then the
  events of the step (deaths before wins: `execute_events`). Most `Game.*`
  functions create such an event, like in X-Moto.
- `src/lua/` is a Lua 5.1 interpreter (X-Moto opens base, math and table only).
  `yarn test:lua` compares it with the real Lua 5.1 on snippets and on the 748
  level scripts. `src/scripting/lua_game_api.coffee` is X-Moto's `LuaLibGame`.
- Top-level names are shared by all the files (one scope): never assign a local
  variable with the name of a top-level one of another file (ex. `F`, the
  `Math.fround` alias). `src/chipmunk/` uses `F32`.
- `src/chipmunk/` is the Chipmunk engine of X-Moto (physics blocks,
  `src/level_elements/physics_blocks.coffee`), `yarn test:chipmunk` compares it
  with the C version. `src/level_elements/particle_sources.coffee`: smoke,
  fire, sparkles, stars and debris.
- Ghosts don't run the script: they follow the positions of their replay.
- A checkpoint is drawn with `Checkpoint_0`, then `Checkpoint_1` (animated)
  once it's the checkpoint of the player (`Renderer::_GetSpriteDetails`;
  `Entities#update_checkpoint`, `GameScene#checkpoint`); no theme
  replacement for them.
- `node test/check_levels.js --scripted --steps=3000` runs every scripted level
  for 30s and lists the script errors (`test/script_errors.txt`).
- The bike calls the script hooks of X-Moto (`Moto#script_hooks`, for the
  bike that plays the level): `OnWheel1Touchs`/`OnWheel2Touchs` (+`By`) when
  a wheel starts or stops touching the level, `OnSomersault`/`OnSomersaultBy`
  (`SomersaultCounter`). Entities of size 0 are touched too (X-Moto does).
- The bike touches the entities of the cells around it (`EntityGrid`, X-Moto's
  grid of ~3x3m cells, in its order). `Moto#touching` is X-Moto's
  `m_EntitiesTouching`: an entity stays touched until the bike is around it
  again (a flower touched before a teleportation: the last strawberry wins).
- The main chunk of the script runs at the load, its actions are done at once
  and not recorded (X-Moto's replay doesn't exist yet). Watched, the script is
  loaded (no OnLoad, Tick, hooks or keys): its main chunk acts in the first
  step.
- Event fields never use `time` (the time of the event): `PenaltyTime` has
  `penalty`.
- The `Game.*` actions are typed events (`{ type: 'SetBlockPos', id, x, y }`,
  the names and values of X-Moto's `MGE_*` events), done by
  `GameScene#apply_event` and logged in `scene.recorded`, like X-Moto records
  them in its replays.

## Official X-Moto replays (.rpl)

- `src/moto/official_replay.coffee` reads them (`Replay::openReplay`, formats
  0, 1 and 3): the states of the bike 25 times per second (8-bit positions
  around the frame), the events of the level with their time, the finish time.
  `src/moto/official_ghost.coffee` plays them like X-Moto's `FileGhost`
  (4 states, cubic interpolation, 1 state out of 2). Watched (`follow`), the
  level isn't played (`GameScene#play_events`): the events of the replay are
  applied, and the bike jumps at the teleportations of the script
  (`SetPlayerPosition`) in the step of the event, with the camera moves
  (X-Moto's ghost jumps at the next state it reads: the camera looks at
  nothing for a few frames). A ghost isn't drawn between 2 steps more than
  5m apart. The engine sound of a watched replay: no keys in it, but X-Moto's
  RPM is the speed of the engine wheel × the throttle: above the min, the
  throttle is on; the speed of the wheel, the fastest of the one of the RPM
  and of the wheel rolling at the speed of the bike (coasting)
  (`ReplayBikePhysics#update_velocities`: `throttle`, `engine_wheel_speed`).
- World records: `records/` (not in git, kept by deploy.sh, uploaded apart
  with rsync) holds the world-record replays of xmoto.org and
  `records/records.json` (level file => player, time, replay), from
  `node test/replays/download_world_records.js`. The list of levels and the
  time panel show them, the level played has the ghost of the record
  (`options.world_record.replay`), `?level=N&record=watch` watches it.
- index.html: drop a .rpl on the page (shift: watch it), or `?rpl=url`
  (`&watch=true`). `data/Levels/levels.json` (level id => file) and
  `data/Levels/levels_list.json` (number and name of each level) come from
  `node test/replays/build_levels_index.js` (run it after adding levels).
- The level played: a dark pill in the container of the game (`#levels-block`
  in `#xmoto`, index.html): its number, its name (opens the list of
  levels, in the container too: shown in fullscreen) and the heart; a
  computer: at the top right of the game, shown and hidden with the bar
  (ReplayPlayer listens to the mouse on the container); a phone: the same
  element in the buttons at the top (`options.levels_block`, TouchControls,
  kept from a level to the next).
- The list of levels (`level_picker.js`, the pill of the level): filter
  by name or number (100ms after the typing; a × clears it), the best time of the player and the world record of
  each level. Double-click, Enter or Open (the see-through footer) plays the
  level; the play button before a time watches that run (Shift+Enter: the
  world record). Favorite levels (`LevelFavorites`, localStorage
  `xmoto-js-original-favorites`; a browser that never had any starts with
  level 943, removed it stays removed): a heart on each row, in the filter (only
  the favorites) and in the pill of the level. index.html
  keeps the level in the URL (`?level=N&record=watch`); without `?level=`, the
  page opens the last level played (localStorage
  `xmoto-js-original-last-level`, on any device), else level 943 (Green Hill
  Zone Act 1). While the list is open it keeps the keys (the game listens to
  the whole page). The arrows
  on the sides of the game go to the level before/after in the order of the
  list, even closed, only the favorites if it shows them (not the text of its
  filter: `LevelPicker#neighbour`; their title says which level and which
  list): the arrow nudges (blue), with X-Moto's button click (Button1,
  `LevelPicker.switch_sound`). At the end of the list, the arrow shakes (red)
  with a low "bonk" (`no_level_sound`).
- The bar at the bottom of the game (`src/replay_player.coffee`, hidden
  after 5s without moving the mouse, `IDLE_TIME`) is the same in both modes. Played:
  restart (like Enter), sound, fullscreen, and in its middle "Race" with a
  chip for the ghost of the best run ("Your best") and for the world record
  ("WR"): its name shows/hides the ghost (`Ghosts#toggle`, at once, where it
  is in its run; `Ghosts.enabled`, localStorage `xmoto-js-original-ghosts`,
  both on at first; the record is only downloaded when its switch is on),
  its ▶ watches that run (`options.watch_replay`). A watched replay has a player
  like a video: a click on the game plays/pauses, the bar has the timeline,
  time, speed ×0.5 to ×3, sound and fullscreen; Space and ←/→. In its
  middle, "Replay WR" / "Replay your best" (the `label` of the replay,
  else its player) blinks slowly on a blue pill (the replay is on), with a × that plays the level
  (`options.exit_replay`, given by index.html). The sound
  button mutes everything (`Sounds.muted`, localStorage
  `xmoto-js-original-muted`). `Level#time` goes at
  `Level#speed` and stops when `Level#paused`. The cursor of the timeline
  held, the replay waits at its time (paused: the engine fades out, no sound
  of the events), and goes on (or stays paused) where it's released, the
  engine at once at the speed of the new time (`EngineSound#snap`). Moving in time plays the steps
  (`Physics#step`) without drawing nor sound (`Level#silent`), from the start
  when going back: watched, the level only applies the recorded events, so
  it's the same at each time (the recorded positions of the physics blocks
  are only applied at the end of the move).
- The page: the logo "XMoto.io" above the game (the name for the root of
  xmoto.io; out of the layout, the game doesn't move): `images/logo.svg`
  (letters drawn as paths, no font), its dot is an empty slot where the page
  lays X-Moto's strawberry of the original theme, turning under the
  mouse (the logo is a little brighter then)
  (`images/strawberry.png`, its 26 frames from `Textures/Anims/Strawberry*`,
  CSS, `--unit` in style.css); a "Fork me" pill at the top right (the GitHub
  branch). Neither on a phone.
- `?fps=true` (`bind_fps_meter`, src/main.coffee): over the game, the frames
  per second, the time of `Level#update` and of `renderer.render` (on the
  processor), the pixels of the canvas, its size on the page and the
  resolution. `?resolution=1.5` (0.5 to 3, `renderer_resolution`) sets it, and
  `?antialiasing=false` turns off the antialiasing of the renderer.
  `GameSettings` (src/game_settings.coffee) holds these 3 settings: the URL
  wins, else on a phone the menu of the gear (TouchControls, localStorage
  `xmoto-js-original-settings`), else the defaults: antialiasing on a computer
  only, no meter, the resolution of the screen (`devicePixelRatio` between 1 and 2: a Mac
  2, `GameSettings.screen_resolution`). The meter appears or
  goes at once; the antialiasing and the resolution are the renderer's:
  closing the menu starts the level again (`$.xmoto.reload`).
  A message of the script draws its box again only when its size changes (its
  opacity is the one of the object: GameMessages#render).
- Phones and tablets (`mobile.js`, `options.mobile`, `src/touch_controls.coffee`):
  a touch screen without a mouse (`?mobile=true|false` forces it) gets the
  class `mobile` on `<html>`: the game fills the screen (`Level#fit_fullscreen`
  on the size of the container, drawn at up to 2 pixels per pixel of the
  page), the rest of the page is hidden. When the page stays upright the
  game is turned a quarter (`mobile-turned`, CSS): the touch zones follow
  (`elementFromPoint`). "Tap to
  play" first: the browsers only go fullscreen (the whole page) and lock the
  landscape (Android) after a tap; the level starts again. `TouchControls`,
  like the mobile games of the kind (Trials, Bike Baron, Hill Climb Racing):
  invisible zones close around their icons at the bottom (left thumb: lean
  back outside, lean forward inside; right thumb: brake inside, throttle
  outside; several fingers, a finger can slide), icons that show the action
  (a small bike leaning under a short arrow, pedals), a glow when pressed
  (only opacity and transform change in a press, the glow is a layer painted
  once: repainting the buttons made the game drop frames); the bike
  stopped (before the first touch, dead, at the flower), the icons, the
  buttons at the top and the pill of the ghosts are clear (the buttons as
  dark as the pill); riding, they get lighter in 2.5s (their icons and texts too, the heart a little red), the icon pressed
  stays bright; back to stopped, at once (`Moto#riding`: a key
  pressed since the start or the checkpoint; class `tc-riding` of the
  container, `TouchControls#update`; the registered CSS properties
  `--xm-dark`, `--xm-pad` and `--xm-content`: a button pressed changes at once); the change of direction is
  a tap anywhere else on the screen (just above the throttle too); at the
  top right the pill of the level, then the fullscreen (only when the game isn't),
  the settings (a gear: sound, antialiasing, resolution, show fps; the game
  waits while its menu is open, a value that isn't the default is blue) and
  restart in the corner (lit while pressed: a class, `tc-pressed`, not
  `:active`, which some phone browsers keep after the tap); the phone vibrates (Chrome on Android, not
  Firefox nor an iPhone: `TouchControls#vibrate`) a little for a strawberry
  (2 short pulses, softer than a long one) and more for a crash, played or
  watched (not while moving in time), in time with their sound (after the
  latency of the AudioContext, at most 200ms; no vibration for the landings:
  tried, disliked); the messages are smaller (16px, their lines stacked
  in pixels, those of the script a little higher than in X-Moto: under the
  bike, above the controls); a tap after a death (checkpoint, else
  restart). No tilt (leaning by turning the phone: tried, too difficult). The list of
  levels opens in the container of the game (turned with it), pauses the
  level played, and a tap opens a level (`options.mobile` of
  `LevelPicker`). On a phone the bar of a level played only keeps "Race" and
  the ghosts (bottom middle, lighter while riding, like the buttons at the
  top); a watched replay keeps its bar, with the
  buttons at the top right of a level played (a × to leave the replay in
  the corner of restart; the menu of the settings open, a tap beside it
  closes it); a tap on the game pauses or plays it and shows its bar, which
  stays while paused; playing, it goes after 5s, or at once by a tap on it
  beside its buttons. The
  engine sound (and the sounds of the list) plays in the AudioContext of
  pixi-sound: one stream of sound; it starts at the end of a tap
  (`EngineSound.unlock`: a touchstart/pointerdown isn't a gesture for the
  browser). On a phone the AudioContext of the page has a bigger buffer, or
  the sound crackles (mobile.js: `latencyHint: 0.08` for Chrome, `sampleRate:
  44100` for Firefox, which then converts it with its own 80ms buffer; found
  with the test switches and music.html of the branch sound-investigation). The renderer of the previous level is destroyed at
  each new level (its WebGL context). It can be installed on the home screen
  (`manifest.json`: fullscreen, landscape, `icons/`; the `apple-*` tags of
  index.html for iOS; no service worker, the install from the menu of Chrome
  doesn't need one): opened with `?app=true`. Opened fullscreen: class
  `mobile-app` (no fullscreen buttons); opened "standalone" (the status bar
  stays), the first tap asks the fullscreen. The game is drawn under the
  cutout of the camera too (`viewport-fit=cover`); nothing is moved out of
  it for now.
- The runs of the player are recorded as X-Moto replays
  (`src/moto/replay_recorder.coffee`, `Replay::storeState`, `storeBlocks`,
  `saveReplay_1`/`_3`, `Scene::getSerializedBikeState`,
  `SceneEvent::serialize`): each step after the events, the events of
  `scene.recorded` and, 25 times per second, the state (44 bytes); at the
  end, the last state and the finish time. Format 3 in the levels with
  physics blocks, else 1. X-Moto reads them (`X-Moto --replayInfos file`).
- The best run of each level is kept by the browser (`LocalRecords`,
  `src/utils/local_records.coffee`: IndexedDB `xmoto-js-original`, apart from
  the other versions on js.xmoto.io): its time and its .rpl. It becomes the
  ghost of the player (`Ghosts#personal`, if its switch is on), its time is under the chrono
  (once: X-Moto's "best of all the profiles / of the profile", then the world record: `options.world_record`, like
  `StateScene::setScoresTimes`) and in the list of levels ("Your best").
  A run back from a checkpoint isn't kept. At the end of a level, the level
  doesn't start again by itself (X-Moto's `StateFinished`): at the flower,
  `FinishPanel` (src/finish_panel.coffee) shows "Level #54", the time, "New World
  Record!" / "New Personal Record!", the run compared with the
  best one before it and with the world record (if its ghost is on), and Try
  again (Enter), Next level (→, `options.next_level`, the order of the
  arrows). The ghosts
  raced have a label under them (`GhostLabels`, X-Moto's ghost description
  without the player and the time): "Your best", "WR" or the `label` of `options.replays`.
  Each strawberry taken shows the difference with the same strawberry of
  these 2 ghosts ("+0.25", the biggest: `GameScene#show_ghost_time_diff`,
  X-Moto's `DisplayDiffFromGhost`; green when earlier, red when later, white
  in X-Moto; smaller than the other messages, 18px, 15 on a phone, a thin
  dark outline; in its own place, where X-Moto shows a message alone, not
  in the list of the messages: there, it moved them). The time panel (a long name of the world record cut with "…" at 45% of the
  width; its time: a `PIXI.BitmapText`, its font drawn once, a
  `PIXI.Text` changed at each frame was drawn again and sent to the graphics
  chip) writes the times like X-Moto 0.6.3:
  "00:12:34", "--:--:--" (the later sources: "00:12.34", "--:--"). `yarn test:recording`
  (`test/replays/check_recording.js`, `--xmoto=path` to also check the files
  with X-Moto) plays levels, saves the runs and reads them back.
- `yarn test:replays` (world-record check, `test/replays/check_replays.js`):
  the bike of the player follows a replay (`options.check_replay`,
  `ReplayBikePhysics` with `all_states`: a more precise interpolation than
  X-Moto's ghosts) while the level is played normally, and the events and the
  finish time are compared with those of the replay. Replays come from
  `~/.local/share/xmoto/Replays` (`--dir=`, ex. `--dir=records`). The replays
  only keep 25 positions per second, rounded (8 bits around the frame): 99.9%
  of the rebuilt positions are closer than 4cm (`test/replays/check_precision.js`
  measures it with our physics recorded like X-Moto does). A strawberry, a
  wrecker (the record holders skim them: the run goes on), a flower or the
  edge of a zone missed or touched by less than that is the precision of the
  replays, so is ±0.04s. Not in them: the keys (`Game.SetKeyHook`), the
  contacts of the wheels (`OnWheel*Touchs`), the random numbers, the rider
  facing the other way (X-Moto touches the zones with HeadP: the check
  simulates it, `ReplayBikePhysics#simulate_other_rider`, 99% closer than
  15cm), the positions during a direction change or just before a
  teleportation (guessed). The states are interpolated on the times of the
  steps: without the penalties (the clock of X-Moto jumps).
