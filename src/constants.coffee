
class Constants

  # GENERAL

  @debug             = false # Panel on the right to debug everything
  @debug_physics     = false # "Ugly" mode to debug physics
  @debug_culling     = false # Debug culling of sprites
  @music             = true  # music of the levels (<music name=""/>, Game.PlayMusic)

  # REPLAYS

  @replay_key_step = 100         # Key step every x steps during replay to beat non-deterministic behaviour (100 = 1s)
                                 # See https://github.com/MichaelHoste/xmoto.js/issues/8
  @replay_key_step_precision = 4 # Number of decimals when saving key step position

  # DISPLAY

  @automatic_scale = true # camera zooms out at high speed (X-Moto's active zoom)        (can be both)
  @manual_scale    = true # camera zoom and dezoom when player scrolls up and down (can be both)
  @default_scale   =      # default zoom of the camera (pixels per meter): like X-Moto on a
    x:  72.0             # 600px-high screen (zoom 0.24: the screen is 2/0.24 = 8.33m high)
    y: -72.0

  # PHYSICS OF THE BIKE AND THE RIDER
  # Values of the original X-Moto (bin/Physics/original.xml), see BikePhysics.

  @physics =
    world_erp:                       0.3
    world_cfm:                       0.000001
    world_gravity:                   9.81
    simulation_speed_factor:         0.6    # the world runs at 60% of the real time
    simulation_step_iterations:      10
    bike_wheel_radius:               0.35
    bike_wheel_base:                 1.4
    bike_wheel_mass:                 10.0
    bike_wheel_roll_resistance:      1.0
    bike_wheel_roll_resistance_max:  20.0
    bike_wheel_roll_velocity_max:    60.0   # max rotation speed of the engine wheel (rad/s)
    bike_wheelblock_grip:            20.0   # grip of the blocks (<physics grip=""> of a block, 20 by default)
    rider_elbow_x:                  -0.1
    rider_elbow_y:                   0.6
    rider_hand_x:                    0.3
    rider_hand_y:                    0.45
    rider_shoulder_x:               -0.2
    rider_shoulder_y:                1.1
    rider_lowerbody_x:              -0.3
    rider_lowerbody_y:               0.4
    rider_knee_x:                    0.3
    rider_knee_y:                    0.2
    rider_foot_x:                    0.0
    rider_foot_y:                   -0.37
    rider_head_size:                 0.18
    rider_neck_length:               0.22
    bike_rear_suspension_anchor_x:  -0.11
    bike_rear_suspension_anchor_y:  -0.3
    bike_front_suspension_anchor_x:  0.4
    bike_front_suspension_anchor_y:  0.4
    bike_suspensions_spring:         21000
    bike_suspensions_damp:           205000
    rider_spring:                    100000
    rider_damp:                      300000
    inertial_length:                 1.2
    inertial_height:                 1.8
    rider_attitude_torque:           10000  # left/right keys
    rider_attitude_defactor:         0.75
    mass_elevation:                  0.9    # height of the center of the frame above the ground
    engine_rpm_min:                  700
    engine_rpm_max:                  8000
    engine_power_max:                1400
    depth_factor:                    2.0
    dead_wheel_detach_speed:         40.0   # km/h
    bike_brake_factor:               80.0
    engine_damp:                     0.4
    bike_frame_mass:                 90.0
    rider_torso_mass:                5.0
    rider_upperleg_mass:             5.0
    rider_lowerleg_mass:             5.0
    rider_upperarm_mass:             5.0
    rider_lowerarm_mass:             5.0
    rider_foot_mass:                 5.0
    rider_hand_mass:                 5.0
    rider_anchors_erp:               0.3
    rider_anchors_cfm:               0.03

  # TEXTURES OF THE BIKE AND THE RIDER (theme)

  @textures =
    body:      { player: 'playerbikerbody.png',  ghost: 'ghostbikerbody.png'  }
    wheel:     { player: 'playerbikerwheel.png', ghost: 'ghostbikerwheel.png' }
    rear:      { player: 'rear1.png',            ghost: 'rear_ghost.png'      }
    front:     { player: 'front1.png',           ghost: 'front_ghost.png'     }
    torso:     { player: 'playertorso.png',      ghost: 'ghosttorso.png'      }
    upper_leg: { player: 'playerupperleg.png',   ghost: 'ghostupperleg.png'   }
    lower_leg: { player: 'playerlowerleg.png',   ghost: 'ghostlowerleg.png'   }
    upper_arm: { player: 'playerupperarm.png',   ghost: 'ghostupperarm.png'   }
    lower_arm: { player: 'playerlowerarm.png',   ghost: 'ghostlowerarm.png'   }

  # GROUND

  @ground =
    density:     1.0
    restitution: 0.2
    friction:    1.2
