XMoto.js
========

This project is a HTML5 Port of [XMoto](http://xmoto.tuxfamily.org/) using
[CoffeeScript](http://coffeescript.org), [PixiJS 8.18.1](https://pixijs.com) and [Planck.js 1.5](https://piqnt.com/planck.js/).

▶ [Click here to play](https://js.xmoto.io/planck/?level=943)

[![XMoto.js](image.jpg)](https://js.xmoto.io/planck/?level=943)

**This branch (`pixijs-planck`) is version 2: PixiJS and Planck.js**, before the
switch to Three.js. See [Versions](#versions) for the others.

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
| 1 | PixiJS 8 | Box2DWeb | [`pixijs-box2dweb`](https://github.com/MichaelHoste/xmoto.js/tree/pixijs-box2dweb) | [v1-pixijs-box2dweb](https://github.com/MichaelHoste/xmoto.js/releases/tag/v1-pixijs-box2dweb) | [js.xmoto.io/box2d](https://js.xmoto.io/box2d/) |
| 2 (this branch) | PixiJS 8 | Planck.js 1.5 | [`pixijs-planck`](https://github.com/MichaelHoste/xmoto.js/tree/pixijs-planck) | [v2-pixijs-planck](https://github.com/MichaelHoste/xmoto.js/releases/tag/v2-pixijs-planck) | [js.xmoto.io/planck](https://js.xmoto.io/planck/) |
| 3 | Three.js r187 | Planck.js 1.5 | [`threejs-planck`](https://github.com/MichaelHoste/xmoto.js/tree/threejs-planck) | [v3-threejs-planck](https://github.com/MichaelHoste/xmoto.js/releases/tag/v3-threejs-planck) | [js.xmoto.io/threejs](https://js.xmoto.io/threejs/) |

What changed in each version is described in its release. `master` is the continuation of the first stable `threejs-planck`.

## Demo

Master branch is frequently deployed here: http://js.xmoto.io

This branch is deployed here: https://js.xmoto.io/planck/

Add `debug=true` to the URL (ex. `?level=1&debug=true`) and have fun with the
simulation parameters. `fps=true` shows the frames per second, the time of an
update and of a render, and the resolution drawn (ex. on a phone);
`resolution=1.5` (0.5 to 3) sets the pixels drawn per pixel of the page (a
phone: 2 by default, else 1), and `antialiasing=false` turns off the smoothing
of the edges, to compare.
You can copy-paste the generated URL to keep the custom physics.

**Examples:**

 * [Tractor](https://js.xmoto.io/planck/?level=1010&debug=true&debug_physics=false&physics.bike_wheel_radius=0.55)
 * [Rodeo](https://js.xmoto.io/planck/?level=1010&debug=true&debug_physics=false&physics.bike_suspensions_spring=5000&physics.bike_suspensions_damp=30000)
 * [Physics](https://js.xmoto.io/planck/?level=1010&debug=true&debug_physics=true)
 * [Big Head](https://js.xmoto.io/planck/?level=1010&debug=true&debug_physics=true&physics.rider_head_size=0.5)
 * [Moon](https://js.xmoto.io/planck/?level=1010&debug=true&debug_physics=false&physics.world_gravity=3)
 * [Furious](https://js.xmoto.io/planck/?level=1010&debug=true&debug_physics=false&physics.engine_power_max=3000&physics.bike_wheel_roll_velocity_max=120&physics.rider_attitude_torque=20000&physics.simulation_speed_factor=0.9)
 * [Original](https://js.xmoto.io/planck/?level=943&debug=true&automatic_scale=false&manual_scale=false&default_scale.x=90&default_scale.y=-90&width=1024&height=768)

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

## Development

### Installation

 * ```brew install nodejs yarn``` to install NodeJS and YARN (on MacOS)
 * ```yarn install``` to install development dependencies

### Working environment

To compile to JavaScript in real-time:

    ./node_modules/.bin/coffee -j bin/xmoto.js -wc src/*.coffee src/*/*.coffee

To start web server on http://localhost:3001 :

    node server.js

Don't forget to restart the coffee command if you create new COFFEE files.

### Tests

#### Parsing & Loading of original levels

Load each level on a browser using Playwright and logs the failures.

    yarn test:levels                         # all levels (slow)
    node test/check_levels.js --limit=60     # only the first ones
    node test/check_levels.js --filter=l101  # only the files containing "l101"

The web server must be running (see above).

#### Physics of the bike

The physics of the bike and the rider are a port of the original X-Moto
(`src/moto/bike_physics.coffee`, `ode.coffee`, `collision_system.coffee`).
This test runs scenarios (`test/physics/scenarios`) and compares them, step by
step, with the code of the original game compiled in C++
(`test/physics/reference_simulator`, see `build.sh` to regenerate the
references):

    yarn test:physics

#### Scripts and physics blocks

The Lua scripts of the levels run on a Lua 5.1 interpreter (`src/lua/`), the
physics blocks on a port of X-Moto's Chipmunk (`src/chipmunk/`). Both are
compared with the original C code:

    yarn test:lua
    yarn test:chipmunk

And every scripted level can be run for 30 seconds in the game (the web server
must be running):

    node test/check_levels.js --scripted --steps=3000

#### Phones and tablets

On a touch screen, the game fills the screen in landscape (turned when the
phone stays upright), after a first tap ("Tap to play", which goes
fullscreen where the browser can). Touch zones: lean back (outside) and
forward (inside) under the left thumb, brake (inside) and throttle (outside)
under the right thumb; a tap anywhere else on the screen changes the
direction. The levels, the fullscreen, the settings (sound, antialiasing,
resolution, show fps) and restart at the top right.
`?mobile=true` (or `false`) forces it.

It can be installed on the home screen, and then opens like an app, on the
whole screen, on the last level played: on Android, Chrome's menu "Add to home
screen" (or "Install app"); on iPhone, Safari's Share button, "Add to Home
Screen".

#### Official X-Moto replays (world-record check)

Official replays (`.rpl`) can be watched in the game, or raced as a ghost:
drop a `.rpl` file on the page (with shift to watch it), or open
`?rpl=path/to/replay.rpl` (and `&watch=true`).

The world-record check plays the replays of the original game (by default
those of `~/.local/share/xmoto/Replays`, where X-Moto keeps the world records
it downloaded) through the rules of the levels of XMoto.js: the bike follows
the replay, the level is played normally, and the events (strawberries,
script actions) and the finish time are compared with those recorded by
X-Moto (the web server must be running):

    yarn test:replays
    node test/replays/check_replays.js --dir=path/to/replays --verbose

The replays only keep 25 positions per second, rounded: what the check takes
for their precision (4cm, the rider facing the other way 15cm) is measured
with our physics, recorded like X-Moto records its replays:

    node test/replays/check_precision.js

#### Your best runs

When you finish a level faster than before, the run is kept by the browser
(IndexedDB) as an X-Moto replay (`.rpl`, the same file as the original
game): it becomes your ghost on that level, its time is shown under the
chrono and in the list of levels ("Your best"). The check plays a few
levels, saves the runs and reads them back (`--xmoto=path/to/X-Moto` to also
have them read by X-Moto):

    yarn test:recording

#### World records of each level

The list of levels shows the world record of xmoto.org of each level (holder
and time): its play button watches it (`?level=189&record=watch` in the URL).
A level played has the ghost of its world record and of your best run: the
chips "Your best" and "WR" of the bar under the game show or hide them, their
▶ watches that run. The records are a copy of the replays of
xmoto.org, in `records/` (not in git, ~175 MB):

    node test/replays/download_world_records.js   # from X-Moto's cache of the high-scores list
    node test/replays/download_world_records.js --list=https://xmoto.org/highscores.xml

`deploy.sh` doesn't upload `records/` (it's not in git) but keeps it on the
server: upload it once (and after each new download) with

    rsync -r --progress records/ deploy@xmoto.io:/home/deploy/apps/xmoto_js/records/

(with `--sub`, into the subdirectory: `.../xmoto_js/planck/records/`).

#### Comparison with original X-Moto

Use the "Original" example of the [Demo](#demo) section to compare screen 1/1
with original X-Moto (same zoom/resolution).

### Rendering

Everything is drawn with PixiJS (WebGL), straight from the classes of each part
of the level (`src/level_elements/`) and of the moto (`src/moto/`). Parallax
layers are containers moved and scaled at their own speed by the camera
(`src/camera.coffee`), which zooms out with the speed of the moto. What the
camera doesn't see is hidden (`?debug=true&debug_culling=true` shows it).

### Physics

The physics run at a fixed 100 steps per second, whatever the refresh rate of
the screen (`src/physics.coffee`). The bike and the rider are a port of the
original X-Moto (`src/moto/bike_physics.coffee`): the frame and the wheels are
held by springs, only the wheels touch the lines of the blocks, and the rider
is a ragdoll pulled by springs whose head kills him. Planck.js only keeps the
static level, for `?debug=true&debug_physics=true`, which draws the level and
the bike like the "ugly mode" of X-Moto. All the values (gravity, engine,
suspensions...) are in `Constants.physics` (`src/constants.coffee`, from
`bin/Physics/original.xml` of X-Moto), and can be changed in the URL in debug
mode (ex. `?debug=true&physics.world_gravity=5&physics.bike_wheel_radius=0.5`).

### Sounds

The engine is synthesized with Web Audio (`src/services/engine_sound.coffee`).
The other sounds are samples (`data/Sounds`), placed in stereo and fading out
with their distance to the screen.

### Deployment

`deploy.sh` uploads a commit to a server with rsync (over SSH):

    ./deploy.sh deploy@xmoto.io                                  # HEAD on http://js.xmoto.io
    ./deploy.sh deploy@xmoto.io --sub planck --branch my-branch  # a branch on http://js.xmoto.io/planck/
    ./deploy.sh deploy@xmoto.io --sub planck --commit f1baaf9    # a specific commit
    ./deploy.sh deploy@xmoto.io --sub planck --uncommitted       # HEAD + uncommitted changes, to test before committing
    ./deploy.sh deploy@xmoto.io --dry-run                        # only show what would change

 * **Don't forget `--sub planck`**: without it, this version replaces the one at the root of https://js.xmoto.io.
 * Only the files of the commit are uploaded (untracked and ignored files never are).
 * `--sub` deploys an independent instance in a subdirectory (all paths in the game are relative). Deploying on the main directory never deletes these subdirectories.
 * The deployed commit is shown at the bottom of the page, with a link to it on GitHub.
 * Run `./deploy.sh --help` for all the options.

### Technical information

 * Replays are X-Moto's `.rpl` files (read by `src/moto/official_replay.coffee`, written by `src/moto/replay_recorder.coffee`)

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
* Should we trigger a small acceleration bump/sound/particles each time up is triggerd?
* Make the game playable on mobile (4 buttons or device rotation or volume buttons?)
* Manage 120fps on compatible screens by interpolating positions using Gaffer's fixed timestep: https://gafferongames.com/post/fix_your_timestep/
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
