# Chipmunk (the version vendored by X-Moto: vendor/chipmunk of
# github.com/xmoto/xmoto, Chipmunk 4.x by Scott Lembcke, MIT license), ported
# to CoffeeScript for the physics blocks of the levels.
#
# cpFloat is `float` in this version: every operation on floats is rounded
# with Math.fround, in the order of the C code (a*b + c*d is
# F32(F32(a*b) + F32(c*d))). Where the C code computes in double (double literals,
# fabs, fmod, pow, cos, sin), the computation is in double and rounded when
# the result is stored in a float. cpfmin/cpfmax are the C ternaries (not
# Math.min/max: they don't treat NaN or -0 the same way).
#
# cpVect.h, cpVect.c, cpBB.h, cpBB.c, chipmunk.c

F32 = Math.fround

CP_INFINITY = Infinity

cpv = (x, y) -> { x: x, y: y }

cpvzero = -> { x: 0, y: 0 }

cpvadd = (v1, v2) -> { x: F32(v1.x + v2.x), y: F32(v1.y + v2.y) }

cpvneg = (v) -> { x: -v.x, y: -v.y }

cpvsub = (v1, v2) -> { x: F32(v1.x - v2.x), y: F32(v1.y - v2.y) }

# s: a float (a double argument is rounded by the C call: F32() it before)
cpvmult = (v, s) -> { x: F32(v.x * s), y: F32(v.y * s) }

cpvdot = (v1, v2) -> F32(F32(v1.x * v2.x) + F32(v1.y * v2.y))

cpvcross = (v1, v2) -> F32(F32(v1.x * v2.y) - F32(v1.y * v2.x))

cpvperp = (v) -> { x: -v.y, y: v.x }

cpvrperp = (v) -> { x: v.y, y: -v.x }

cpvrotate = (v1, v2) -> { x: F32(F32(v1.x * v2.x) - F32(v1.y * v2.y)), y: F32(F32(v1.x * v2.y) + F32(v1.y * v2.x)) }

cpvunrotate = (v1, v2) -> { x: F32(F32(v1.x * v2.x) + F32(v1.y * v2.y)), y: F32(F32(v1.y * v2.x) - F32(v1.x * v2.y)) }

# sqrtf
cpvlength = (v) -> F32(Math.sqrt(cpvdot(v, v)))

cpvlengthsq = (v) -> cpvdot(v, v)

cpvnormalize = (v) -> cpvmult(v, F32(1 / cpvlength(v)))

# cos() and sin() of the double library, rounded to float
cpvforangle = (a) -> { x: F32(Math.cos(a)), y: F32(Math.sin(a)) }

cpvtoangle = (v) -> F32(Math.atan2(v.x, v.y))

cpfmax = (a, b) -> if a > b then a else b

cpfmin = (a, b) -> if a < b then a else b

# cpBB: { l, b, r, t }
cpBBNew = (l, b, r, t) -> { l: l, b: b, r: r, t: t }

cpBBintersects = (a, b) -> a.l <= b.r && b.l <= a.r && a.b <= b.t && b.b <= a.t

cpBBcontainsBB = (bb, other) -> bb.l < other.l && bb.r > other.r && bb.b < other.b && bb.t > other.t

cpBBcontainsVect = (bb, v) -> bb.l < v.x && bb.r > v.x && bb.b < v.y && bb.t > v.y

cpBBClampVect = (bb, v) ->
  x = cpfmin(cpfmax(bb.l, v.x), bb.r)
  y = cpfmin(cpfmax(bb.b, v.y), bb.t)
  cpv(x, y)

# (1.0f/2.0f)*m*(r1*r1 + r2*r2) + m*cpvdot(offset, offset)
cpMomentForCircle = (m, r1, r2, offset) ->
  F32(F32(F32(0.5 * m) * F32(F32(r1 * r1) + F32(r2 * r2))) + F32(m * cpvdot(offset, offset)))

cpMomentForPoly = (m, verts, offset) ->
  numVerts = verts.length
  tVerts   = (cpvadd(v, offset) for v in verts)

  sum1 = F32(0)
  sum2 = F32(0)
  for i in [0...numVerts]
    v1 = tVerts[i]
    v2 = tVerts[(i + 1) % numVerts]

    a = cpvcross(v2, v1)
    b = F32(F32(cpvdot(v1, v1) + cpvdot(v1, v2)) + cpvdot(v2, v2))

    sum1 = F32(sum1 + F32(a * b))
    sum2 = F32(sum2 + a)

  F32(F32(m * sum1) / F32(6 * sum2))

# Conversion of a float to an int in C (truncation). Out of range (and NaN):
# the "integer indefinite" of x86 (INT_MIN), like X-Moto on x86-64.
cp_float_to_int = (x) ->
  if x > -2147483649 && x < 2147483648 then Math.trunc(x) | 0 else -2147483648
