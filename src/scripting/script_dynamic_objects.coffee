# Blocks and entities moved by the scripts (port of X-Moto's
# src/xmoto/ScriptDynamicObjects.cpp): translations back and forth, rotations
# around a point, rotations on themselves. Times in hundredths, relative to
# the moment the move is created (end 0: forever).
#
# type: 'block' or 'entity', id: id of the block or entity

F = Math.fround

class SDynamicObject

  constructor: (type, id, start, end, period) ->
    @type   = type
    @id     = id
    @time   = 0
    @start  = start
    @end    = end
    @period = period

  # SDynamicObject::nextState: false when the move is over
  next_state: (scene, cents) ->
    return false if @time >= @end && @end != 0

    real_cents  = cents
    real_cents -= @start - @time if @start > @time
    real_cents -= @time + cents - @end if @time + cents > @end && @end != 0

    @perform_move(scene, real_cents)
    @time += cents

    !(@time >= @end && @end != 0)

  # SDynamicBlockMove / SDynamicEntityMove::performMove
  perform_move: (scene, cents) ->
    level = scene.level

    if @type == 'block'
      block = level.blocks.by_id[@id]
      return if !block
    else
      @entity ?= level.entities.find(@id) # (looked for once, like X-Moto)
      entity  = @entity
      return if !entity || !entity.alive

    return if cents <= 0

    add_x     = F(0)
    add_y     = F(0)
    add_angle = F(0)
    angle     = 0

    for i in [0...cents]
      [x, y, angle] = @perform_xy()
      add_x     = F(add_x + x)
      add_y     = F(add_y + y)
      add_angle = angle

    if @type == 'block'
      level.blocks.move_block(block, add_x, add_y) if add_x != 0 || add_y != 0
      level.blocks.set_block_rotation(block, F(add_angle + block.dynamic_state.rotation)) if angle != 0
    else
      level.entities.translate(entity, add_x, add_y) if add_x != 0 || add_y != 0
      entity.draw_angle = F(add_angle + entity.draw_angle) if angle != 0


# SDynamicTranslation: back and forth on (x, y), a return in `period`
class SDynamicTranslation extends SDynamicObject

  constructor: (type, id, x, y, period, start, end) ->
    super(type, id, start, end, period)
    @x       = F(x)
    @y       = F(y)
    @sens_up = true

    z      = F(Math.sqrt(F(F(@x * @x) + F(@y * @y))))
    @speed = 0.0
    @speed = F(F(z * 2) / F(period)) if period != 0

    @move_x = 0.0
    @move_y = 0.0
    if z != 0.0
      @move_x = F(F(@speed * @x) / z)
      @move_y = F(F(@speed * @y) / z)

    @total_x = F(0)
    @total_y = F(0)

  perform_xy: ->
    vx = if @sens_up then @move_x else -@move_x
    vy = if @sens_up then @move_y else -@move_y

    @total_x = F(@total_x + (if @sens_up then Math.abs(vx) else -Math.abs(vx)))
    @total_y = F(@total_y + (if @sens_up then Math.abs(vy) else -Math.abs(vy)))

    if @total_x < 0 || @total_x > Math.abs(@x) || @total_y < 0 || @total_y > Math.abs(@y)
      @sens_up = !@sens_up

    [vx, vy, 0]


# SDynamicRotation: on a circle of `radius`, starting at `angle`, a turn in `period`
class SDynamicRotation extends SDynamicObject

  constructor: (type, id, angle, radius, period, start, end) ->
    super(type, id, start, end, period)
    @speed = 0.0
    @speed = F((2 * Math.PI) / period) if period != 0

    @angle      = F(angle)
    @radius     = F(radius)
    @center_x   = F(Math.cos(@angle) * @radius)
    @center_y   = F(Math.sin(@angle) * @radius)
    @previous_x = F(0)
    @previous_y = F(0)

  perform_xy: ->
    @angle = F(@angle - 2 * Math.PI) if @angle >= 2 * Math.PI

    x = F(Math.cos(@angle) * @radius - @center_x)
    y = F(Math.sin(@angle) * @radius - @center_y)

    vx = F(x - @previous_x)
    vy = F(y - @previous_y)

    @previous_x = x
    @previous_y = y
    @angle      = F(@angle + @speed)

    [vx, vy, 0]


# SDynamicSelfRotation: a turn on itself in `period`
class SDynamicSelfRotation extends SDynamicObject

  constructor: (type, id, period, start, end) ->
    super(type, id, start, end, period)
    @total_angle = F(0)
    @incr        = 0

  perform_xy: ->
    angle        = F((2 * Math.PI) / @period)
    @incr       += 1
    @total_angle = F(@total_angle + angle)

    # to limit the sum error
    if (@period > 0 && @incr >= @period) || (@period < 0 && @incr >= -@period)
      real_sum     = F((@incr * (2 * Math.PI)) / @period)
      angle        = F(angle + F(real_sum - @total_angle))
      @incr        = 0
      @total_angle = F(0)

    [0, 0, angle]
