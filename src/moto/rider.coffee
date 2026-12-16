# Drawing of the rider, between the points of his joints computed by the
# physics (GameRenderer::renderBodyPart of X-Moto). The rider doesn't have a
# head texture: it's on the torso.
class Rider

  constructor: (level, moto) ->
    @level = level
    @moto  = moto
    @quads = []

  init_graphics: (textures, container) ->
    @torso_quad     = new TexturedQuad(textures.torso,     container, 'torso')
    @upper_leg_quad = new TexturedQuad(textures.upper_leg, container, 'upper_leg')
    @lower_leg_quad = new TexturedQuad(textures.lower_leg, container, 'lower_leg')
    @upper_arm_quad = new TexturedQuad(textures.upper_arm, container, 'upper_arm')
    @lower_arm_quad = new TexturedQuad(textures.lower_arm, container, 'lower_arm')

    @quads = [@torso_quad, @upper_leg_quad, @lower_leg_quad, @upper_arm_quad, @lower_arm_quad]

  destroy: ->
    quad.destroy() for quad in @quads

  set_visible: (visible) ->
    quad.set_visible(visible) for quad in @quads

  draw: (s) ->
    r = s.rider

    @body_part(s, @torso_quad,     r.shoulder,   r.lower_body, 0.24,  0.46, 0.24, -0.1,  0.24, -0.1,  0.24, 0.46, 0)
    @body_part(s, @upper_leg_quad, r.lower_body, r.knee,       0.20,  0.14, 0.15,  0.00, 0.15,  0.00, 0.10, 0.14, 1)
    @body_part(s, @lower_leg_quad, r.knee,       r.foot,       0.23,  0.01, 0.20,  0.00, 0.20,  0.00, 0.23, 0.10, 0)
    @body_part(s, @upper_arm_quad, r.shoulder,   r.elbow,      0.12,  0.09, 0.12, -0.05, 0.10, -0.05, 0.10, 0.09, 0)
    @body_part(s, @lower_arm_quad, r.elbow,      r.hand,       0.12,  0.09, 0.12, -0.05, 0.10, -0.05, 0.10, 0.09, 2)

  # GameRenderer::renderBodyPart: a quad around the segment from -> to
  body_part: (s, quad, from, to, c11, c12, c21, c22, c31, c32, c41, c42, rotation) ->
    x  = from.x - to.x
    y  = from.y - to.y
    l  = Math.sqrt(x * x + y * y) || 1
    sv = { x: x / l, y: y / l }
    n  = { x: -sv.y, y: sv.x }
    n  = { x: -n.x, y: -n.y } if s.dir == -1

    p0 = Moto.add(from, n,  c11, sv, c12)
    p1 = Moto.add(to,   n,  c21, sv, c22)
    p2 = Moto.add(to,   n, -c31, sv, c32)
    p3 = Moto.add(from, n, -c41, sv, c42)

    [p0, p1, p2, p3] = (@moto.change_dir_position(s, p) for p in [p0, p1, p2, p3])

    switch rotation
      when 0 then quad.section(p1, p2, p3, p0)
      when 1 then quad.section(p0, p1, p2, p3)
      when 2 then quad.section(p3, p2, p1, p0)
