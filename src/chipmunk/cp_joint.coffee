# Chipmunk of X-Moto: cpJoint.c, the pin and pivot joints (see cp_vect.coffee)

F32 = Math.fround

CP_JOINT_BIAS_COEF = F32(0.1) # cp_joint_bias_coef

# cpPinJointNew(a, b, anchr1, anchr2): keeps the distance between 2 anchors
class CpPinJoint

  constructor: (a, b, anchr1, anchr2) ->
    @a = a
    @b = b

    @anchr1 = anchr1
    @anchr2 = anchr2

    p1 = cpvadd(a.p, cpvrotate(anchr1, a.rot))
    p2 = cpvadd(b.p, cpvrotate(anchr2, b.rot))
    @dist = cpvlength(cpvsub(p2, p1))

    @jnAcc = 0

  pre_step: (dt_inv) ->
    a = @a
    b = @b

    mass_sum = F32(a.m_inv + b.m_inv)

    @r1 = cpvrotate(@anchr1, a.rot)
    @r2 = cpvrotate(@anchr2, b.rot)

    delta = cpvsub(cpvadd(b.p, @r2), cpvadd(a.p, @r1))
    dist  = cpvlength(delta)
    @n    = cpvmult(delta, F32(1 / (if dist then dist else CP_INFINITY)))

    # calculate mass normal
    r1cn   = cpvcross(@r1, @n)
    r2cn   = cpvcross(@r2, @n)
    kn     = F32(F32(mass_sum + F32(F32(a.i_inv * r1cn) * r1cn)) + F32(F32(b.i_inv * r2cn) * r2cn))
    @nMass = F32(1 / kn)

    # calculate bias velocity
    @bias  = F32(F32(-CP_JOINT_BIAS_COEF * dt_inv) * F32(dist - @dist))
    @jBias = 0

    # apply accumulated impulse
    j = cpvmult(@n, @jnAcc)
    a.apply_impulse(cpvneg(j), @r1)
    b.apply_impulse(j, @r2)

  apply_impulse: ->
    a  = @a
    b  = @b
    n  = @n
    r1 = @r1
    r2 = @r2

    # calculate bias impulse
    vb1 = cpvadd(a.v_bias, cpvmult(cpvperp(r1), a.w_bias))
    vb2 = cpvadd(b.v_bias, cpvmult(cpvperp(r2), b.w_bias))
    vbn = cpvdot(cpvsub(vb2, vb1), n)

    jbn    = F32(F32(@bias - vbn) * @nMass)
    @jBias = F32(@jBias + jbn)

    jb = cpvmult(n, jbn)
    a.apply_bias_impulse(cpvneg(jb), r1)
    b.apply_bias_impulse(jb, r2)

    # compute relative velocity
    v1  = cpvadd(a.v, cpvmult(cpvperp(r1), a.w))
    v2  = cpvadd(b.v, cpvmult(cpvperp(r2), b.w))
    vrn = cpvdot(cpvsub(v2, v1), n)

    # compute normal impulse
    jn     = F32(-vrn * @nMass)
    @jnAcc = jn # "jnt->jnAcc =+ jn;" in C: an assignment, not an accumulation

    # apply impulse
    j = cpvmult(n, jn)
    a.apply_impulse(cpvneg(j), r1)
    b.apply_impulse(j, r2)


# cpPivotJointNew(a, b, pivot): the 2 bodies turn around a common point
class CpPivotJoint

  constructor: (a, b, pivot) ->
    @a = a
    @b = b

    @anchr1 = cpvunrotate(cpvsub(pivot, a.p), a.rot)
    @anchr2 = cpvunrotate(cpvsub(pivot, b.p), b.rot)

    @jAcc = cpvzero()

  pre_step: (dt_inv) ->
    a = @a
    b = @b

    @r1 = cpvrotate(@anchr1, a.rot)
    @r2 = cpvrotate(@anchr2, b.rot)

    # calculate mass matrix
    m_sum = F32(a.m_inv + b.m_inv)
    k11 = m_sum
    k12 = 0
    k21 = 0
    k22 = m_sum

    r1xsq = F32(F32(@r1.x * @r1.x) * a.i_inv)
    r1ysq = F32(F32(@r1.y * @r1.y) * a.i_inv)
    r1nxy = F32(F32(-@r1.x * @r1.y) * a.i_inv)
    k11 = F32(k11 + r1ysq)
    k12 = F32(k12 + r1nxy)
    k21 = F32(k21 + r1nxy)
    k22 = F32(k22 + r1xsq)

    r2xsq = F32(F32(@r2.x * @r2.x) * b.i_inv)
    r2ysq = F32(F32(@r2.y * @r2.y) * b.i_inv)
    r2nxy = F32(F32(-@r2.x * @r2.y) * b.i_inv)
    k11 = F32(k11 + r2ysq)
    k12 = F32(k12 + r2nxy)
    k21 = F32(k21 + r2nxy)
    k22 = F32(k22 + r2xsq)

    det_inv = F32(1 / F32(F32(k11 * k22) - F32(k12 * k21)))
    @k1 = cpv(F32(k22 * det_inv), F32(-k12 * det_inv))
    @k2 = cpv(F32(-k21 * det_inv), F32(k11 * det_inv))

    # calculate bias velocity
    delta  = cpvsub(cpvadd(b.p, @r2), cpvadd(a.p, @r1))
    @bias  = cpvmult(delta, F32(-CP_JOINT_BIAS_COEF * dt_inv))
    @jBias = cpvzero()

    # apply accumulated impulse
    a.apply_impulse(cpvneg(@jAcc), @r1)
    b.apply_impulse(@jAcc, @r2)

  apply_impulse: ->
    a  = @a
    b  = @b
    r1 = @r1
    r2 = @r2
    k1 = @k1
    k2 = @k2

    # calculate bias impulse
    vb1 = cpvadd(a.v_bias, cpvmult(cpvperp(r1), a.w_bias))
    vb2 = cpvadd(b.v_bias, cpvmult(cpvperp(r2), b.w_bias))
    vbr = cpvsub(@bias, cpvsub(vb2, vb1))

    jb     = cpv(cpvdot(vbr, k1), cpvdot(vbr, k2))
    @jBias = cpvadd(@jBias, jb)

    a.apply_bias_impulse(cpvneg(jb), r1)
    b.apply_bias_impulse(jb, r2)

    # compute relative velocity
    v1 = cpvadd(a.v, cpvmult(cpvperp(r1), a.w))
    v2 = cpvadd(b.v, cpvmult(cpvperp(r2), b.w))
    vr = cpvsub(v2, v1)

    # compute normal impulse
    j     = cpv(-cpvdot(vr, k1), -cpvdot(vr, k2))
    @jAcc = cpvadd(@jAcc, j)

    # apply impulse
    a.apply_impulse(cpvneg(j), r1)
    b.apply_impulse(j, r2)
