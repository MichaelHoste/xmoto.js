/*
 * The physics blocks of a level as X-Moto makes and moves them: the code of
 * X-Moto (Block::readFromXml, Level::addLimits, Level::maxPhysicBlocksSize,
 * ChipmunkWorld, Block::loadToPlay, Joint::loadToPlay, Level::updatePhysics,
 * Block::updatePhysics), copied without what isn't about Chipmunk, with the
 * real BSP.cpp and the vendored Chipmunk. Compared with
 * src/level_elements/physics_blocks.coffee by test/chipmunk/check_chipmunk.js
 * (the levels: test/chipmunk/levels/*.txt, made by make_level_scenes.js).
 *
 *   xm_blocks level.txt > output.txt
 *
 * Input (tab separated, "\N" for a missing attribute):
 *   limits LEFT RIGHT TOP BOTTOM
 *   block ID X Y BACKGROUND DYNAMIC PHYSICS LAYERID HAS_PHYSICS MASS FRICTION ELASTICITY COLLISION_TYPE COLLISION_RADIUS
 *   vertex X Y                      (of the last block)
 *   joint ID X Y TYPE START END
 *   settings GRAVITY WHEEL_RADIUS   (PhysicsSettings: WorldGravity, BikeWheelRadius)
 *   build FX FY RX RY               (ChipmunkWorld, Level::loadToPlay, addPlayer: wheels in meters)
 *   output full | digest K
 *   step                            Level::updatePhysics, and print (like cp_sim)
 *   wheels FX FY RX RY              ChipmunkWorld::updateWheelsPosition
 *   torque ID T                     SPhysicBlockSelfRotation::applyForce
 *   setpos ID X Y                   Scene::SetBlockPos of a physics block
 *   gravity X Y                     ChipmunkWorld::setGravity
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <math.h>
#include <string>
#include <vector>
#include "chipmunk.h"
#include "xmoto/BSP.h"

/* helpers/VMath.cpp (the part BSP.cpp uses) */
#define BIG_VALUE 99999999.0f
AABB::AABB() { reset(); }
void AABB::reset() {
  BMin.x = BMin.y = BIG_VALUE;
  BMax.x = BMax.y = -BIG_VALUE;
}
void AABB::addPointToAABB2f(const Vector2f &Point) {
  if (Point.x < BMin.x) BMin.x = Point.x;
  if (Point.y < BMin.y) BMin.y = Point.y;
  if (Point.x > BMax.x) BMax.x = Point.x;
  if (Point.y > BMax.y) BMax.y = Point.y;
}

/* xmscene/PhysicsSettings.h, xmoto/PhysSettings.h, Block.cpp, ChipmunkWorld.cpp */
#define CHIP_SCALE_RATIO 10.0
#define CHIP_GRAVITY_RATIO 3.6
#define CHIP_WHEEL_MASS 20.0f
#define CHIP_WHEEL_FRICTION 1.0f
#define CHIP_WHEEL_ELASTICITY 0.1f
#define CHIP_WHEEL_DAMPENING 5.0f
#define XM_DEFAULT_PHYS_BLOCK_MASS 30.0
#define XM_DEFAULT_PHYS_BLOCK_FRICTION 0.5
#define XM_DEFAULT_PHYS_BLOCK_ELASTICITY 0.0
#define CHIPMUNK_ITERATION 8

static const char *NONE = "\\N";

struct Block {
  std::string id;
  Vector2f initialPosition, dynamicPosition;
  float dynamicRotation = 0;
  bool background = false, dynamic = false, physics = false;
  int layer = -1;
  float mass = XM_DEFAULT_PHYS_BLOCK_MASS, friction = XM_DEFAULT_PHYS_BLOCK_FRICTION,
        elasticity = XM_DEFAULT_PHYS_BLOCK_ELASTICITY;
  bool circle = false;
  float collisionRadius = 0.0f;
  std::vector<Vector2f> vertices;
  cpBody *body = NULL;
  cpShape *shape = NULL;
};

struct Joint {
  std::string id, type, start, end;
  Vector2f position;
};

static std::vector<Block> blocks;
static std::vector<Joint> joints;
static float leftLimit = -50, rightLimit = 50, topLimit = 50, bottomLimit = -50;
static float worldGravity = 9.81f, wheelRadius = 0.35f;
static cpSpace *space;
static cpBody *staticBody;
static cpBody *af, *ab, *wf, *wb;
static int full_output = 1, digest_every = 100, step_count = 0;
static unsigned int currentCollisionGroup = 2; /* Joint::m_currentCollisionGroup */

static std::vector<std::string> split(char *line) {
  std::vector<std::string> fields;
  char *p = line;
  size_t n = strlen(p);
  while (n && (p[n - 1] == '\n' || p[n - 1] == '\r')) p[--n] = 0;
  char *start = p;
  for (;;) {
    char *tab = strchr(start, '\t');
    if (!tab) { fields.push_back(start); break; }
    *tab = 0;
    fields.push_back(start);
    start = tab + 1;
  }
  return fields;
}

static std::string opt(const std::string &v, const char *def) { return v == NONE ? def : v; }

static Block *getBlockById(const std::string &id) {
  for (auto &b : blocks)
    if (b.id == id) return &b;
  return NULL;
}

/* Level::addLimits */
static void addLimits() {
  float fVMargin = 20, fHMargin = 20;
  Block top, bottom, left, right;
  top.id = "LEVEL_TOP";
  top.vertices = { Vector2f(leftLimit - fHMargin, topLimit + fVMargin), Vector2f(rightLimit + fHMargin, topLimit + fVMargin),
                   Vector2f(rightLimit, topLimit), Vector2f(leftLimit, topLimit) };
  bottom.id = "LEVEL_BOTTOM";
  bottom.vertices = { Vector2f(rightLimit, bottomLimit), Vector2f(rightLimit + fHMargin, bottomLimit - fVMargin),
                      Vector2f(leftLimit - fHMargin, bottomLimit - fVMargin), Vector2f(leftLimit, bottomLimit) };
  left.id = "LEVEL_LEFT";
  left.vertices = { Vector2f(leftLimit, topLimit), Vector2f(leftLimit, bottomLimit),
                    Vector2f(leftLimit - fHMargin, bottomLimit - fVMargin), Vector2f(leftLimit - fHMargin, topLimit + fVMargin) };
  right.id = "LEVEL_RIGHT";
  right.vertices = { Vector2f(rightLimit, topLimit), Vector2f(rightLimit + fHMargin, topLimit + fVMargin),
                     Vector2f(rightLimit + fHMargin, bottomLimit - fVMargin), Vector2f(rightLimit, bottomLimit) };
  blocks.push_back(top);
  blocks.push_back(bottom);
  blocks.push_back(left);
  blocks.push_back(right);
}

/* Level::maxPhysicBlocksSize */
static float maxPhysicBlocksSize() {
  float v_max;
  float xmin = 0.0, xmax = 0.0, ymin = 0.0, ymax = 0.0;
  v_max = 0.0;
  for (unsigned int i = 0; i < blocks.size(); i++) {
    if (blocks[i].physics) {
      for (unsigned int j = 0; j < blocks[i].vertices.size(); j++) {
        if (j == 0) {
          xmin = blocks[i].vertices[j].x;
          xmax = blocks[i].vertices[j].x;
          ymin = blocks[i].vertices[j].y;
          ymax = blocks[i].vertices[j].y;
        } else {
          if (xmin > blocks[i].vertices[j].x) xmin = blocks[i].vertices[j].x;
          if (xmax < blocks[i].vertices[j].x) xmax = blocks[i].vertices[j].x;
          if (ymin > blocks[i].vertices[j].y) ymin = blocks[i].vertices[j].y;
          if (ymax < blocks[i].vertices[j].y) ymax = blocks[i].vertices[j].y;
        }
      }
      if (xmax - xmin > ymax - ymin) {
        if (v_max < xmax - xmin) v_max += xmax - xmin;
      } else {
        if (v_max < ymax - ymin) v_max += ymax - ymin;
      }
    }
  }
  return v_max;
}

static int nbPhysicBlocks() {
  int v_nb = 0;
  for (auto &b : blocks)
    if (b.physics) v_nb++;
  return v_nb;
}

/* Block::loadToPlay (the parts for Chipmunk) */
static void loadToPlay(Block &blk) {
  blk.dynamicPosition = blk.initialPosition;
  blk.dynamicRotation = 0;
  float tx = 0;
  float ty = 0;
  BSP v_BSPTree;
  cpBody *myBody = NULL;
  cpVect *myVerts = NULL;

  if (blk.physics) {
    unsigned int size = 2 * sizeof(cpVect) * blk.vertices.size();
    myVerts = (cpVect *)malloc(size);
  }

  for (unsigned int i = 0; i < blk.vertices.size(); i++) {
    unsigned int inext = i + 1;
    if (inext == blk.vertices.size()) inext = 0;

    if (blk.background == false && blk.dynamic == false && blk.layer == -1) {
      cpVect a = cpv((blk.dynamicPosition.x + blk.vertices[i].x) * CHIP_SCALE_RATIO,
                     (blk.dynamicPosition.y + blk.vertices[i].y) * CHIP_SCALE_RATIO);
      cpVect b = cpv((blk.dynamicPosition.x + blk.vertices[inext].x) * CHIP_SCALE_RATIO,
                     (blk.dynamicPosition.y + blk.vertices[inext].y) * CHIP_SCALE_RATIO);
      cpShape *seg = cpSegmentShapeNew(staticBody, a, b, 0.0f);
      seg->group = 0;
      seg->u = blk.friction;
      seg->e = blk.elasticity;
      cpSpaceAddStaticShape(space, seg);
    }

    if (blk.physics) {
      tx += blk.vertices[i].x;
      ty += blk.vertices[i].y;
    }
  }

  if (blk.physics) {
    float mdx = tx / blk.vertices.size();
    float mdy = ty / blk.vertices.size();
    for (unsigned int i = 0; i < blk.vertices.size(); i++) {
      blk.vertices[i] = Vector2f(blk.vertices[i].x - mdx, blk.vertices[i].y - mdy);
    }
    for (unsigned int i = 0; i < blk.vertices.size(); i++) {
      unsigned int inext = i + 1;
      if (inext == blk.vertices.size()) inext = 0;
      v_BSPTree.addLineDefinition(blk.vertices[i], blk.vertices[inext]);
    }
    blk.dynamicPosition.x += mdx;
    blk.dynamicPosition.y += mdy;
  }

  if (!blk.physics) return;

  std::vector<BSPPoly *> *v_BSPPolys = v_BSPTree.compute();

  if (blk.circle && blk.collisionRadius != 0.0f) {
    float radius = blk.collisionRadius;
    cpFloat circle_moment = cpMomentForCircle(blk.mass, radius, 0.0f, cpvzero);
    myBody = cpBodyNew(blk.mass, circle_moment);
    myBody->p = cpv((blk.dynamicPosition.x * CHIP_SCALE_RATIO), (blk.dynamicPosition.y * CHIP_SCALE_RATIO));
    cpSpaceAddBody(space, myBody);
    blk.body = myBody;

    blk.shape = cpCircleShapeNew(blk.body, radius * CHIP_SCALE_RATIO, cpvzero);
    blk.shape->u = blk.friction;
    blk.shape->e = blk.elasticity;
    if (blk.background == true) blk.shape->group = 1;
    cpSpaceAddShape(space, blk.shape);
    free(myVerts);
  } else {
    for (unsigned int i = 0; i < blk.vertices.size(); i++) {
      cpVect ma = cpv(blk.vertices[i].x * CHIP_SCALE_RATIO, blk.vertices[i].y * CHIP_SCALE_RATIO);
      myVerts[i] = ma;
    }
    cpFloat bMoment = cpMomentForPoly(blk.mass, blk.vertices.size(), myVerts, cpvzero);
    free(myVerts);

    myBody = cpBodyNew(blk.mass, bMoment);
    myBody->p = cpv((blk.dynamicPosition.x * CHIP_SCALE_RATIO), (blk.dynamicPosition.y * CHIP_SCALE_RATIO));
    cpSpaceAddBody(space, myBody);
    blk.body = myBody;

    for (unsigned int i = 0; i < v_BSPPolys->size(); i++) {
      unsigned int size = 2 * sizeof(cpVect) * (*v_BSPPolys)[i]->Vertices().size();
      myVerts = (cpVect *)malloc(size);
      for (unsigned int j = 0; j < (*v_BSPPolys)[i]->Vertices().size(); j++) {
        cpVect ma = cpv((*v_BSPPolys)[i]->Vertices()[j].x * CHIP_SCALE_RATIO,
                        (*v_BSPPolys)[i]->Vertices()[j].y * CHIP_SCALE_RATIO);
        myVerts[j] = ma;
      }
      blk.shape = cpPolyShapeNew(myBody, (*v_BSPPolys)[i]->Vertices().size(), myVerts, cpvzero);
      blk.shape->u = blk.friction;
      blk.shape->e = blk.elasticity;
      if (blk.background) blk.shape->group = 1;
      cpSpaceAddShape(space, blk.shape);
      free(myVerts);
    }
  }
}

/* Joint::loadToPlay */
static void loadJoint(Joint &joint) {
  if (joint.type == "" || joint.start == "" || joint.end == "") return; /* (X-Moto: exception) */
  Block *start = getBlockById(joint.start), *end = getBlockById(joint.end);
  if (!start || !end) return; /* (X-Moto: exception) */
  cpBody *body1 = start->body, *body2 = end->body;
  if (body1 == NULL || body2 == NULL) return;
  if (!start->shape || !end->shape) return; /* (X-Moto: crash) */

  int group1 = start->shape->group;
  int group2 = end->shape->group;
  int group;
  if (group1 != 0 && group1 != 1) {
    group = group1;
  } else if (group2 != 0 && group2 != 1) {
    group = group2;
  } else {
    group = currentCollisionGroup;
    currentCollisionGroup += 1;
    if (currentCollisionGroup > 31) currentCollisionGroup = 2;
  }
  if (group1 != 1) start->shape->group = group;
  if (group2 != 1) end->shape->group = group;

  if (joint.type == "pivot") {
    cpVect v;
    v.x = joint.position.x * CHIP_SCALE_RATIO;
    v.y = joint.position.y * CHIP_SCALE_RATIO;
    cpSpaceAddJoint(space, cpPivotJointNew(body1, body2, v));
  } else if (joint.type == "pin") {
    cpSpaceAddJoint(space, cpPinJointNew(body1, body2, cpvzero, cpvzero));
  }
}

/* ChipmunkWorld::initPhysics, Level::loadToPlay, ChipmunkWorld::addPlayer */
static void build(Vector2f front, Vector2f rear) {
  cpInitChipmunk();
  space = cpSpaceNew();
  cpResetShapeIdCounter();
  space->gravity = cpv(0.0f, -worldGravity * CHIP_GRAVITY_RATIO);
  staticBody = cpBodyNew(INFINITY, INFINITY);
  float v_dm = maxPhysicBlocksSize();
  int v_count = nbPhysicBlocks() * 10;
  cpSpaceResizeActiveHash(space, v_dm, v_count);
  cpSpaceResizeStaticHash(space, v_dm, v_count);
  space->iterations = CHIPMUNK_ITERATION;

  for (auto &b : blocks) loadToPlay(b);
  for (auto &j : joints) loadJoint(j);

  /* addPlayer */
  cpFloat mass = CHIP_WHEEL_MASS;
  cpFloat wheel_moment = cpMomentForCircle(mass, wheelRadius * CHIP_SCALE_RATIO, 0.0f, cpvzero);
  cpShape *shape;
  ab = cpBodyNew(INFINITY, INFINITY);
  af = cpBodyNew(INFINITY, INFINITY);
  wb = cpBodyNew(mass, wheel_moment);
  wf = cpBodyNew(mass, wheel_moment);
  cpSpaceAddBody(space, wb);
  cpSpaceAddBody(space, wf);
  cpSpaceAddJoint(space, cpPinJointNew(ab, wb, cpvzero, cpvzero));
  cpSpaceAddJoint(space, cpPinJointNew(af, wf, cpvzero, cpvzero));
  shape = cpCircleShapeNew(wf, wheelRadius * CHIP_SCALE_RATIO, cpvzero);
  shape->u = CHIP_WHEEL_FRICTION;
  shape->e = CHIP_WHEEL_ELASTICITY;
  shape->group = 1;
  cpSpaceAddShape(space, shape);
  shape = cpCircleShapeNew(wb, wheelRadius * CHIP_SCALE_RATIO, cpvzero);
  shape->u = CHIP_WHEEL_FRICTION;
  shape->e = CHIP_WHEEL_ELASTICITY;
  shape->group = 1;
  cpSpaceAddShape(space, shape);
  af->p = cpv(front.x * CHIP_SCALE_RATIO, front.y * CHIP_SCALE_RATIO);
  ab->p = cpv(rear.x * CHIP_SCALE_RATIO, rear.y * CHIP_SCALE_RATIO);
  wf->p = af->p;
  wb->p = ab->p;
}

/* Level::updatePhysics, Block::updatePhysics */
static void updatePhysics() {
  cpSpaceStep(space, ((double)1) / 100.0);
  for (auto &b : blocks) {
    if (!b.physics) continue;
    Vector2f newPos = Vector2f(((b.body->p.x) / CHIP_SCALE_RATIO), (b.body->p.y) / CHIP_SCALE_RATIO);
    if (b.dynamicPosition != newPos) b.dynamicPosition = newPos;
    if (b.dynamicRotation != b.body->a) b.dynamicRotation = b.body->a;
    cpBodyResetForces(b.body);
  }
}

static uint32_t bits(float f) { uint32_t u; memcpy(&u, &f, 4); return u; }

/* bodies of the space (like cp_sim), then DynamicPosition and DynamicRotation of the physics blocks */
static void print_state() {
  std::vector<float> values;
  for (int i = 0; i < space->bodies->num; i++) {
    cpBody *b = (cpBody *)space->bodies->arr[i];
    float v[6] = { b->p.x, b->p.y, b->a, b->v.x, b->v.y, b->w };
    values.insert(values.end(), v, v + 6);
  }
  for (auto &b : blocks) {
    if (!b.physics) continue;
    float v[6] = { b.dynamicPosition.x, b.dynamicPosition.y, b.dynamicRotation, 0, 0, 0 };
    values.insert(values.end(), v, v + 6);
  }
  if (full_output || step_count % digest_every == 0) {
    printf("%d", step_count);
    for (float v : values) printf(" %08x", bits(v));
    printf("\n");
  }
  if (!full_output) {
    uint32_t h = 2166136261u;
    for (float v : values) {
      uint32_t u = bits(v);
      for (int byte = 0; byte < 4; byte++) {
        h ^= (u >> (8 * byte)) & 0xff;
        h *= 16777619u;
      }
    }
    printf("d %d %08x\n", step_count, h);
  }
}

static float ff(const std::string &s) { return (float)atof(s.c_str()); }

int main(int argc, char **argv) {
  if (argc < 2) { fprintf(stderr, "usage: xm_blocks level.txt\n"); return 1; }
  FILE *file = fopen(argv[1], "r");
  if (!file) { perror(argv[1]); return 1; }
  static char line[1 << 16];
  Block *current = NULL;
  bool firstVertex = true;
  float lastX = 0.0, lastY = 0.0;

  while (fgets(line, sizeof(line), file)) {
    std::vector<std::string> f = split(line);
    const std::string &cmd = f[0];
    if (cmd == "" || cmd[0] == '#') continue;

    if (cmd == "limits") {
      /* Level::loadXML */
      leftLimit = atof(opt(f[1], "-50").c_str());
      rightLimit = atof(opt(f[2], "50").c_str());
      topLimit = atof(opt(f[3], "50").c_str());
      bottomLimit = atof(opt(f[4], "-50").c_str());
    } else if (cmd == "block") {
      /* Block::readFromXml */
      blocks.push_back(Block());
      current = &blocks.back();
      current->id = f[1];
      current->initialPosition = Vector2f(atof(opt(f[2], "0").c_str()), atof(opt(f[3], "0").c_str()));
      current->background = f[4] == "true";
      current->dynamic = f[5] == "true";
      current->physics = f[6] == "true";
      if (current->physics) current->dynamic = true;
      current->layer = atoi(opt(f[7], "-1").c_str());
      if (f[8] == "1") {
        char str[16];
        snprintf(str, 16, "%f", XM_DEFAULT_PHYS_BLOCK_MASS);
        std::string mass = opt(f[9], str);
        if (mass == "INFINITY") {
          float bigValue = 5000000000000000.0;
          current->mass = bigValue;
        } else
          current->mass = atof(mass.c_str());
        snprintf(str, 16, "%f", XM_DEFAULT_PHYS_BLOCK_FRICTION);
        current->friction = atof(opt(f[10], str).c_str());
        snprintf(str, 16, "%f", XM_DEFAULT_PHYS_BLOCK_ELASTICITY);
        current->elasticity = atof(opt(f[11], str).c_str());
      }
      if (f[12] == "1") {
        current->circle = opt(f[13], "None") == "Circle";
        current->collisionRadius = atof(opt(f[14], "0.0").c_str());
      }
      firstVertex = true;
    } else if (cmd == "vertex") {
      Vector2f v(atof(opt(f[1], "0").c_str()), atof(opt(f[2], "0").c_str()));
      if (firstVertex == true) {
        firstVertex = false;
      } else if (lastX == v.x && lastY == v.y) {
        continue;
      }
      current->vertices.push_back(v);
      lastX = v.x;
      lastY = v.y;
    } else if (cmd == "joint") {
      Joint j;
      j.id = f[1];
      j.position = Vector2f(atof(opt(f[2], "0").c_str()), atof(opt(f[3], "0").c_str()));
      j.type = opt(f[4], "");
      j.start = opt(f[5], "");
      j.end = opt(f[6], "");
      joints.push_back(j);
    } else if (cmd == "settings") {
      worldGravity = ff(f[1]);
      wheelRadius = ff(f[2]);
    } else if (cmd == "build") {
      addLimits();
      build(Vector2f(ff(f[1]), ff(f[2])), Vector2f(ff(f[3]), ff(f[4])));
    } else if (cmd == "output") {
      full_output = f[1] == "full";
      if (!full_output) digest_every = atoi(f[2].c_str());
    } else if (cmd == "step") {
      updatePhysics();
      step_count++;
      print_state();
    } else if (cmd == "wheels") {
      /* ChipmunkWorld::updateWheelsPosition */
      Vector2f front(ff(f[1]), ff(f[2])), rear(ff(f[3]), ff(f[4]));
      cpBody *b;
      cpFloat dx, dy;
      b = af;
      dx = front.x * CHIP_SCALE_RATIO - b->p.x;
      dy = front.y * CHIP_SCALE_RATIO - b->p.y;
      b->p.x += dx / CHIP_WHEEL_DAMPENING;
      b->p.y += dy / CHIP_WHEEL_DAMPENING;
      b = ab;
      dx = rear.x * CHIP_SCALE_RATIO - b->p.x;
      dy = rear.y * CHIP_SCALE_RATIO - b->p.y;
      b->p.x += dx / CHIP_WHEEL_DAMPENING;
      b->p.y += dy / CHIP_WHEEL_DAMPENING;
    } else if (cmd == "torque") {
      Block *b = getBlockById(f[1]);
      float torque = (int)atof(f[2].c_str());
      if (b && b->body) b->body->t += torque;
    } else if (cmd == "setpos") {
      Block *b = getBlockById(f[1]);
      float x = ff(f[2]), y = ff(f[3]);
      if (b && b->dynamic) {
        b->dynamicPosition = Vector2f(x, y); /* setDynamicPositionAccordingToCenter (center 0) */
        if (b->physics) {
          b->body->p.x = x * CHIP_SCALE_RATIO;
          b->body->p.y = y * CHIP_SCALE_RATIO;
        }
      }
    } else if (cmd == "gravity") {
      float x = ff(f[1]), y = ff(f[2]);
      space->gravity = cpv(x * CHIP_GRAVITY_RATIO, y * CHIP_GRAVITY_RATIO);
    } else {
      fprintf(stderr, "unknown command %s\n", cmd.c_str());
      return 1;
    }
  }
  return 0;
}
