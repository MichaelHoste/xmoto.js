# Chipmunk of X-Moto: cpCollision.c, cpArbiter.c (see cp_vect.coffee)
#
# Contacts: { p, n, dist, r1, r2, nMass, tMass, bounce, jnAcc, jtAcc, jBias,
# bias, hash }. The hash of a contact is CP_HASH_PAIR(shape pointer, vertex
# index) in C: here a number unique for (shape, index), 0 for the contacts of
# circles (like in C).

F32 = Math.fround

CP_BIAS_COEF      = F32(0.1) # cp_bias_coef
CP_COLLISION_SLOP = F32(0.1) # cp_collision_slop

cp_contact_hash = (shape, i) -> shape.id * 1048576 + i + 1

cpContactNew = (p, n, dist, hash) ->
  p:     p
  n:     n
  dist:  dist
  jnAcc: 0
  jtAcc: 0
  jBias: 0
  hash:  hash

# Contact of 2 circles (also used for the ends of segments and the corners of
# polygons). Some of it in double in C (0.5, 1.0).
cp_circle2circle_query = (p1, p2, r1, r2) ->
  mindist = F32(r1 + r2)
  delta   = cpvsub(p2, p1)
  distsq  = cpvlengthsq(delta)
  return null if distsq >= F32(mindist * mindist)

  dist = F32(Math.sqrt(distsq))
  # To avoid singularities, do nothing in the case of dist = 0.
  non_zero_dist = if dist then dist else CP_INFINITY

  [cpContactNew(
    cpvadd(p1, cpvmult(delta, F32(0.5 + (r1 - 0.5 * mindist) / non_zero_dist))),
    cpvmult(delta, F32(1.0 / non_zero_dist)),
    F32(dist - mindist),
    0
  )]

cp_circle2circle = (circ1, circ2) ->
  cp_circle2circle_query(circ1.tc, circ2.tc, circ1.r, circ2.r)

cp_circle2segment = (circ, seg) ->
  # Calculate normal distance from segment. (fabs: in double)
  dn   = F32(cpvdot(seg.tn, circ.tc) - cpvdot(seg.ta, seg.tn))
  dist = F32(Math.abs(dn) - circ.r - seg.r)
  return null if dist > 0

  # Calculate tangential distance along segment.
  dt    = -cpvcross(seg.tn, circ.tc)
  dtMin = -cpvcross(seg.tn, seg.ta)
  dtMax = -cpvcross(seg.tn, seg.tb)

  # Decision tree to decide which feature of the segment to collide with.
  if dt < dtMin
    if dt < F32(dtMin - circ.r)
      return null
    else
      return cp_circle2circle_query(circ.tc, seg.ta, circ.r, seg.r)
  else
    if dt < dtMax
      n = if dn < 0 then seg.tn else cpvneg(seg.tn)
      return [cpContactNew(
        cpvadd(circ.tc, cpvmult(n, F32(circ.r + F32(dist * 0.5)))),
        n,
        dist,
        0
      )]
    else
      if dt < F32(dtMax + circ.r)
        return cp_circle2circle_query(circ.tc, seg.tb, circ.r, seg.r)
      else
        return null

# Find the minimum separating axis for the give poly and axis list.
# [index, min], index -1 if separated
cp_find_msa = (poly, axes, num) ->
  min_index = 0
  min = poly.poly_value_on_axis(axes[0].n, axes[0].d)
  return [-1, min] if min > 0.0

  for i in [1...num] by 1
    dist = poly.poly_value_on_axis(axes[i].n, axes[i].d)
    if dist > 0.0
      return [-1, min]
    else if dist > min
      min = dist
      min_index = i

  [min_index, min]

# Add contacts for penetrating vertexes.
cp_find_verts = (arr, poly1, poly2, n, dist) ->
  for i in [0...poly1.numVerts]
    v = poly1.tVerts[i]
    arr.push(cpContactNew(v, n, dist, cp_contact_hash(poly1, i))) if poly2.poly_contains_vert(v)

  for i in [0...poly2.numVerts]
    v = poly2.tVerts[i]
    arr.push(cpContactNew(v, n, dist, cp_contact_hash(poly2, i))) if poly1.poly_contains_vert(v)

  arr

cp_poly2poly = (poly1, poly2) ->
  [mini1, min1] = cp_find_msa(poly2, poly1.tAxes, poly1.numVerts)
  return null if mini1 == -1

  [mini2, min2] = cp_find_msa(poly1, poly2.tAxes, poly2.numVerts)
  return null if mini2 == -1

  # There is overlap, find the penetrating verts
  if min1 > min2
    cp_find_verts([], poly1, poly2, poly1.tAxes[mini1].n, min1)
  else
    cp_find_verts([], poly1, poly2, cpvneg(poly2.tAxes[mini2].n), min2)

# Like cpPolyValueOnAxis(), but for segments.
cp_seg_value_on_axis = (seg, n, d) ->
  a = F32(cpvdot(n, seg.ta) - seg.r)
  b = F32(cpvdot(n, seg.tb) - seg.r)
  F32(cpfmin(a, b) - d)

# Identify vertexes that have penetrated the segment.
cp_find_points_behind_seg = (arr, seg, poly, pDist, coef) ->
  dta = cpvcross(seg.tn, seg.ta)
  dtb = cpvcross(seg.tn, seg.tb)
  n   = cpvmult(seg.tn, coef)

  for i in [0...poly.numVerts]
    v = poly.tVerts[i]
    if cpvdot(v, n) < F32(F32(cpvdot(seg.tn, seg.ta) * coef) + seg.r)
      dt = cpvcross(seg.tn, v)
      if dta >= dt && dt >= dtb
        arr.push(cpContactNew(v, n, pDist, cp_contact_hash(poly, i)))
  return

cp_seg2poly = (seg, poly) ->
  axes = poly.tAxes

  segD    = cpvdot(seg.tn, seg.ta)
  minNorm = F32(poly.poly_value_on_axis(seg.tn, segD) - seg.r)
  minNeg  = F32(poly.poly_value_on_axis(cpvneg(seg.tn), -segD) - seg.r)
  return null if minNeg > 0 || minNorm > 0

  mini     = 0
  poly_min = cp_seg_value_on_axis(seg, axes[0].n, axes[0].d)
  return null if poly_min > 0
  for i in [0...poly.numVerts]
    dist = cp_seg_value_on_axis(seg, axes[i].n, axes[i].d)
    if dist > 0
      return null
    else if dist > poly_min
      poly_min = dist
      mini = i

  arr = []

  poly_n = cpvneg(axes[mini].n)

  va = cpvadd(seg.ta, cpvmult(poly_n, seg.r))
  vb = cpvadd(seg.tb, cpvmult(poly_n, seg.r))
  arr.push(cpContactNew(va, poly_n, poly_min, cp_contact_hash(seg, 0))) if poly.poly_contains_vert(va)
  arr.push(cpContactNew(vb, poly_n, poly_min, cp_contact_hash(seg, 1))) if poly.poly_contains_vert(vb)

  # Floating point precision problems here.
  # This will have to do for now.
  poly_min = F32(poly_min - CP_COLLISION_SLOP)
  if minNorm >= poly_min || minNeg >= poly_min
    if minNorm > minNeg
      cp_find_points_behind_seg(arr, seg, poly, minNorm, 1)
    else
      cp_find_points_behind_seg(arr, seg, poly, minNeg, -1)

  arr

cp_circle2poly = (circ, poly) ->
  axes = poly.tAxes

  mini = 0
  min  = F32(F32(cpvdot(axes[0].n, circ.tc) - axes[0].d) - circ.r)
  for i in [0...poly.numVerts]
    dist = F32(F32(cpvdot(axes[i].n, circ.tc) - axes[i].d) - circ.r)
    if dist > 0.0
      return null
    else if dist > min
      min = dist
      mini = i

  n   = axes[mini].n
  a   = poly.tVerts[mini]
  b   = poly.tVerts[(mini + 1) % poly.numVerts]
  dta = cpvcross(n, a)
  dtb = cpvcross(n, b)
  dt  = cpvcross(n, circ.tc)

  if dt < dtb
    cp_circle2circle_query(circ.tc, b, circ.r, 0)
  else if dt < dta
    [cpContactNew(
      cpvsub(circ.tc, cpvmult(n, F32(circ.r + F32(min / 2)))),
      cpvneg(n),
      min,
      0
    )]
  else
    cp_circle2circle_query(circ.tc, a, circ.r, 0)

# cpCollideShapes: a.type <= b.type. The contacts (array), or null.
cpCollideShapes = (a, b) ->
  switch a.type + b.type * CP_NUM_SHAPES
    when CP_CIRCLE_SHAPE  + CP_CIRCLE_SHAPE  * CP_NUM_SHAPES then cp_circle2circle(a, b)
    when CP_CIRCLE_SHAPE  + CP_SEGMENT_SHAPE * CP_NUM_SHAPES then cp_circle2segment(a, b)
    when CP_SEGMENT_SHAPE + CP_POLY_SHAPE    * CP_NUM_SHAPES then cp_seg2poly(a, b)
    when CP_CIRCLE_SHAPE  + CP_POLY_SHAPE    * CP_NUM_SHAPES then cp_circle2poly(a, b)
    when CP_POLY_SHAPE    + CP_POLY_SHAPE    * CP_NUM_SHAPES then cp_poly2poly(a, b)
    else null


# Persistent contact information between 2 shapes
class CpArbiter

  constructor: (a, b, stamp) ->
    @numContacts = 0
    @contacts    = []
    @a           = a
    @b           = b
    @stamp       = stamp

  # Inject new contact points into the arbiter while preserving contact history.
  inject: (contacts) ->
    for old in @contacts
      for new_contact in contacts
        # This could trigger false positives.
        if new_contact.hash == old.hash
          # Copy the persistant contact information.
          new_contact.jnAcc = old.jnAcc
          new_contact.jtAcc = old.jtAcc

    @contacts    = contacts
    @numContacts = contacts.length

  pre_step: (dt_inv) ->
    shapea = @a
    shapeb = @b

    @e        = F32(shapea.e * shapeb.e)
    @u        = F32(shapea.u * shapeb.u)
    @target_v = cpvsub(shapeb.surface_v, shapea.surface_v)

    a = shapea.body
    b = shapeb.body

    for con in @contacts
      # Calculate the offsets.
      con.r1 = cpvsub(con.p, a.p)
      con.r2 = cpvsub(con.p, b.p)

      # Calculate the mass normal.
      mass_sum = F32(a.m_inv + b.m_inv)

      r1cn = cpvcross(con.r1, con.n)
      r2cn = cpvcross(con.r2, con.n)
      kn   = F32(F32(mass_sum + F32(F32(a.i_inv * r1cn) * r1cn)) + F32(F32(b.i_inv * r2cn) * r2cn))
      con.nMass = F32(1 / kn)

      # Calculate the mass tangent.
      t    = cpvperp(con.n)
      r1ct = cpvcross(con.r1, t)
      r2ct = cpvcross(con.r2, t)
      kt   = F32(F32(mass_sum + F32(F32(a.i_inv * r1ct) * r1ct)) + F32(F32(b.i_inv * r2ct) * r2ct))
      con.tMass = F32(1 / kt)

      # Calculate the target bias velocity.
      con.bias  = F32(F32(-CP_BIAS_COEF * dt_inv) * cpfmin(0, F32(con.dist + CP_COLLISION_SLOP)))
      con.jBias = 0

      # Calculate the target bounce velocity.
      v1 = cpvadd(a.v, cpvmult(cpvperp(con.r1), a.w))
      v2 = cpvadd(b.v, cpvmult(cpvperp(con.r2), b.w))
      con.bounce = F32(cpvdot(con.n, cpvsub(v2, v1)) * @e)

      # Apply the previous accumulated impulse.
      j = cpvadd(cpvmult(con.n, con.jnAcc), cpvmult(t, con.jtAcc))
      a.apply_impulse(cpvneg(j), con.r1)
      b.apply_impulse(j, con.r2)
    return

  # (the vector operations of the C code written on x and y, in the same order)
  apply_impulse: ->
    a   = @a.body
    b   = @b.body
    u   = @u
    tvx = @target_v.x
    tvy = @target_v.y

    for con in @contacts
      nx  = con.n.x
      ny  = con.n.y
      r1x = con.r1.x
      r1y = con.r1.y
      r2x = con.r2.x
      r2y = con.r2.y

      # Calculate the relative bias velocities.
      # vb1 = a.v_bias + perp(r1) * a.w_bias, vb2 = b.v_bias + perp(r2) * b.w_bias
      vb1x = F32(a.v_bias.x + F32(-r1y * a.w_bias))
      vb1y = F32(a.v_bias.y + F32(r1x * a.w_bias))
      vb2x = F32(b.v_bias.x + F32(-r2y * b.w_bias))
      vb2y = F32(b.v_bias.y + F32(r2x * b.w_bias))
      vbn  = F32(F32(F32(vb2x - vb1x) * nx) + F32(F32(vb2y - vb1y) * ny))

      # Calculate and clamp the bias impulse.
      jbn    = F32(F32(con.bias - vbn) * con.nMass)
      jbnOld = con.jBias
      con.jBias = cpfmax(F32(jbnOld + jbn), 0)
      jbn    = F32(con.jBias - jbnOld)

      # Apply the bias impulse.
      jbx = F32(nx * jbn)
      jby = F32(ny * jbn)
      a.apply_bias_impulse_xy(-jbx, -jby, r1x, r1y)
      b.apply_bias_impulse_xy(jbx, jby, r2x, r2y)

      # Calculate the relative velocity.
      v1x = F32(a.v.x + F32(-r1y * a.w))
      v1y = F32(a.v.y + F32(r1x * a.w))
      v2x = F32(b.v.x + F32(-r2y * b.w))
      v2y = F32(b.v.y + F32(r2x * b.w))
      vrx = F32(v2x - v1x)
      vry = F32(v2y - v1y)
      vrn = F32(F32(vrx * nx) + F32(vry * ny))

      # Calculate and clamp the normal impulse.
      jn    = F32(-F32(con.bounce + vrn) * con.nMass)
      jnOld = con.jnAcc
      con.jnAcc = cpfmax(F32(jnOld + jn), 0)
      jn    = F32(con.jnAcc - jnOld)

      # Calculate the relative tangent velocity. (t = perp(n))
      tx  = -ny
      ty  = nx
      vrt = F32(F32(F32(vrx + tvx) * tx) + F32(F32(vry + tvy) * ty))

      # Calculate and clamp the friction impulse.
      jtMax = F32(u * con.jnAcc)
      jt    = F32(-vrt * con.tMass)
      jtOld = con.jtAcc
      con.jtAcc = cpfmin(cpfmax(F32(jtOld + jt), -jtMax), jtMax)
      jt    = F32(con.jtAcc - jtOld)

      # Apply the final impulse. j = n * jn + t * jt
      jx = F32(F32(nx * jn) + F32(tx * jt))
      jy = F32(F32(ny * jn) + F32(ty * jt))
      a.apply_impulse_xy(-jx, -jy, r1x, r1y)
      b.apply_impulse_xy(jx, jy, r2x, r2y)
    return
