/*
 * Runs a scene (test/chipmunk/scenes/*.txt) with the Chipmunk vendored by
 * X-Moto (vendor/chipmunk of github.com/xmoto/xmoto), and prints the state of
 * the bodies after each step. test/chipmunk/check_chipmunk.js runs the same
 * scenes with src/chipmunk/*.coffee and compares.
 *
 *   cp_sim scene.txt > output.txt
 *
 * Scene: one command per line (floats: decimal, parsed as double then
 * rounded to float, like atof in X-Moto; "inf" for INFINITY)
 *
 *   space                     cpInitChipmunk, cpSpaceNew, cpResetShapeIdCounter
 *   iterations N
 *   hash DIM COUNT            cpSpaceResizeActiveHash + cpSpaceResizeStaticHash
 *   gravity X Y
 *   static NAME               cpBodyNew(INFINITY, INFINITY), not in the space
 *   body NAME ADD X Y A M moment I
 *   body NAME ADD X Y A M circle R           (moment: cpMomentForCircle(M, R, 0, 0))
 *   body NAME ADD X Y A M poly N x1 y1 ...   (moment: cpMomentForPoly)
 *                             ADD: 1 = cpSpaceAddBody; A: cpBodySetAngle
 *   seg BODY STATIC ax ay bx by r u e group
 *   circle BODY STATIC r ox oy u e group
 *   poly BODY STATIC N x1 y1 ... u e group     STATIC: 1 = cpSpaceAddStaticShape
 *   pin A B a1x a1y a2x a2y
 *   pivot A B px py
 *   record NAME ...           bodies printed after each step (default: the
 *                             bodies added to the space, in order)
 *   output full | digest K    full: every value of every step; digest: a hash
 *                             of every step, every value each K steps
 *   step                      cpSpaceStep(space, 1/100 s) and print
 *   resetf BODY               cpBodyResetForces
 *   torque BODY T             body->t += T
 *   force BODY FX FY          cpBodyApplyForce(body, cpv(FX, FY), cpvzero)
 *   follow BODY X Y           ChipmunkWorld::updateWheelsPosition (X, Y: position
 *                             of the ODE wheel, in meters)
 *   place BODY X Y            Block::setPhysicsPosition (in meters)
 *
 * Output: "<step> <hex bits of p.x p.y a v.x v.y w for each body>" or
 * "<step> <digest>" (FNV-1a of the bits of p.x p.y a v.x v.y w).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <math.h>
#include "chipmunk.h"

#define MAX_BODIES 4096
#define CHIP_SCALE_RATIO 10.0
#define CHIP_WHEEL_DAMPENING 5.0f

typedef struct {
  char name[64];
  cpBody *body;
} NamedBody;

static NamedBody bodies[MAX_BODIES];
static int nb_bodies = 0;
static cpBody *recorded[MAX_BODIES];
static int nb_recorded = -1;
static cpSpace *space = NULL;
static int full_output = 1;
static int digest_every = 100;
static int step_count = 0;

static char *tok(void) { return strtok(NULL, " \t\r\n"); }
static float ftok(void) {
  char *t = tok();
  if (!t) { fprintf(stderr, "missing value\n"); exit(1); }
  return (float)strtod(t, NULL);
}
static int itok(void) { return atoi(tok()); }

static cpBody *find(const char *name) {
  for (int i = 0; i < nb_bodies; i++)
    if (strcmp(bodies[i].name, name) == 0) return bodies[i].body;
  fprintf(stderr, "unknown body %s\n", name);
  exit(1);
}

static void add_named(const char *name, cpBody *b) {
  strncpy(bodies[nb_bodies].name, name, 63);
  bodies[nb_bodies].body = b;
  nb_bodies++;
}

static uint32_t bits(float f) { uint32_t u; memcpy(&u, &f, 4); return u; }

static void print_state(void) {
  int n = nb_recorded >= 0 ? nb_recorded : space->bodies->num;
  cpBody **list = nb_recorded >= 0 ? recorded : (cpBody **)space->bodies->arr;

  if (full_output || step_count % digest_every == 0) {
    printf("%d", step_count);
    for (int i = 0; i < n; i++) {
      cpBody *b = list[i];
      printf(" %08x %08x %08x %08x %08x %08x", bits(b->p.x), bits(b->p.y), bits(b->a),
             bits(b->v.x), bits(b->v.y), bits(b->w));
    }
    printf("\n");
  }
  if (!full_output) {
    uint32_t h = 2166136261u;
    for (int i = 0; i < n; i++) {
      cpBody *b = list[i];
      float values[6] = { b->p.x, b->p.y, b->a, b->v.x, b->v.y, b->w };
      for (int k = 0; k < 6; k++) {
        uint32_t u = bits(values[k]);
        for (int byte = 0; byte < 4; byte++) {
          h ^= (u >> (8 * byte)) & 0xff;
          h *= 16777619u;
        }
      }
    }
    printf("d %d %08x\n", step_count, h);
  }
}

static void shape_props(cpShape *shape, int is_static) {
  shape->u = ftok();
  shape->e = ftok();
  shape->group = itok();
  if (is_static) cpSpaceAddStaticShape(space, shape);
  else cpSpaceAddShape(space, shape);
}

int main(int argc, char **argv) {
  if (argc < 2) { fprintf(stderr, "usage: cp_sim scene.txt\n"); return 1; }
  FILE *file = fopen(argv[1], "r");
  if (!file) { perror(argv[1]); return 1; }

  static char line[1 << 20];
  while (fgets(line, sizeof(line), file)) {
    char *cmd = strtok(line, " \t\r\n");
    if (!cmd || cmd[0] == '#') continue;

    if (!strcmp(cmd, "space")) {
      cpInitChipmunk();
      space = cpSpaceNew();
      cpResetShapeIdCounter();
    } else if (!strcmp(cmd, "iterations")) {
      space->iterations = itok();
    } else if (!strcmp(cmd, "hash")) {
      float dim = ftok();
      int count = itok();
      cpSpaceResizeActiveHash(space, dim, count);
      cpSpaceResizeStaticHash(space, dim, count);
    } else if (!strcmp(cmd, "gravity")) {
      float x = ftok(), y = ftok();
      space->gravity = cpv(x, y);
    } else if (!strcmp(cmd, "static")) {
      add_named(tok(), cpBodyNew(INFINITY, INFINITY));
    } else if (!strcmp(cmd, "body")) {
      char *name = tok();
      int add = itok();
      float x = ftok(), y = ftok(), a = ftok(), m = ftok();
      char *kind = tok();
      cpFloat moment;
      if (!strcmp(kind, "moment")) {
        moment = ftok();
      } else if (!strcmp(kind, "circle")) {
        float r = ftok();
        moment = cpMomentForCircle(m, r, 0.0f, cpvzero);
      } else {
        int n = itok();
        cpVect *verts = malloc(sizeof(cpVect) * n);
        for (int i = 0; i < n; i++) { float vx = ftok(), vy = ftok(); verts[i] = cpv(vx, vy); }
        moment = cpMomentForPoly(m, n, verts, cpvzero);
        free(verts);
      }
      cpBody *b = cpBodyNew(m, moment);
      b->p = cpv(x, y);
      if (a != 0.0f) cpBodySetAngle(b, a);
      if (add) cpSpaceAddBody(space, b);
      add_named(name, b);
    } else if (!strcmp(cmd, "seg")) {
      cpBody *b = find(tok());
      int st = itok();
      float ax = ftok(), ay = ftok(), bx = ftok(), by = ftok(), r = ftok();
      shape_props(cpSegmentShapeNew(b, cpv(ax, ay), cpv(bx, by), r), st);
    } else if (!strcmp(cmd, "circle")) {
      cpBody *b = find(tok());
      int st = itok();
      float r = ftok(), ox = ftok(), oy = ftok();
      shape_props(cpCircleShapeNew(b, r, cpv(ox, oy)), st);
    } else if (!strcmp(cmd, "poly")) {
      cpBody *b = find(tok());
      int st = itok();
      int n = itok();
      cpVect *verts = malloc(sizeof(cpVect) * n);
      for (int i = 0; i < n; i++) { float vx = ftok(), vy = ftok(); verts[i] = cpv(vx, vy); }
      shape_props(cpPolyShapeNew(b, n, verts, cpvzero), st);
      free(verts);
    } else if (!strcmp(cmd, "pin")) {
      cpBody *a = find(tok()), *b = find(tok());
      float a1x = ftok(), a1y = ftok(), a2x = ftok(), a2y = ftok();
      cpSpaceAddJoint(space, cpPinJointNew(a, b, cpv(a1x, a1y), cpv(a2x, a2y)));
    } else if (!strcmp(cmd, "pivot")) {
      cpBody *a = find(tok()), *b = find(tok());
      float px = ftok(), py = ftok();
      cpSpaceAddJoint(space, cpPivotJointNew(a, b, cpv(px, py)));
    } else if (!strcmp(cmd, "record")) {
      nb_recorded = 0;
      char *t;
      while ((t = tok())) recorded[nb_recorded++] = find(t);
    } else if (!strcmp(cmd, "output")) {
      char *mode = tok();
      full_output = !strcmp(mode, "full");
      if (!full_output) digest_every = itok();
    } else if (!strcmp(cmd, "step")) {
      cpSpaceStep(space, ((double)1) / 100.0);
      step_count++;
      print_state();
    } else if (!strcmp(cmd, "resetf")) {
      cpBodyResetForces(find(tok()));
    } else if (!strcmp(cmd, "torque")) {
      cpBody *b = find(tok());
      b->t += ftok();
    } else if (!strcmp(cmd, "force")) {
      cpBody *b = find(tok());
      float fx = ftok(), fy = ftok();
      cpBodyApplyForce(b, cpv(fx, fy), cpvzero);
    } else if (!strcmp(cmd, "follow")) {
      /* ChipmunkWorld::updateWheelsPosition */
      cpBody *b = find(tok());
      float x = ftok(), y = ftok();
      cpFloat dx, dy;
      dx = x * CHIP_SCALE_RATIO - b->p.x;
      dy = y * CHIP_SCALE_RATIO - b->p.y;
      b->p.x += dx / CHIP_WHEEL_DAMPENING;
      b->p.y += dy / CHIP_WHEEL_DAMPENING;
    } else if (!strcmp(cmd, "place")) {
      /* Block::setPhysicsPosition */
      cpBody *b = find(tok());
      float x = ftok(), y = ftok();
      b->p.x = x * CHIP_SCALE_RATIO;
      b->p.y = y * CHIP_SCALE_RATIO;
    } else {
      fprintf(stderr, "unknown command %s\n", cmd);
      return 1;
    }
  }
  return 0;
}
