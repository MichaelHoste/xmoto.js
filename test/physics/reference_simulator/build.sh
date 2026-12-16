#!/bin/sh
# Builds ref_sim: the vendored ODE of X-Moto (dDOUBLE, no trimesh/libccd)
# plus the headless port of X-Moto's bike physics (ref_sim.cpp).
# -ffp-contract=off: no fused multiply-add (X-Moto on x86-64 has none, and
# neither has JavaScript), so every float/double operation is rounded the
# IEEE way, like the game on x86-64/SSE2.
set -e
cd "$(dirname "$0")"
ODE=${ODE:-${XMOTO_SRC:?set XMOTO_SRC to a checkout of github.com/xmoto/xmoto}/vendor/ode}
CXX=${CXX:-clang++}
FLAGS="-O2 -ffp-contract=off -fno-fast-math -DdDOUBLE -w"
mkdir -p build
SRCS="array box capsule collision_cylinder_box collision_cylinder_plane
collision_cylinder_sphere collision_kernel collision_quadtreespace
collision_sapspace collision_space collision_transform collision_util convex
cylinder error export-dif heightfield lcp mass mat matrix memory misc obstack
ode odeinit odemath odeou odetls plane quickstep ray rotation sphere step timer
util collision_trimesh_disabled joints/amotor joints/ball joints/contact
joints/fixed joints/hinge joints/hinge2 joints/joint joints/lmotor joints/null
joints/piston joints/plane2d joints/pr joints/pu joints/slider
joints/universal"
OBJS=""
for s in $SRCS; do
  o=build/$(echo $s | tr / _).o
  if [ ! -f $o ] || [ $ODE/src/$s.cpp -nt $o ]; then
    $CXX $FLAGS -I$ODE/include -I$ODE/src -c $ODE/src/$s.cpp -o $o
  fi
  OBJS="$OBJS $o"
done
for s in fastdot fastldlt fastlsolve fastltsolve nextafterf; do
  o=build/$s.o
  if [ ! -f $o ] || [ $ODE/src/$s.c -nt $o ]; then
    ${CC:-clang} $FLAGS -I$ODE/include -I$ODE/src -c $ODE/src/$s.c -o $o
  fi
  OBJS="$OBJS $o"
done
$CXX $FLAGS -std=c++11 -I$ODE/include -o ref_sim ref_sim.cpp $OBJS
echo built ./ref_sim
