XMoto.js
========

This project is a HTML5 Port of [XMoto](http://xmoto.tuxfamily.org/) using
[CoffeeScript](http://coffeescript.org), [Three.js r187](https://threejs.org) and [Planck.js 1.5](https://piqnt.com/planck.js/).

[![Looping on level 943](demo.webp)](https://js.xmoto.io/?level=943)

▶ [Click on the image to play the demo](https://js.xmoto.io/?level=943)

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
| 2 | PixiJS 8 | Planck.js 1.5 | [`pixijs-planck`](https://github.com/MichaelHoste/xmoto.js/tree/pixijs-planck) | [v2-pixijs-planck](https://github.com/MichaelHoste/xmoto.js/releases/tag/v2-pixijs-planck) | [js.xmoto.io/planck](https://js.xmoto.io/planck/) |
| 3 | Three.js r187 | Planck.js 1.5 | [`threejs-planck`](https://github.com/MichaelHoste/xmoto.js/tree/threejs-planck) | [v3-threejs-planck](https://github.com/MichaelHoste/xmoto.js/releases/tag/v3-threejs-planck) | [js.xmoto.io/threejs](https://js.xmoto.io/threejs/) |

What changed in each version is described in its release. `master` is the continuation of the first stable `threejs-planck`.

## Demo

Master branch is frequently deployed here: https://js.xmoto.io

Click on the "debug mode" button and have fun with the simulation parameters.
You can copy-paste the generated URL to keep the custom physics.

**Examples:**

 * [Tractor](https://js.xmoto.io/?level=1010&debug=true&debug_physics=false&left_wheel.radius=0.55)
 * [Rodeo](https://js.xmoto.io/?level=1010&debug=true&debug_physics=false&ground.restitution=1.5&left_suspension.lower_translation=-0.5&left_suspension.upper_translation=0.5&left_suspension.back_force=6&left_suspension.rigidity=2&right_suspension.lower_translation=-0.5&right_suspension.upper_translation=0.5&right_suspension.back_force=6&right_suspension.rigidity=1)
 * [Physics](https://js.xmoto.io/?level=1010&debug=true&debug_physics=true)
 * [Big Head](https://js.xmoto.io/?level=1010&debug=true&debug_physics=true&head.radius=0.7)
 * [Moon](https://js.xmoto.io/?level=1010&debug=true&debug_physics=false&gravity=5)
 * [Furious](https://js.xmoto.io/?level=1010&debug=true&debug_physics=false&moto_acceleration=40&biker_force=10&max_moto_speed=110&gravity=25&left_wheel.friction=10&ground.friction=3)
 * [Original](https://js.xmoto.io/?level=943&debug=true&automatic_scale=false&manual_scale=false&default_scale.x=90&default_scale.y=-90&width=1024&height=768)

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

    yarn test:levels

#### Visual regression

Takes 3 screenshots of 20 reference levels (`test/visual/levels.json`, picked
to cover parallax layers, animated/drifted skies, animated blocks, edges,
additive sprites, mirrored/rotated entities, ...) and compares them with what
the last commit draws. Time and frames are controlled by the test, and WebGL
runs on SwiftShader (CPU), so screenshots are identical from one run to the next.

    yarn test:visual                # current files vs last commit (diffs in test/visual/report/index.html)
    yarn test:visual --base=HEAD~3  # vs any commit, branch or tag
    yarn test:visual -g l943        # only some levels

The reference screenshots are not in git (too heavy): they are taken with the
code of the commit the first time, then kept in `test/visual/references/`. So
run the tests before committing: a visual change that's intended needs nothing
else, it's the new reference once committed.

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

Use the "Original" example of the [Demo](#demo) section to compare screen 1/1
with original X-Moto (same zoom/resolution).

### Rendering

All drawing goes through a thin rendering layer in Y-up world coordinates
(`src/render/render.coffee`), implemented with Three.js
(`src/render/three_backend.coffee`). Parallax layers and the sky are placed at
real depths and seen by a perspective camera, and the blocks of the ground get a
2.5D thickness that the moto and the sprites stand inside. Drag the mouse on the
game to turn around the moto. The camera zooms out with speed,
shakes on hard landings and shows more of the level in fullscreen.

The level is lit (normal maps generated from the textures, a headlight, fog on
far layers, soft blur), the wheels throw dust and dirt, specks float in the
air and the moto throws sparks. Every effect has a strength in `Constants`
that can be changed in debug mode (ex. `lighting.enabled=false`,
`extrude.enabled=false`, `dust=0`). Physics runs at a fixed 100 steps per
second and moving objects are drawn between steps, so the motion is smooth at
any refresh rate. Static meshes are merged into few draw calls, and what the
camera doesn't see is culled (`?debug=true&debug_culling=true` shows it).

### Deployment

`deploy.sh` uploads a commit to a server with rsync (over SSH):

    ./deploy.sh deploy@xmoto.io                                  # HEAD on https://js.xmoto.io
    ./deploy.sh deploy@xmoto.io --sub planck --branch my-branch  # a branch on https://js.xmoto.io/planck/
    ./deploy.sh deploy@xmoto.io --sub planck --commit f1baaf9    # a specific commit
    ./deploy.sh deploy@xmoto.io --sub planck --uncommitted       # HEAD + uncommitted changes, to test before committing
    ./deploy.sh deploy@xmoto.io --dry-run                        # only show what would change

 * Only the files of the commit are uploaded (untracked and ignored files never are).
 * `--sub` deploys an independent instance in a subdirectory (all paths in the game are relative). Deploying on the main directory never deletes these subdirectories.
 * The deployed commit is shown at the bottom of the page, with a link to it on GitHub.
 * Run `./deploy.sh --help` for all the options.

### Technical information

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
