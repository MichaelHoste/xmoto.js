# the snapshot says the rider is dead (see BikePhysics.snapshot)
key_step_dead = (key_step) -> key_step[key_step.length - 4] == 1

class Ghost

  constructor: (level, replay, transparent = true) ->
    @level       = level
    @replay      = replay
    @transparent = transparent
    @moto        = new Moto(@level, @transparent)

  init: ->
    @moto.init()

  reload: ->
    @moto.destroy()
    @moto = new Moto(@level, @transparent)
    @moto.init()

  move: ->
    @move_with_input()    # every steps

    # what the level did to the bike of the player at this step (except for the
    # followed ghost of a watched replay: the script plays with it)
    if @moto != @level.scene.player()
      for [step, type, args, time] in @replay.bike_events_at(@level.physics.steps)
        Moto.apply_bike_event(@moto, type, args, time ? @level.scene.time)

    @move_with_key_step() # only when key step

    # The run of the replay ends here (it was the end of the level)
    @moto.finish() if @replay.success && @level.physics.steps >= @replay.steps

  move_with_input: ->
    current_input =
      up:    @replay.is_down('up')
      down:  @replay.is_down('down')
      left:  @replay.is_down('left')
      right: @replay.is_down('right')
      space: @replay.is_pressed('space')

    @moto.move(current_input)

  move_with_key_step: ->
    key_step = @replay.key_steps[@level.physics.steps]
    if key_step && !@moto.finished
      revived = @moto.dead && !key_step_dead(key_step)
      @moto.physics.restore(key_step)
      @moto.dead       = @moto.physics.dead
      @moto.last_input = {} if revived # the controller was emptied by the death: the held keys are pressed again
      @moto.current = @moto.render_state()

  update: ->
    @moto.update()
