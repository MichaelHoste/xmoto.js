# Chipmunk of X-Moto: cpBody.h, cpBody.c (see cp_vect.coffee)

F32 = Math.fround

class CpBody

  # (float)M_PI*2.0f
  @TWO_PI = F32(F32(Math.PI) * 2)

  # cpBodyNew(m, i)
  constructor: (m, i) ->
    @set_mass(m)
    @set_moment(i)

    @p = cpvzero()
    @v = cpvzero()
    @f = cpvzero()

    @set_angle(0)
    @w = 0
    @t = 0

    @v_bias = cpvzero()
    @w_bias = 0

  set_mass: (m) ->
    @m     = F32(m)
    @m_inv = F32(1 / @m)

  set_moment: (i) ->
    @i     = F32(i)
    @i_inv = F32(1 / @i)

  # a = fmod(a, 2*PI) (in double, exact), rot from the angle before the fmod
  set_angle: (a) ->
    @a   = F32(a % CpBody.TWO_PI)
    @rot = cpvforangle(a)

  slew: (pos, dt) ->
    delta = cpvsub(@p, pos)
    @v = cpvmult(delta, F32(1.0 / dt))

  update_velocity: (gravity, damping, dt) ->
    @v = cpvadd(cpvmult(@v, damping), cpvmult(cpvadd(gravity, cpvmult(@f, @m_inv)), dt))
    @w = F32(F32(@w * damping) + F32(F32(@t * @i_inv) * dt))

  update_position: (dt) ->
    @p = cpvadd(@p, cpvmult(cpvadd(@v, @v_bias), dt))
    @set_angle(F32(@a + F32(F32(@w + @w_bias) * dt)))

    @v_bias = cpvzero()
    @w_bias = 0

  local2world: (v) -> cpvadd(@p, cpvrotate(v, @rot))

  world2local: (v) -> cpvunrotate(cpvsub(v, @p), @rot)

  apply_impulse: (j, r) ->
    @apply_impulse_xy(j.x, j.y, r.x, r.y)

  apply_bias_impulse: (j, r) ->
    @apply_bias_impulse_xy(j.x, j.y, r.x, r.y)

  # Same without vectors (the solver: the same operations, faster)
  apply_impulse_xy: (jx, jy, rx, ry) ->
    @v = { x: F32(@v.x + F32(jx * @m_inv)), y: F32(@v.y + F32(jy * @m_inv)) }
    @w = F32(@w + F32(@i_inv * F32(F32(rx * jy) - F32(ry * jx))))

  apply_bias_impulse_xy: (jx, jy, rx, ry) ->
    @v_bias = { x: F32(@v_bias.x + F32(jx * @m_inv)), y: F32(@v_bias.y + F32(jy * @m_inv)) }
    @w_bias = F32(@w_bias + F32(@i_inv * F32(F32(rx * jy) - F32(ry * jx))))

  reset_forces: ->
    @f = cpvzero()
    @t = 0

  apply_force: (f, r) ->
    @f = cpvadd(@f, f)
    @t = F32(@t + cpvcross(r, f))
