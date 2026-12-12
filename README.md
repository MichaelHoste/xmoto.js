XMoto.js
========

This project is a HTML5 Port of [XMoto](http://xmoto.tuxfamily.org/) using
[CoffeeScript](http://coffeescript.org), [Three.js r187](https://threejs.org) and [Planck.js 1.5](https://piqnt.com/planck.js/).

▶ [Click here to play](https://js.xmoto.io/threejs/?level=943)

[![XMoto.js](image.jpg)](https://js.xmoto.io/threejs/?level=943)

This is the **first** part of a 2-parts project:
 1. [XMoto.js](https://github.com/MichaelHoste/xmoto.js) (this project!):
    JavaScript port of the game that need to be compatible with a lot of
    pre-existing levels (XML files) from the original game.
 2. [XMoto.io](https://github.com/MichaelHoste/xmoto.io): social XMoto
    game with a backend for scores, replays, etc.

XMoto.io will be built on top of XMoto.js, using Ruby on Rails, and both the
projects will co-evolve and interact in some parts.

More about the project development on http://xmoto.io
(not up-to-date but good intro).

## Versions

XMoto.js went through 3 versions. Each one is tagged, kept on its own branch
and still playable:

| Version | Rendering | Physics | Branch | Release | Play |
|---|---|---|---|---|---|
| 3 (current) | Three.js r187 | Planck.js 1.5 | [`threejs-planck`](https://github.com/MichaelHoste/xmoto.js/tree/threejs-planck) (and `master`) | [v3-threejs-planck](https://github.com/MichaelHoste/xmoto.js/releases/tag/v3-threejs-planck) | [js.xmoto.io/threejs](https://js.xmoto.io/threejs/) |
| 2 | PixiJS 8 | Planck.js 1.5 | [`pixijs-planck`](https://github.com/MichaelHoste/xmoto.js/tree/pixijs-planck) | [v2-pixijs-planck](https://github.com/MichaelHoste/xmoto.js/releases/tag/v2-pixijs-planck) | [js.xmoto.io/planck](https://js.xmoto.io/planck/) |
| 1 | PixiJS 8 | Box2DWeb | [`pixijs-box2dweb`](https://github.com/MichaelHoste/xmoto.js/tree/pixijs-box2dweb) | [v1-pixijs-box2dweb](https://github.com/MichaelHoste/xmoto.js/releases/tag/v1-pixijs-box2dweb) | [js.xmoto.io/box2d](https://js.xmoto.io/box2d/) |

**From 1 to 2: Box2DWeb → Planck.js (physics)**

 * Box2DWeb (an unmaintained port of Box2D from 2011) is replaced by
   Planck.js, a maintained JavaScript port of Box2D. Concave blocks are split
   into convex polygons (poly-decomp), and broken shapes of some levels
   (duplicate vertices, less than 3 vertices, malformed coordinates) are fixed
   or ignored with a warning.
 * 217 new levels and the latest textures, effects and themes of the original
   game.
 * First sounds: a synthesized engine, strawberries, death and end of level,
   with spatial sound.
 * Fullscreen button (and double-click), and `deploy.sh`.

**From 2 to 3: PixiJS → Three.js (rendering)**

 * The game draws through a thin rendering layer (`src/render/`) implemented
   with Three.js; PixiJS is gone. Static blocks and sprites are merged into
   fewer draw calls.
 * Depth: parallax layers and the sky at real depths, seen by a perspective
   camera (drag the mouse on the game to turn around the moto), camera effects
   (shakes, tilt, field of view with speed), and 2.5D blocks with a thickness
   the moto rides inside.
 * Light: relief from normal maps, a headlight and a tail light on the moto,
   fog and a soft blur on the far layers.
 * Particles: dust and dirt thrown by the wheels, specks floating in the air,
   sparks of metal scraping the ground.
 * Crashes: the rider falls as a ragdoll, and the moto can lose its wheels.
 * Smooth motion at any refresh rate (drawn between physics steps), the
   fullscreen shows more of the level, braking sounds, and the timer is drawn
   by Three.js at the bottom of the screen.
 * Visual regression and rendering performance tests.

The details of the rendering are in [Rendering](#rendering) below.

## Demo

Master branch is frequently deployed here: http://js.xmoto.io

This branch is deployed here: https://js.xmoto.io/threejs/

Click on the "debug mode" button and have fun with the simulation parameters.
You can copy-paste the generated URL to keep the custom physics.

**Examples:**

 * [Tractor](https://js.xmoto.io/threejs/?level=1010&debug=true&debug_physics=false&left_wheel.radius=0.55)
 * [Rodeo](https://js.xmoto.io/threejs/?level=1010&debug=true&debug_physics=false&ground.restitution=1.5&left_suspension.lower_translation=-0.5&left_suspension.upper_translation=0.5&left_suspension.back_force=6&left_suspension.rigidity=2&right_suspension.lower_translation=-0.5&right_suspension.upper_translation=0.5&right_suspension.back_force=6&right_suspension.rigidity=1)
 * [Physics](https://js.xmoto.io/threejs/?level=1010&debug=true&debug_physics=true)
 * [Big Head](https://js.xmoto.io/threejs/?level=1010&debug=true&debug_physics=true&head.radius=0.7)
 * [Moon](https://js.xmoto.io/threejs/?level=1010&debug=true&debug_physics=false&gravity=5)
 * [Furious](https://js.xmoto.io/threejs/?level=1010&debug=true&debug_physics=false&moto_acceleration=40&biker_force=10&max_moto_speed=110&gravity=25&left_wheel.friction=10&ground.friction=3)

## Usage

 * Upload "data", "lib" and "bin" folders on a static web server
 * Include all the JavaScript files of `/lib/` and `/bin/xmoto.js` on your web page.
 * Call ```$.xmoto('l1.lvl')``` or ```$.xmoto('l1.lvl', options)``` where "l1.lvl" is the name of the level and the options are:

```
{
  container: '#xmoto'   # game selector (empty div)
  loading:   '#loading' # loading selector
  width:     800
  height:    600
  data_path: 'data'     # path of the data folder, relative to the page
}
```

## Vision / Inspiration

Use XMoto port as starting point to create a 2D sandbox game:

 * That is modular enough for most 2D physics game.
 * With a level editor (1 click to switch between game and in-game editor).
 * With accessible community levels (and games?).

Inspirations:

 * [Algodoo](https://www.algodoo.com) - Physics sandbox
 * [Dreams](https://www.playstation.com/fr-fr/games/dreams/) - Game, community and editor
 * [Line Rider](https://www.linerider.com/) / [Free Rider](https://www.freeriderhd.com/) - Physics, community
 * [Trackmania](https://store.steampowered.com/app/11020/TrackMania_Nations_Forever/) - Lightweight levels/replays + editor
 * [Geometry Dash](https://store.steampowered.com/app/322170/Geometry_Dash/) for simplicity, community
 * [Fancade](https://www.fancade.com/) for community, in-game editor
 * [Escape Simulator](https://store.steampowered.com/app/1435790/Escape_Simulator/) for community, in-game editor

## Developpment

### Installation

 * ```brew install nodejs yarn``` to install NodeJS and YARN (on MacOS)
 * ```yarn install``` to install development dependencies

### Working environnement

To compile to JavaScript in real-time:

    ./node_modules/.bin/coffee -j bin/xmoto.js -wc src/*.coffee src/*/*.coffee

To start web server on http://localhost:3001 :

    node server.js

Add `?sound=false` to the URL to play without sound.

The engine (`src/services/engine_sound.coffee`) and the brakes
(`src/services/brake_sound.coffee`) are synthesized with Web Audio: the wheels
sliding on the ground when braking make a gritty noise following the skid speed,
and the suspensions make a low thump when they compress fast (the front diving
when braking, landings), with a knock at the end of their travel.

Don't forget to restart the coffee command if you create new COFFEE files.

### Tests

#### Parsing & Loading of original levels

Load each level on a browser using Playwright and logs the failures.

    yarn test:levels

#### Visual regression

Takes 3 screenshots of 20 reference levels (`test/visual/levels.json`, picked
to cover parallax layers, animated/drifted skies, animated blocks, edges,
additive sprites, mirrored/rotated entities, ...) and compares them with the
saved ones in `test/visual/screenshots/`. Time and frames are controlled by the
test, and WebGL runs on SwiftShader (CPU), so screenshots are identical from one
run to the next.

    yarn test:visual          # compare (diffs in test/visual/report/index.html)
    yarn test:visual:update   # save new reference screenshots

Only update the references when a visual change is intended.

#### Rendering performance

Rides 7 levels with the throttle held for 5 seconds (camera effects on, like
in the game) and reports WebGL draw calls, CPU time and frame time. The ride
is deterministic, so draw calls can be compared between commits and renderers.
Reference numbers are in `test/perf_baseline.json` (with the last numbers of
the former PixiJS renderer, for comparison). Draw calls are exact;
timings depend on what else the machine is doing, so compare timings measured
back to back.

    yarn test:perf                       # SwiftShader (CPU WebGL)
    yarn test:perf --gpu                 # real GPU
    yarn test:perf --scenario=path       # camera path through the level instead of a ride
    yarn test:perf --no-optimize         # without mesh merging
    yarn test:perf --save                # update test/perf_baseline.json

See `test/perf.js` for all the options.

#### Comparison with original X-Moto

Use this link to compare screen 1/1 with original X-Moto (same zoom/resolution):

    http://localhost:3001/?level=943&debug=true&automatic_scale=false&manual_scale=false&default_scale.x=90&default_scale.y=-90&width=1024&height=768

### Rendering

All drawing goes through a thin rendering layer (`src/render/render.coffee`)
in Y-up world coordinates, implemented with Three.js in
`src/render/three_backend.coffee`. XMoto.js was first rendered with PixiJS: the
Three.js backend reproduces its rendering (the reference screenshots of the
visual tests were made with it, Three.js matches them within a few pixels).

With Three.js, parallax layers and the sky are placed at real depths and seen
by a perspective camera (`Constants.depth`, see `src/camera.coffee`). At rest
it looks exactly like the flat rendering; rotating the camera shows the depth
between layers: hold the mouse button on the game and drag to turn around the
moto (up to 25° sideways and 15° up/down; the camera comes back when the
button is released), or use the debug
parameters:

    http://localhost:3001/?level=943&debug=true&camera.yaw=-30
    http://localhost:3001/?level=943&debug=true&camera.pitch=25
    http://localhost:3001/?level=943&debug=true&camera.roll=12&camera.yaw=15
    http://localhost:3001/?level=943&debug=true&depth=false

On top of that, camera effects (`src/camera_effects.coffee`) shake the camera
on hard landings and crashes, tilt it a few degrees with the moto velocity and
widen the field of view with speed. Their strength can be changed (or set to 0)
with `camera_effects.shake`, `camera_effects.tilt` and `camera_effects.speed_fov`
in debug mode. They are disabled in the visual tests.

The camera zooms out with the speed (50% at most) and the zoom is reset on
restart; the mouse wheel zoom only works in debug mode. In fullscreen, the
camera shows 1.5x more of the level than in the window
(`Constants.fullscreen_zoom_out`, see `Level.scale_for_size`).

The blocks of the ground (the ones the moto collides with, also `islayer` blocks
without layer, drawn in front of the moto) are 2.5D (`Constants.extrude`): side walls built with
`THREE.ExtrudeGeometry` go back from each block (60 px), so turning the camera
shows their thickness (top of the ground, sides of the platforms). Walls under an edge use the edge texture (not under overlay edges like "darken", see `Render.overlay`), also when the edge belongs to
another block that follows the side of the block (some levels draw the grass as
a separate block in a layer moving with the level). Their front
edge is shaded like a rounded edge (16 px). The walls are
drawn before every front face. Everything else stays flat, in its 2D draw
order: far parallax layers at their depth, what's drawn behind the level
(layers moving exactly with it, `background="true"` blocks) at the back of the
thickness, behind the moto, and what's drawn in front of it (layers moving with
it) on the front plane. The moto and
the sprites stand inside that thickness: the moto (and strawberries, wreckers,
...) in the middle, background sprites further back, foreground sprites closer
to the front (`extrude.entities=false` keeps them on the front plane). They are
seen with the same true perspective as the walls (`Layers.entity_group`), so
they stand on the top of the ground at their depth from any point of view. Blocks of
the level hide what stands behind them (ex. the bottom of the wheels seen from
below): their walls and front faces write the depth buffer, and the moto and
sprites test it (`ThreeBackend.DEPTH_MODES`, everything else keeps the draw
order). Edges sticking out of their block (grass hanging under a platform or
on a steep side) hide them too, with an invisible copy that writes the depth of
their opaque pixels only (their soft borders don't change). A soft shadow lies under each wheel on the top of the ground, and fades
out when the wheel leaves it. The level limits
(the floor at the start of some levels) get the same thickness. Disable it in
debug mode with `extrude.enabled=false`; it is off in the visual tests.

Physics runs at a fixed 100 steps per second, and moving objects (moto, rider,
ghosts, dirt, camera target) are drawn between the last two steps
(`Constants.interpolation`, see `Physics.position`), so the motion is smooth at
any screen refresh rate (Gaffer's fixed timestep). Physics and replays don't
change.

The rear wheel throws dust under throttle: a light trail when it grips, a big
cloud when it spins in place (standing starts, climbs), and
skidding wheels raise low dust when braking, which rolls past the moto as it
slows down
(`src/moto/particles.coffee`, `Constants.dust`): light puffs, a bit colored like the
ground, lit like the level, all drawn in one draw call (`Render.particles`).

Specks of dust float in the air, drifting with the wind, slowly appearing and
fading away, colored like the sky (dimmer at night): most of
them inside the thickness of the ground, which hides them, some further back,
and a few in front of the level (`Motes` in the same file, `Constants.air`), and the corners of
the image can be darkened (`ThreeVignette`, `Constants.vignette`, off by default). In the
depth view, the far layers are softly blurred, like a camera focused on the moto,
the farthest ones (parallax below 0.15) more than the others (below 0.5), and
the sky stays sharp (`Layers.blurred_layers`, `Constants.focus`): the scene is
drawn in its order, in runs of the same blur, each blurred run alone in an
antialiased image laid over what's already drawn (`ThreeFocus`). All three are off
in the visual tests (`air`, `vignette` and `focus` options).

Wheels that slip on the ground (spinning in place when accelerating, locked
when braking) also throw small pieces of ground (`Dirt` in the same file,
`Constants.dirt`). They are physics bodies: they bounce and settle on the
blocks but never touch each other, take the color of a pixel of the block
texture, and disappear after 1.5 to 3 s. They live in their own physics world,
with a copy of the ground: even bodies that never touch the moto change the
order of its contacts in a shared world, and runs would no longer be
reproducible.

The level is lit (`src/level_elements/lighting.coffee`, `Constants.lighting`):

 * An ambient light and a "sun" from the upper-left add up, on a flat surface,
   to exactly the light of the unlit rendering, so levels keep their look.
 * Block, edge and limit textures get relief from normal maps generated at
   load time (texture brightness used as height).
 * The moto has a headlight, strong in dark levels and subtle in bright ones,
   and a small red tail light.
 * Far parallax layers fade toward the average color of the sky (fog).

Try `?level=5886` (night) and `?level=943` (day). Each effect has a strength in
debug mode (`lighting.normal_maps`, `lighting.headlight`, `lighting.taillight`, `lighting.fog`,
`lighting.ambient`), or `lighting.enabled=false`. Lighting is off in the
visual tests (`VISUAL_LIGHTING` enables it with overrides).

With Three.js every mesh/sprite is a draw call, so once a level is built, consecutive blocks, edges, limits and
static sprites (entities) of a layer that share textures are merged into one
mesh (`ThreeBackend.optimize`). Tints are vertex colors, and hidden members of
a merged mesh (culled blocks, picked strawberries) are collapsed, so visibility
stays exact.

Culling: blocks, edges, sprites, limits and the moto are hidden when the camera
doesn't see them, testing their 3D box (their outline, from the front to the
back of their thickness, in their own group: parallax layers, depths) against
the view volume of the camera of the frame (`ThreeRenderer.sees`, prepared by
`Camera.place_layers`), whatever its angle, field of view or depth. With
`?debug=true&debug_culling=true`, only the middle 60% of the screen counts as
seen (greyed), and the tested boxes are drawn in 3D.

Three.js only ships ES modules, so `lib/three-0.187.0.min.js` is a global
`THREE` build made with esbuild:

    npm pack three@0.187.0 && tar xzf three-0.187.0.tgz
    npx esbuild package/build/three.module.js --bundle --minify --format=iife --global-name=THREE --outfile=lib/three-0.187.0.min.js

### Deployment

`deploy.sh` uploads a commit to a server with rsync (over SSH):

    ./deploy.sh deploy@xmoto.io                                  # HEAD on http://js.xmoto.io
    ./deploy.sh deploy@xmoto.io --sub planck --branch my-branch  # a branch on http://js.xmoto.io/planck/
    ./deploy.sh deploy@xmoto.io --sub planck --commit f1baaf9    # a specific commit
    ./deploy.sh deploy@xmoto.io --sub planck --uncommitted       # HEAD + uncommitted changes, to test before committing
    ./deploy.sh deploy@xmoto.io --dry-run                        # only show what would change

 * Only the files of the commit are uploaded (untracked and ignored files never are).
 * `--sub` deploys an independent instance in a subdirectory (all paths in the game are relative). Deploying on the main directory never deletes these subdirectories.
 * The deployed commit is shown at the bottom of the page, with a link to it on GitHub.
 * Run `./deploy.sh --help` for all the options.

### Technical informations

 * Implementation of replays is described [here](https://github.com/MichaelHoste/xmoto.js/issues/8)

## COVID-XMoto

Many years after this project was shelved, and out of nowhere, 
[James Fator](https://jamesfator.com/) decided to fork this project to make 
a heavily modified version of XMoto.js, dedicated to the somewhat strange 
years of the COVID virus.

<a href="http://covid.xmoto.io">
  <img src="http://xmoto.io/img/xmoto-covid.png" width="700" title="COVID-XMoto" />
</a>

<br/>

The COVID-19 confirmed cases timeseries has become a mountain of flags 
which you must climb with your motorcycle! Can you win the race for the cure?

* [Play COVID-XMoto](http://covid.xmoto.io)
* [The COVID-XMoto fork](https://github.com/JamesFator/COVID-XMoto)

Thanks again to James Fator for this nice project! I'm always happy to see that 
open-sourcing side projects can lead to unexpected things. 

Please visit his personal website for other cool projects: https://jamesfator.com/

## TODO

* Adjust the camera a bit (player more on the borders of the camera, less zoom)
* Improve moto sound (less high-piteched?)
* Adjust Y position for stereo/volume? Needed?
* Add grip (blocks)
* Use WheelJoint instead of RevoluteJoint and PrismaticJoint?
* Test other themes (where are assets?)
* Manage checkpoints
  * 7663 is an easy one to trigger
  * Keep momentum ?
  * http://wiki.xmoto.tuxfamily.org/index.php?title=Notes_on_Checkpoints
* Shouldn't `assets.get_url(texture_name)` be `assets.get_url(texture_file)`?
* Attach texture_params directly to blocks, entities etc? Instead of adding the params one by one?
  => performance.now(), Date.now() or Ticker? (see PR)
  * http://wiki.xmoto.tuxfamily.org/index.php?title=Others_tips_to_make_levels
* Create selector of levels by name
* Should we trigger a small acceleration bump/sound/particles each time up is triggerd?
* Make the game playable on mobile (4 buttons or device rotation or volume buttons?)
* Good inspiration to draft Blocks in editor: https://schteppe.github.io/poly-decomp.js or https://poly-decomp-es.vercel.app/
* This game has nice wheels physics (+sound) https://robertw.itch.io/meltdown-escape 
* Adjust the height of the driver (less bumpy!? Height of sprite? Compare values?)
* Create alternative box2D physics using DIV elements on screen to make the moto moves on websites.
* Add specs for Physics methods (deduplicate etc.)
* QR Code with mobile access:
 - for timing?
 - for complete card?
 - for inviting people?
 - for controlling with phone?
 - for other functionality?

[and other stuffs](https://github.com/MichaelHoste/xmoto.js/issues)
