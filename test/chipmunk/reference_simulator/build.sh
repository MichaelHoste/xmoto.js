#!/bin/sh
# Builds cp_sim: the Chipmunk vendored by X-Moto + the scene runner cp_sim.c
# (and xm_blocks: X-Moto's code that makes the bodies of the physics blocks,
# see xm_blocks.cpp).
#
#   XMOTO_SRC=/path/to/xmoto OUT=/some/dir sh build.sh
#
# -ffp-contract=off: no fused multiply-add (X-Moto on x86-64 has none, and
# neither has JavaScript), so every float operation is rounded the IEEE way.
set -e
cd "$(dirname "$0")"
XMOTO_SRC=${XMOTO_SRC:?set XMOTO_SRC to a checkout of github.com/xmoto/xmoto}
CP=$XMOTO_SRC/vendor/chipmunk
OUT=${OUT:-build}
mkdir -p $OUT
FLAGS="-O2 -ffp-contract=off -fno-fast-math -w"
OBJS=""
for s in chipmunk cpArbiter cpArray cpBB cpBody cpCollision cpHashSet cpJoint cpPolyShape cpShape cpSpace cpSpaceHash cpVect; do
  ${CC:-clang} $FLAGS -I$CP -c $CP/$s.c -o $OUT/$s.o
  OBJS="$OBJS $OUT/$s.o"
done
${CC:-clang} $FLAGS -I$CP -o $OUT/cp_sim cp_sim.c $OBJS -lm
echo built $OUT/cp_sim
# xm_blocks: X-Moto's BSP.cpp (headers of the game it needs: stubs/)
XM_INC="-Istubs -I$XMOTO_SRC/src -I$CP"
${CXX:-clang++} $FLAGS -std=c++11 $XM_INC -c $XMOTO_SRC/src/xmoto/BSP.cpp -o $OUT/BSP.o
${CXX:-clang++} $FLAGS -std=c++11 $XM_INC -o $OUT/xm_blocks xm_blocks.cpp $OUT/BSP.o $OBJS -lm
echo built $OUT/xm_blocks
