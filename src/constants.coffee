
class Constants

  # GENERAL

  @debug             = false # Panel on the right to debug everything
  @debug_physics     = false # "Ugly" mode to debug physics
  @debug_culling     = false # Debug culling of sprites
  @hooking           = false # Hooking is a special trick in XMoto that allow the bike
                             # to "hook" on blocks (http://www.youtube.com/watch?v=ebCgtnm_1m0)
                             # (no collisions and no kill except for head)
  @gravity           =  9.81 # Default gravity of the game
  @max_moto_speed    = 70.00 # Max rotation speed of the wheels. Limit the max speed of the moto
  @air_density       =  0.02 # Friction of air
  @moto_acceleration =  9.00 # Acceleration of moto
  @biker_force       = 11.00 # Force of biker when he rotates the moto

  # REPLAYS

  @replay_key_step = 100         # Key step every x steps during replay to beat non-deterministic behaviour (100 = 1s)
                                 # See https://github.com/MichaelHoste/xmoto.js/issues/8
  @replay_key_step_precision = 4 # Number of decimals when saving key step position

  # DISPLAY

  @automatic_scale = true # camera zoom and dezoom when moto speed changes
  @manual_scale    = true # camera zoom and dezoom when player scrolls up and down, debug mode only!
  @default_scale   =      # default zoom of the camera
    x:  70.0
    y: -70.0
  @interpolation       = true # moving objects drawn between physics steps: smooth at any refresh rate (see Physics.position)
  @fullscreen_zoom_out = 1.5  # the full screen shows 1.5x more of the level than the window (linear in between, see Level.scale_for_size)

  # Parallax layers and sky are placed at real depths and seen by a perspective
  # camera (false = flat orthographic rendering). At rest, both look the same.
  @depth  = true
  @camera =        # perspective camera (angles in degrees, try ?debug=true&camera.pitch=20&camera.yaw=-25)
    fov:   45      # vertical field of view
    yaw:   0       # rotation around the vertical axis of the screen center (left/right)
    pitch: 0       # rotation around the horizontal axis of the screen center (up/down)
    roll:  0       # rotation around the view axis

  @lighting =       # lit rendering (see lighting.coffee)
    enabled:     true
    ambient:     0.55 # share of the light coming from everywhere (1 = flat, no relief)
    normal_maps: 1.0  # strength of the relief generated from block/edge textures (0 = off)
    headlight:   1.0  # moto headlight (0 = off)
    taillight:   1.0  # red glow and light at the rear of the moto (0 = off)
    fog:         1.0  # fog on far parallax layers, depth view only (0 = off)

  @extrude =        # 2.5D blocks, depth view only (see Blocks.build_walls)
    enabled:  true
    depth:    60     # thickness of the blocks (pixels at the default zoom)
    entities: true   # moto and sprites inside the thickness (see Layers.entity_depth)

  @dust     = 1.0  # dust thrown by the rear wheel (amount, 0 = off), see Particles
  @dirt     = 1.0  # small pieces of ground thrown by slipping wheels, physics bodies (amount, 0 = off), see Dirt
  @sparks   = 1.0  # sparks of the moto scraping the ground, mostly after a crash (amount, 0 = off), see Sparks
  @air      = 1.0  # specks floating in the air in front of the level (amount, 0 = off), see Motes
  @vignette = 0    # corners of the image darkened: strength, 0 = off (no pass at all, no cost), ex. 0.35; see ThreeVignette
  @focus    = 0.50 # far layers softly blurred, the farthest more, depth view only: 0.0 (off) to 1.0 (full blur: 1.4 px on the farthest layers, 0.6 px on the others); 0.50 = half of it, see Layers.blurred_layers

  @camera_effects = # depth only (see camera_effects.coffee)
    enabled:   true
    shake:     1.0  # strength of the shakes on hard landings and crashes (0 = off)
    tilt:      1.0  # strength of the camera rotation following the moto velocity (0 = off)
    speed_fov: 1.0  # strength of the field of view widening with speed (0 = off)

  # MOTO PARTS

  @body =
    density:     1.5
    restitution: 0.5
    friction:    1.0
    position:
      x: 0.0
      y: 1.0
    vertices: [
      { x:  0.40, y: -0.30 }
      { x:  0.50, y:  0.40 }
      { x: -0.75, y:  0.16 }
      { x: -0.35, y: -0.30 }
    ]
    collisions: true
    texture:       'playerbikerbody.png'
    ghost_texture: 'ghostbikerbody.png'
    texture_size:
      x: 2.0
      y: 1.0

  @left_wheel =
    radius:      0.35
    density:     1.5 # | density and friction: the values the wheels always had (they used to take the body's ones by mistake)
    restitution: 0.3 # | (less bouncy than the body: 0.5)
    friction:    1.0 # /
    position:
      x: -0.70
      y:  0.48
    collisions: true
    texture:       'playerbikerwheel.png'
    ghost_texture: 'ghostbikerwheel.png'

  @right_wheel =
    radius:      0.35
    density:     1.5 # | density and friction: the values the wheels always had (they used to take the body's ones by mistake)
    restitution: 0.3 # | (less bouncy than the body: 0.5)
    friction:    1.0 # /
    position:
      x: 0.70
      y: 0.48
    collisions: true
    texture:       'playerbikerwheel.png'
    ghost_texture: 'ghostbikerwheel.png'

  @left_axle =
    density:     1.0
    restitution: 0.5
    friction:    1.0
    position:
      x: 0.0
      y: 1.0
    vertices: [
      { x: -0.10, y: -0.30 }
      { x: -0.25, y: -0.30 }
      { x: -0.80, y: -0.58 }
      { x: -0.65, y: -0.58 }
    ]
    collisions: true
    texture:       'rear1.png'
    ghost_texture: 'rear_ghost.png'
    texture_anchor: # end on the frame, relative to the center of the body
      x: -0.11
      y: -0.30
    texture_thickness: 0.14
    texture_overhang:  0.08 # length past the center of the wheel

  @right_axle =
    density:     1.5
    restitution: 0.5
    friction:    1.0
    position:
      x: 0.0
      y: 1.0
    vertices: [
      { x: 0.58, y: -0.02 }
      { x: 0.48, y: -0.02 }
      { x: 0.66, y: -0.58 }
      { x: 0.76, y: -0.58 }
    ]
    collisions: true
    texture:       'front1.png'
    ghost_texture: 'front_ghost.png'
    texture_anchor:
      x: 0.52
      y: 0.025
    texture_thickness: 0.07
    texture_overhang:  0.045

  # RIDER PARTS

  @head =
    density:     0.4
    restitution: 0.9 # | rider parts bounce after a crash (they only touch the ground once
                     # | the rider is dead, except the feet, see lower_leg)
    friction:    1.0
    position:
      x: -0.17
      y:  2.32
    radius:     0.18
    collisions: true

  @torso =
    density:     0.4
    restitution: 0.9 # |
    friction:    1.0
    position:
      x: -0.23
      y:  1.93
    angle: -8.1 * Math.PI/180
    vertices: [
      { x:  0.10, y: -0.58 }
      { x:  0.12, y:  0.16 }
      { x: -0.19, y:  0.23 }
      { x: -0.17, y: -0.58 }
    ]
    collisions: true
    texture:       'playertorso.png'
    ghost_texture: 'ghosttorso.png'
    texture_size:
      x: 0.48
      y: 1.27

  @lower_leg =
    density:     0.4
    restitution: 0.0 # (the feet touch the ground while riding: 0.9 once the rider is dead, see Rider.go_limp)
    friction:    1.0
    position:
      x:  0.16
      y:  0.94
    angle: -24.8 * Math.PI/180
    vertices: [
      { x:  0.22, y: -0.35 }
      { x:  0.22, y: -0.29 }
      { x:  0.00, y: -0.21 }
      { x:  0.02, y:  0.35 }
      { x: -0.18, y:  0.35 }
      { x: -0.15, y: -0.35 }
    ]
    collisions: true
    texture:       'playerlowerleg.png'
    ghost_texture: 'ghostlowerleg.png'
    texture_size:
      x: 0.43
      y: 0.70

  @upper_leg =
    density:     0.4
    restitution: 0.9 # |
    friction:    1.0
    position:
      x: -0.07
      y:  1.30
    angle: -16.6 * Math.PI/180
    vertices: [
      { x:  0.40, y: -0.15 }
      { x:  0.40, y:  0.08 }
      { x: -0.40, y:  0.15 }
      { x: -0.40, y: -0.09 }
    ]
    collisions: true
    texture:       'playerupperleg.png'
    ghost_texture: 'ghostupperleg.png'
    texture_size:
      x: 0.77
      y: 0.30

  @lower_arm =
    density:     0.4
    restitution: 0.9 # |
    friction:    1.0
    position:
      x:  0.08
      y:  1.52
    angle: -20.6 * Math.PI/180
    vertices: [
      { x:  0.30, y: -0.08 }
      { x:  0.30, y:  0.04 }
      { x: -0.32, y:  0.08 }
      { x: -0.32, y: -0.07 }
    ]
    collisions: true
    texture:       'playerlowerarm.png'
    ghost_texture: 'ghostlowerarm.png'
    texture_size:
      x: 0.57
      y: 0.22

  @upper_arm =
    density:     0.4
    restitution: 0.9 # |
    friction:    1.0
    position:
      x: -0.16
      y:  1.87
    angle: 11.3 * Math.PI/180
    vertices: [
      { x:  0.08, y: -0.34 }
      { x:  0.08, y:  0.26 }
      { x: -0.10, y:  0.30 }
      { x: -0.09, y: -0.34 }
    ]
    collisions: true
    texture:       'playerupperarm.png'
    ghost_texture: 'ghostupperarm.png'
    texture_size:
      x: 0.22
      y: 0.65

  # MOTO JOINTS

  @left_suspension =
    angle:
      x: 0.0,
      y: 1.0
    lower_translation: -0.03
    upper_translation:  0.20
    back_force:         3.00
    rigidity:           8.00

  @right_suspension =
    angle:
      x: -0.2
      y:  1.0
    lower_translation: -0.01
    upper_translation:  0.20
    back_force:         3.00
    rigidity:           4.00

  # RIDER JOINTS

  @ankle =
    position:
      x:  0.00
      y:  0.63

  @wrist =
    position:
      x:  0.30
      y:  1.45

  @knee =
    position:
      x:  0.30
      y:  1.20

  @elbow =
    position:
      x: -0.10
      y:  1.60

  @shoulder =
    position:
      x: -0.20
      y:  2.10

  @hip =
    position:
      x: -0.30
      y:  1.40

  # GROUND

  @ground =
    density:     1.0
    restitution: 0.2
    friction:    1.2

  # CHAIN REACTION OF SOME ATTRIBUTES

  @chain_reaction: ->
    # If hooking == true, no collisions !
    if @hooking == true
      for element in ['body', 'left_axle', 'right_axle', 'torso',
                      'lower_leg', 'upper_leg', 'lower_arm', 'upper_arm']
        Constants[element].collisions = false

  @chain_reaction()
