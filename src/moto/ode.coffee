# Port of the parts of ODE (Open Dynamics Engine) that the original X-Moto bike
# uses: rigid bodies, hinge joints with stops, contact joints, islands and the
# QuickStep solver (SOR-LCP). It follows the ODE version vendored by X-Moto
# (github.com/xmoto/xmoto, vendor/ode, built with dDOUBLE).
#
# Everything moves in the XY plane and rotates around Z, so the 3D rows that
# can't do anything in 2D (Z translation, X/Y rotations) are not computed. They
# are still counted, because ODE shuffles the constraint rows with its random
# generator: the same number of rows gives the same order of resolution, so
# the same results as the original game.
#
# Nothing is allocated in a step that can be reused (rows, arrays, the nodes
# of the joints): 100 steps per second, the garbage made the browser pause
# (a phone, Firefox). The computations don't change.

class OdeWorld

  SOR_W = 1.3 # QuickStep over-relaxation (ODE default)

  constructor: (erp, cfm, iterations) ->
    @erp        = erp        # world ERP (error reduction)
    @cfm        = cfm        # world CFM (constraint force mixing)
    @iterations = iterations # QuickStep iterations
    @gravity    = { x: 0, y: 0 }
    @bodies     = []         # newest first, like ODE's body list
    @seed       = 0          # dRand() state

    # (reused from a step to another)
    @rows          = [] # the rows of an island
    @row_pool      = [] # OdeRow
    @row_count     = 0  # (of the pool, used in this island)
    @dummy         = new OdeRow(true) # (a row that only acts in 3D: always the same, it's never written)
    @order         = [] # the rows in the order of SOR_LCP
    @island_bodies = []
    @island_joints = []
    @stack         = []

  create_body: ->
    body = new OdeBody(this)
    @bodies.unshift(body)
    body

  # dRandInt(n): ODE's random number in [0, n-1]
  rand_int: (n) ->
    @seed = (Math.imul(1664525, @seed) + 1013904223) >>> 0
    r     = @seed

    if n <= 0x10
      r = (r ^ (r >>> 16)) >>> 0
      r = (r ^ (r >>> 8))  >>> 0
      r = (r ^ (r >>> 4))  >>> 0
      if n <= 0x2
        r = (r ^ (r >>> 2)) >>> 0
        r = (r ^ (r >>> 1)) >>> 0
      else if n <= 0x4
        r = (r ^ (r >>> 2)) >>> 0
    else if n <= 0x100
      r = (r ^ (r >>> 16)) >>> 0
      r = (r ^ (r >>> 8))  >>> 0
    else if n <= 0x10000
      r = (r ^ (r >>> 16)) >>> 0

    r % n

  # dWorldQuickStep: build islands (dxProcessIslands) and step each of them
  quick_step: (stepsize) ->
    body.tag = 0 for body in @bodies
    for body in @bodies
      for node in body.nodes
        node.joint.tag = 0

    for start in @bodies
      continue if start.tag != 0
      if start.disabled
        start.tag = -1
        continue

      start.tag     = 1
      island_bodies = @island_bodies
      island_joints = @island_joints
      stack         = @stack
      island_bodies.length = 0
      island_joints.length = 0
      stack.length         = 0
      island_bodies.push(start)
      body          = start

      loop
        for node in body.nodes
          joint = node.joint
          if joint.tag == 0
            if joint.is_enabled()
              joint.tag = 1
              island_joints.push(joint)
              other = node.body
              if other && other.tag <= 0
                other.tag      = 1
                other.disabled = false
                stack.push(other)
            else
              joint.tag = -1

        break if stack.length == 0
        body = stack.pop()
        island_bodies.push(body)

      @step_island(island_bodies, island_joints, stepsize)

  # dxQuickStepper
  step_island: (bodies, joints, stepsize) ->
    stepsize1 = 1 / stepsize

    for body, i in bodies
      body.index = i

    # gravity
    if @gravity.x
      body.facc_x += body.mass * @gravity.x for body in bodies
    if @gravity.y
      body.facc_y += body.mass * @gravity.y for body in bodies

    # constraint rows
    rows = @rows
    rows.length = 0
    @row_count  = 0
    for joint in joints
      joint.add_rows(rows, stepsize1, this)

    m = rows.length

    if m > 0
      # rhs = c/h - J*(v/h + invM*fe)
      for body in bodies
        body.tmp_x = body.facc_x * body.inv_mass + body.lvel_x * stepsize1
        body.tmp_y = body.facc_y * body.inv_mass + body.lvel_y * stepsize1
        body.tmp_w = body.inv_i * body.tacc + body.avel * stepsize1

      for row in rows
        continue if row.dummy
        b1   = row.body1
        sum  = row.j1x * b1.tmp_x
        sum += row.j1y * b1.tmp_y
        sum += row.j1w * b1.tmp_w
        if b2 = row.body2
          sum += row.j2x * b2.tmp_x
          sum += row.j2y * b2.tmp_y
          sum += row.j2w * b2.tmp_w
        row.rhs = row.c * stepsize1 - sum
        row.cfm = row.cfm * stepsize1

      @sor_lcp(rows, bodies)

      for body in bodies
        body.lvel_x += stepsize * body.fc_x
        body.lvel_y += stepsize * body.fc_y
        body.avel   += stepsize * body.fc_w

    # velocity update from the external forces
    for body in bodies
      inv_mass_h   = stepsize * body.inv_mass
      body.lvel_x += inv_mass_h * body.facc_x
      body.lvel_y += inv_mass_h * body.facc_y
      body.tacc   *= stepsize
      body.avel   += body.inv_i * body.tacc

    # positions (dxStepBody) and force accumulators
    for body in bodies
      body.step(stepsize)
      body.facc_x = 0
      body.facc_y = 0
      body.tacc   = 0

    return

  # SOR_LCP: projected Gauss-Seidel with over-relaxation, rows in random order
  sor_lcp: (rows, bodies) ->
    m = rows.length

    for body in bodies
      body.fc_x = 0
      body.fc_y = 0
      body.fc_w = 0

    for row in rows
      row.lambda = 0
      continue if row.dummy

      b1 = row.body1
      row.im1x = b1.inv_mass * row.j1x
      row.im1y = b1.inv_mass * row.j1y
      row.im1w = b1.inv_i    * row.j1w
      sum  = row.im1x * row.j1x
      sum += row.im1y * row.j1y
      sum += row.im1w * row.j1w

      if b2 = row.body2
        row.im2x = b2.inv_mass * row.j2x
        row.im2y = b2.inv_mass * row.j2y
        row.im2w = b2.inv_i    * row.j2w
        sum += row.im2x * row.j2x
        sum += row.im2y * row.j2y
        sum += row.im2w * row.j2w

      ad = SOR_W / (sum + row.cfm)

      # scale J and rhs by Ad, then Ad by cfm
      row.j1x *= ad
      row.j1y *= ad
      row.j1w *= ad
      row.j2x *= ad
      row.j2y *= ad
      row.j2w *= ad
      row.rhs *= ad
      row.ad   = ad * row.cfm

    # rows without friction index first, the others at the end (reversed)
    order = @order
    order.length = m
    head  = 0
    tail  = m - 1
    for row, i in rows
      if row.findex == -1
        order[head++] = row
      else
        order[tail--] = row

    for iteration in [0...@iterations]
      if (iteration & 7) == 0
        for i in [1...m] by 1
          swap        = @rand_int(i + 1)
          tmp         = order[i]
          order[i]    = order[swap]
          order[swap] = tmp

      for row in order
        continue if row.dummy

        b1 = row.body1
        b2 = row.body2

        old_lambda = row.lambda
        delta      = row.rhs - old_lambda * row.ad
        delta     -= b1.fc_x * row.j1x + b1.fc_y * row.j1y + b1.fc_w * row.j1w
        if b2
          delta -= b2.fc_x * row.j2x + b2.fc_y * row.j2y + b2.fc_w * row.j2w

        if row.findex != -1
          hi_act = Math.abs(row.hi * row.findex_row.lambda)
          lo_act = -hi_act
        else
          hi_act = row.hi
          lo_act = row.lo

        new_lambda = old_lambda + delta
        if new_lambda < lo_act
          delta      = lo_act - old_lambda
          row.lambda = lo_act
        else if new_lambda > hi_act
          delta      = hi_act - old_lambda
          row.lambda = hi_act
        else
          row.lambda = new_lambda

        b1.fc_x += delta * row.im1x
        b1.fc_y += delta * row.im1y
        b1.fc_w += delta * row.im1w
        if b2
          b2.fc_x += delta * row.im2x
          b2.fc_y += delta * row.im2y
          b2.fc_w += delta * row.im2w

    return

  # One row of the constraint matrix (2D part of the 12 values of ODE), from
  # the rows of the previous steps
  row: (body1, body2, j1x, j1y, j1w, j2x, j2y, j2w, c, cfm, lo, hi) ->
    row = @row_pool[@row_count] ?= new OdeRow(false)
    @row_count += 1
    row.body1      = body1
    row.body2      = body2
    row.j1x        = j1x
    row.j1y        = j1y
    row.j1w        = j1w
    row.j2x        = j2x
    row.j2y        = j2y
    row.j2w        = j2w
    row.c          = c
    row.cfm        = cfm
    row.lo         = lo
    row.hi         = hi
    row.findex     = -1
    row.findex_row = null
    row

  # A row that only acts in the third dimension (always 0 in 2D)
  dummy_row: ->
    @dummy


# A row of the constraint matrix, with all its fields from the start (the
# solver sets lambda, ad, rhs, im*: an object that gets new fields is
# reallocated)
class OdeRow

  constructor: (dummy) ->
    @body1      = null
    @body2      = null
    @j1x        = 0
    @j1y        = 0
    @j1w        = 0
    @j2x        = 0
    @j2y        = 0
    @j2w        = 0
    @c          = 0
    @cfm        = 0
    @lo         = 0
    @hi         = 0
    @findex     = -1
    @findex_row = null
    @dummy      = dummy
    @rhs        = 0
    @lambda     = 0
    @ad         = 0
    @im1x       = 0
    @im1y       = 0
    @im1w       = 0
    @im2x       = 0
    @im2y       = 0
    @im2w       = 0


class OdeBody

  constructor: (world) ->
    @world = world

    @pos_x  = 0
    @pos_y  = 0
    @q_w    = 1 # quaternion around Z (w, z)
    @q_z    = 0
    @r0     = 1 # rotation matrix: [ r0 r1 ]
    @r1     = 0 #                  [ r4 r5 ]
    @r4     = 0
    @r5     = 1
    @lvel_x = 0
    @lvel_y = 0
    @avel   = 0
    @facc_x = 0
    @facc_y = 0
    @tacc   = 0

    @mass     = 1
    @inv_mass = 1
    @inv_i    = 1

    @disabled = false
    @nodes    = [] # joint nodes, newest first: { joint:, body: other body }

  # dMassSetSphereTotal
  set_sphere_mass: (mass, radius) ->
    @set_mass(mass, 0.4 * mass * radius * radius)

  # dMassSetBoxTotal (I around Z)
  set_box_mass: (mass, lx, ly) ->
    @set_mass(mass, mass / 12.0 * (lx * lx + ly * ly))

  # dBodySetMass: inverse inertia from a Cholesky factorization (dInvertPDMatrix)
  set_mass: (mass, inertia) ->
    root      = Math.sqrt(inertia)
    @mass     = mass
    @inv_mass = 1 / mass
    @inv_i    = (1 / root) / root

  set_position: (x, y) ->
    @pos_x = x
    @pos_y = y

  angle: ->
    Math.atan2(@r4, @r0)

  enable: ->
    @disabled = false

  disable: ->
    @disabled = true

  add_force: (fx, fy) ->
    @facc_x += fx
    @facc_y += fy

  add_torque: (t) ->
    @tacc += t

  # dBodyAddForceAtPos
  add_force_at_pos: (fx, fy, px, py) ->
    @facc_x += fx
    @facc_y += fy
    @tacc   += (px - @pos_x) * fy - (py - @pos_y) * fx

  # dxStepBody with dBodySetFiniteRotationMode(1) and axis Z
  step: (h) ->
    @pos_x += h * @lvel_x
    @pos_y += h * @lvel_y

    h     *= 0.5
    k      = @avel
    theta  = k * h
    qw     = Math.cos(theta)
    s      = (if Math.abs(theta) < 1.0e-4 then 1.0 - theta * theta * 0.166666666666666666667 else Math.sin(theta) / theta) * h
    qz     = k * s

    w  = qw * @q_w - qz * @q_z
    z  = qw * @q_z + qz * @q_w

    l  = w * w + z * z
    if l > 0
      l  = 1 / Math.sqrt(l)
      w *= l
      z *= l

    @set_quaternion(w, z)

  # dQtoR
  set_quaternion: (w, z) ->
    @q_w = w
    @q_z = z
    qq3  = 2 * z * z
    @r0  = 1 - qq3
    @r1  = 2 * (0 - w * z)
    @r4  = 2 * (0 + w * z)
    @r5  = 1 - qq3

  # world point from a point relative to the body (R * p + pos)
  world_point: (x, y) ->
    { x: @r0 * x + @r1 * y + @pos_x, y: @r4 * x + @r5 * y + @pos_y }

  # point relative to the body from a world point (R^T * (p - pos))
  local_point: (x, y) ->
    dx = x - @pos_x
    dy = y - @pos_y
    { x: @r0 * dx + @r4 * dy, y: @r1 * dx + @r5 * dy }


# Base class of joints: attachment to one or two bodies (dJointAttach)
class OdeJoint

  constructor: (world) ->
    @world = world
    @body1 = null
    @body2 = null
    @tag   = 0
    @node1 = { joint: this, body: null } # (in the nodes of body 1: the other body is body 2)
    @node2 = { joint: this, body: null }

  attach: (body1, body2 = null) ->
    @detach()
    @body1 = body1
    @body2 = body2
    @node1.body = body2
    @node2.body = body1
    body1.nodes.unshift(@node1)
    body2.nodes.unshift(@node2) if body2

  detach: ->
    OdeJoint.remove_nodes(@body1, this) if @body1
    OdeJoint.remove_nodes(@body2, this) if @body2
    @body1 = null
    @body2 = null

  # (in place, in the same order: the islands follow it)
  @remove_nodes: (body, joint) ->
    nodes = body.nodes
    count = 0
    for node in nodes when node.joint != joint
      nodes[count++] = node
    nodes.length = count

  is_enabled: ->
    @body1.inv_mass > 0 || (@body2 && @body2.inv_mass > 0)


# dJointCreateHinge between two bodies, with axis Z (ball joint + rotation stops)
class OdeHinge extends OdeJoint

  constructor: (world) ->
    super(world)
    @anchor1 = { x: 0, y: 0 }
    @anchor2 = { x: 0, y: 0 }
    @q_rel_w = 1
    @q_rel_z = 0
    @lostop  = -Infinity
    @histop  = Infinity
    @stop_erp = world.erp
    @stop_cfm = world.cfm

  # dJointSetHingeAnchor
  set_anchor: (x, y) ->
    @anchor1 = @body1.local_point(x, y)
    @anchor2 = @body2.local_point(x, y)

    # computeInitialRelativeRotation: q_rel = q1^-1 * q2
    @q_rel_w = @body1.q_w * @body2.q_w + @body1.q_z * @body2.q_z
    @q_rel_z = @body1.q_w * @body2.q_z - @body1.q_z * @body2.q_w

  # dJointGetHingeAnchor (from body 1)
  anchor: ->
    @body1.world_point(@anchor1.x, @anchor1.y)

  # getHingeAngle (angle of body 1 relative to body 2, minus the initial one)
  angle: ->
    qq_w = @body1.q_w * @body2.q_w + @body1.q_z * @body2.q_z
    qq_z = @body1.q_w * @body2.q_z - @body1.q_z * @body2.q_w

    # qrel = qq * conj(q_initial)
    rel_w = qq_w * @q_rel_w + qq_z * @q_rel_z
    rel_z = qq_z * @q_rel_w - qq_w * @q_rel_z

    cost2 = rel_w
    sint2 = Math.abs(rel_z)
    theta = if rel_z >= 0 then 2 * Math.atan2(sint2, cost2) else 2 * Math.atan2(sint2, -cost2)
    theta -= 2 * Math.PI if theta > Math.PI
    -theta

  set_stops: (lostop, histop) ->
    @lostop = lostop
    @histop = histop

  add_rows: (rows, fps, world) ->
    b1 = @body1
    b2 = @body2

    # getInfo1: is the joint at a limit?
    limit = 0
    if (@lostop >= -Math.PI || @histop <= Math.PI) && @lostop <= @histop
      angle = @angle()
      if angle <= @lostop
        limit     = 1
        limit_err = angle - @lostop
      else if angle >= @histop
        limit     = 2
        limit_err = angle - @histop

    # setBall: anchors in global coordinates relative to the bodies
    a1x = b1.r0 * @anchor1.x + b1.r1 * @anchor1.y
    a1y = b1.r4 * @anchor1.x + b1.r5 * @anchor1.y
    a2x = b2.r0 * @anchor2.x + b2.r1 * @anchor2.y
    a2y = b2.r4 * @anchor2.x + b2.r5 * @anchor2.y
    k   = fps * world.erp
    cx  = k * (a2x + b2.pos_x - a1x - b1.pos_x)
    cy  = k * (a2y + b2.pos_y - a1y - b1.pos_y)
    rows.push(world.row(b1, b2, 1, 0, -a1y, -1,  0,  a2y, cx, world.cfm, -Infinity, Infinity))
    rows.push(world.row(b1, b2, 0, 1,  a1x,  0, -1, -a2x, cy, world.cfm, -Infinity, Infinity))

    rows.push(world.dummy_row()) # ball Z
    rows.push(world.dummy_row()) # hinge alignment p
    rows.push(world.dummy_row()) # hinge alignment q

    # addLimot (rotational, not powered)
    if limit
      c = -(fps * @stop_erp) * limit_err
      if @lostop == @histop
        lo = -Infinity
        hi =  Infinity
      else if limit == 1
        lo = 0
        hi = Infinity
      else
        lo = -Infinity
        hi = 0
      rows.push(world.row(b1, b2, 0, 0, 1, 0, 0, -1, c, @stop_cfm, lo, hi))

    return


# dJointCreateContact attached to one body (the other one is the static level),
# with surface mode dContactApprox1_1 | dContactSlip1 (slip1 = 0) like X-Moto.
# soft_erp/soft_cfm are set by X-Moto but not enabled by the mode flags: the
# world ERP and CFM are used.
class OdeContact extends OdeJoint

  constructor: (world, pos_x, pos_y, normal_x, normal_y, depth, mu) ->
    super(world)
    @set(pos_x, pos_y, normal_x, normal_y, depth, mu)

  # (a contact joint is reused from a step to another: BikePhysics#add_contact)
  set: (pos_x, pos_y, normal_x, normal_y, depth, mu) ->
    @pos_x    = pos_x
    @pos_y    = pos_y
    @normal_x = normal_x
    @normal_y = normal_y
    @depth    = depth
    @mu       = mu

  add_rows: (rows, fps, world) ->
    b1 = @body1
    nx = @normal_x
    ny = @normal_y

    c1x = @pos_x - b1.pos_x
    c1y = @pos_y - b1.pos_y

    # normal
    k     = fps * world.erp
    depth = if @depth < 0 then 0 else @depth
    normal_row = world.row(b1, null, nx, ny, c1x * ny - c1y * nx, 0, 0, 0, k * depth + 0, world.cfm, 0, Infinity)
    rows.push(normal_row)

    if @mu > 0
      # first friction direction (dPlaneSpace of the normal)
      kk  = 1 / Math.sqrt(nx * nx + ny * ny)
      t1x = -ny * kk
      t1y =  nx * kk

      friction_row = world.row(b1, null, t1x, t1y, c1x * t1y - c1y * t1x, 0, 0, 0, 0, 0, -@mu, @mu)
      friction_row.findex     = rows.length - 1
      friction_row.findex_row = normal_row
      rows.push(friction_row)

      rows.push(world.dummy_row()) # second friction direction (Z)

    return
