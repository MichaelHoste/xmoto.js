/*
 * ref_sim: headless "ground truth" of the ORIGINAL X-Moto bike physics.
 *
 * The code below is copied from the X-Moto sources (GPL v2), stripped of
 * rendering, sounds, Lua, network, entities, zones, dynamic blocks, chipmunk,
 * external forces and every hook except the head touch:
 *   src/helpers/VMath.h/.cpp            (Vector2f, intersectLineCircle2f,
 *                                        intersectLineLine2f)
 *   src/xmoto/Collision.cpp/.h           (CollisionSystem, static lines only)
 *   src/xmscene/BikeParameters.cpp, BikeAnchors.cpp, BikeController.cpp,
 *   src/xmscene/Bike.cpp/.h              (BikeState, Biker)
 *   src/xmscene/BikePlayer.cpp           (PlayerLocalBiker)
 *   src/xmscene/Scene.cpp                (updateLevel/updatePlayers/
 *                                         executeEvents/killPlayer)
 * Types are kept: Vector2f and BikeState are float, ODE is dDOUBLE.
 *
 * Usage: ref_sim scenario.txt > out.txt   (REF_SEED=n: other dRand seed)
 */

#include <ode/ode.h>

#include <algorithm>
#include <cmath>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdexcept>
#include <string>
#include <vector>

/*===========================================================================
  VMath.h
  ===========================================================================*/
#define VECTOR_COMPARE_EPSILON 0.001f

template<typename _T>
class Vector2 {
public:
  Vector2<_T>() { x = y = 0; }
  Vector2<_T>(_T ix, _T iy)
    : x(ix)
    , y(iy) {}
  Vector2<_T>(const Vector2<_T> &i)
    : x(i.x)
    , y(i.y) {}

  inline Vector2<_T> operator+(const Vector2<_T> &v) const {
    return Vector2<_T>(x + v.x, y + v.y);
  }
  inline Vector2<_T> operator-(const Vector2<_T> &v) const {
    return Vector2<_T>(x - v.x, y - v.y);
  }
  inline Vector2<_T> operator-() const { return Vector2<_T>(-x, -y); }
  inline Vector2<_T> operator*(const Vector2<_T> &v) const {
    return Vector2<_T>(x * v.x, y * v.y);
  }
  inline Vector2<_T> operator*(_T v) const { return Vector2<_T>(x * v, y * v); }
  inline Vector2<_T> operator/(_T v) const { return Vector2<_T>(x / v, y / v); }
  inline Vector2<_T> operator+=(const Vector2<_T> &v) {
    x += v.x;
    y += v.y;
    return Vector2<_T>(x, y);
  }
  inline Vector2<_T> operator=(const Vector2<_T> &v) {
    return Vector2<_T>(x = v.x, y = v.y);
  }
  inline bool operator==(const Vector2<_T> &v) const {
    if (v.x == x && v.y == y)
      return true;
    return false;
  }
  inline bool operator!=(const Vector2<_T> &v) const {
    if (v.x != x || v.y != y)
      return true;
    return false;
  }
  inline _T dot(const Vector2<_T> &v) const { return x * v.x + y * v.y; }
  inline bool almostEqual(const Vector2<_T> &v) const {
    if (fabs(v.x - x) >= VECTOR_COMPARE_EPSILON)
      return false;
    if (fabs(v.y - y) >= VECTOR_COMPARE_EPSILON)
      return false;
    return true;
  }
  inline _T length(void) const { return sqrt(x * x + y * y); }
  inline _T normalize(void) {
    _T v = length();
    if (v == 0.0f) {
      throw std::runtime_error("null vector normalize");
    }
    x /= v;
    y /= v;
    return v;
  }
  _T x, y;
};
typedef Vector2<float> Vector2f;

/*===========================================================================
  VMath.cpp
  ===========================================================================*/
int intersectLineCircle2f(const Vector2f &Cp,
                          float Cr,
                          const Vector2f &A0,
                          const Vector2f &A1,
                          Vector2f &Res1,
                          Vector2f &Res2) {
  /* first, aabb check */
  Vector2f line_0 = A1;
  Vector2f line_1 = A0;
  Vector2f circle_0 = Vector2f(Cp.x - Cr, Cp.y - Cr);
  Vector2f circle_1 = Vector2f(Cp.x + Cr, Cp.y + Cr);
  bool lineInversed = true;

  if (A0.x < A1.x) {
    line_0 = A0;
    line_1 = A1;
    lineInversed = false;
  }

  if (line_1.x < circle_0.x || line_0.x > circle_1.x)
    return 0;

  if (A0.y < A1.y) {
    if (lineInversed) {
      line_0 = A0;
      line_1 = A1;
    }
  } else {
    if (!lineInversed) {
      line_0 = A1;
      line_1 = A0;
    }
  }

  if (line_1.y < circle_0.y || line_0.y > circle_1.y)
    return 0;

  /* then the slow naive one */
  Vector2f rd = A1 - A0;
  if (A1.almostEqual(A0))
    return 0;

  double rl = rd.normalize();
  Vector2f v = A0 - Cp;
  double b = -v.dot(rd);
  double det = (b * b) - v.dot(v) + Cr * Cr;
  if (det < 0 && det > -0.0001f)
    det = 0;

  if (det >= 0) {
    det = sqrt(det);
    double i1 = b - det;
    double i2 = b + det;

    if (i1 > -0.0001f && i1 < rl + 0.0001f && i2 > -0.0001f &&
        i2 < rl + 0.0001f) {
      Res1 = A0 + rd * i1;
      Res2 = A0 + rd * i2;
      return 2;
    } else if (i1 > -0.0001f && i1 < rl + 0.0001f) {
      Res1 = A0 + rd * i1;
      return 1;
    } else if (i2 > -0.0001f && i2 < rl + 0.0001f) {
      Res1 = A0 + rd * i2;
      return 1;
    }
  }
  return 0;
}

int intersectLineLine2f(const Vector2f &A0,
                        const Vector2f &A1,
                        const Vector2f &B0,
                        const Vector2f &B1,
                        Vector2f &Res) {
  if (A0.almostEqual(A1) || B0.almostEqual(B1))
    return 0;

  /* first, aabb check */
  Vector2f line1_0 = A1;
  Vector2f line1_1 = A0;
  Vector2f line2_0 = B1;
  Vector2f line2_1 = B0;
  bool Ainversed = true, Binversed = true;

  if (A0.x < A1.x) {
    line1_0 = A0;
    line1_1 = A1;
    Ainversed = false;
  }
  if (B0.x < B1.x) {
    line2_0 = B0;
    line2_1 = B1;
    Binversed = false;
  }

  if (line1_1.x < line2_0.x || line1_0.x > line2_1.x)
    return 0;

  if (A0.y < A1.y) {
    if (Ainversed) {
      line1_0 = A0;
      line1_1 = A1;
    }
  } else {
    if (!Ainversed) {
      line1_0 = A1;
      line1_1 = A0;
    }
  }
  if (B0.y < B1.y) {
    if (Binversed) {
      line2_0 = B0;
      line2_1 = B1;
    }
  } else {
    if (!Binversed) {
      line2_0 = B1;
      line2_1 = B0;
    }
  }

  if (line1_1.y < line2_0.y || line1_0.y > line2_1.y)
    return 0;

  /* then, precise check */
  Vector2f P = B0;
  Vector2f N = Vector2f(-(B1.y - B0.y), (B1.x - B0.x));

  float den = N.dot(A1 - A0);
  if (fabs(den) < 0.0001f)
    return 0;

  float t = (P.dot(N) - A0.dot(N)) / den;
  if (t < 0.0f || t > 1.0f)
    return 0;

  P = A0;
  N = Vector2f(-(A1.y - A0.y), (A1.x - A0.x));

  den = N.dot(B1 - B0);
  if (fabs(den) < 0.0001f)
    return 0;

  t = (P.dot(N) - B0.dot(N)) / den;
  if (t < 0.0f || t > 1.0f)
    return 0;

  Res = B0 + (B1 - B0) * t;

  return 1;
}

/*===========================================================================
  PhysicsSettings (values of bin/Physics/original.xml, read with atof into
  float members, like PhysicsSettings::load)
  ===========================================================================*/
class PhysicsSettings {
public:
  PhysicsSettings() {
    m_world_erp = atof("0.3");
    m_world_cfm = atof("0.000001");
    m_world_gravity = atof("9.81");
    m_simulation_speed_factor = atof("0.6");
    m_simulation_step_iterations = atoi("10");
    m_bike_wheel_radius = atof("0.35");
    m_bike_wheel_base = atof("1.4");
    m_bike_wheel_mass = atof("10.0");
    m_bike_wheel_roll_resistance = atof("1.0");
    m_bike_wheel_roll_resistance_max = atof("20.0");
    m_bike_wheel_roll_velocity_max = atof("60.0");
    m_bike_wheel_erp = atof("0.8");
    m_bike_wheel_cfm = atof("0.00001");
    m_bike_wheelblock_grip = atof("20.0");
    m_rider_elbow_x = atof("-0.1");
    m_rider_elbow_y = atof("0.6");
    m_rider_hand_x = atof("0.3");
    m_rider_hand_y = atof("0.45");
    m_rider_shoulder_x = atof("-0.2");
    m_rider_shoulder_y = atof("1.1");
    m_rider_lowerbody_x = atof("-0.3");
    m_rider_lowerbody_y = atof("0.4");
    m_rider_knee_x = atof("0.3");
    m_rider_knee_y = atof("0.2");
    m_rider_foot_x = atof("0.0");
    m_rider_foot_y = atof("-0.37");
    m_rider_head_size = atof("0.18");
    m_rider_neck_length = atof("0.22");
    m_bike_rear_suspension_anchor_x = atof("-0.11");
    m_bike_rear_suspension_anchor_y = atof("-0.3");
    m_bike_front_suspension_anchor_x = atof("0.4");
    m_bike_front_suspension_anchor_y = atof("0.4");
    m_bike_suspensions_spring = atof("21000");
    m_bike_suspensions_damp = atof("205000");
    m_rider_spring = atof("100000");
    m_rider_damp = atof("300000");
    m_inertial_length = atof("1.2");
    m_inertial_height = atof("1.8");
    m_rider_attitude_torque = atof("10000");
    m_rider_attitude_defactor = atof("0.75");
    m_mass_elevation = atof("0.9");
    m_engine_rpm_min = atof("700");
    m_engine_rpm_max = atof("8000");
    m_engine_power_max = atof("1400");
    m_depth_factor = atof("2.0");
    m_dead_wheel_detach_speed = atof("40.0");
    m_bike_brake_factor = atof("80.0");
    m_engine_damp = atof("0.4");
    m_bike_frame_mass = atof("90.0");
    m_rider_torso_mass = atof("5.0");
    m_rider_upperleg_mass = atof("5.0");
    m_rider_lowerleg_mass = atof("5.0");
    m_rider_upperarm_mass = atof("5.0");
    m_rider_lowerarm_mass = atof("5.0");
    m_rider_foot_mass = atof("5.0");
    m_rider_hand_mass = atof("5.0");
    m_rider_anchors_erp = atof("0.3");
    m_rider_anchors_cfm = atof("0.03");
  }

  float WorldErp() const { return m_world_erp; }
  float WorldCfm() const { return m_world_cfm; }
  float WorldGravity() const { return m_world_gravity; }
  float SimulationSpeedFactor() const { return m_simulation_speed_factor; }
  int SimulationStepIterations() const { return m_simulation_step_iterations; }
  float BikeWheelRadius() const { return m_bike_wheel_radius; }
  float BikeWheelBase() const { return m_bike_wheel_base; }
  float BikeWheelMass() const { return m_bike_wheel_mass; }
  float BikeWheelRoll_resistance() const {
    return m_bike_wheel_roll_resistance;
  }
  float BikeWheelRoll_resistanceMax() const {
    return m_bike_wheel_roll_resistance_max;
  }
  float BikeWheelRoll_velocityMax() const {
    return m_bike_wheel_roll_velocity_max;
  }
  float BikeWheelErp() const { return m_bike_wheel_erp; }
  float BikeWheelCfm() const { return m_bike_wheel_cfm; }
  float BikeWheelBlockGrip() const { return m_bike_wheelblock_grip; }
  float RiderElbowX() const { return m_rider_elbow_x; }
  float RiderElbowY() const { return m_rider_elbow_y; }
  float RiderHandX() const { return m_rider_hand_x; }
  float RiderHandY() const { return m_rider_hand_y; }
  float RiderShoulderX() const { return m_rider_shoulder_x; }
  float RiderShoulderY() const { return m_rider_shoulder_y; }
  float RiderLowerbodyX() const { return m_rider_lowerbody_x; }
  float RiderLowerbodyY() const { return m_rider_lowerbody_y; }
  float RiderKneeX() const { return m_rider_knee_x; }
  float RiderKneeY() const { return m_rider_knee_y; }
  float RiderFootX() const { return m_rider_foot_x; }
  float RiderFootY() const { return m_rider_foot_y; }
  float RiderHeadSize() const { return m_rider_head_size; }
  float RiderNeckLength() const { return m_rider_neck_length; }
  float BikeRearSuspensionAnchorX() const {
    return m_bike_rear_suspension_anchor_x;
  }
  float BikeRearSuspensionAnchorY() const {
    return m_bike_rear_suspension_anchor_y;
  }
  float BikeFrontSuspensionAnchorX() const {
    return m_bike_front_suspension_anchor_x;
  }
  float BikeFrontSuspensionAnchorY() const {
    return m_bike_front_suspension_anchor_y;
  }
  float BikeSuspensionsSpring() const { return m_bike_suspensions_spring; }
  float BikeSuspensionsDamp() const { return m_bike_suspensions_damp; }
  float RiderSpring() const { return m_rider_spring; }
  float RiderDamp() const { return m_rider_damp; }
  float InertialLength() const { return m_inertial_length; }
  float InertialHeight() const { return m_inertial_height; }
  float RiderAttitudeTorque() const { return m_rider_attitude_torque; }
  float RiderAttitudeDefactor() const { return m_rider_attitude_defactor; }
  float MassElevation() const { return m_mass_elevation; }
  float EngineRpmMin() const { return m_engine_rpm_min; }
  float EngineRpmMax() const { return m_engine_rpm_max; }
  float EnginePowerMax() const { return m_engine_power_max; }
  float DepthFactor() const { return m_depth_factor; }
  float DeadWheelDetachSpeed() const { return m_dead_wheel_detach_speed; }
  float BikeBrakeFactor() const { return m_bike_brake_factor; }
  float EngineDamp() const { return m_engine_damp; }
  float BikeFrameMass() const { return m_bike_frame_mass; }
  float RiderTorsoMass() const { return m_rider_torso_mass; }
  float RiderUpperlegMass() const { return m_rider_upperleg_mass; }
  float RiderLowerlegMass() const { return m_rider_lowerleg_mass; }
  float RiderUpperarmMass() const { return m_rider_upperarm_mass; }
  float RiderLowerarmMass() const { return m_rider_lowerarm_mass; }
  float RiderFootMass() const { return m_rider_foot_mass; }
  float RiderHandMass() const { return m_rider_hand_mass; }
  float RiderAnchorsErp() const { return m_rider_anchors_erp; }
  float RiderAnchorsCfm() const { return m_rider_anchors_cfm; }

private:
  float m_world_erp;
  float m_world_cfm;
  float m_world_gravity;
  float m_simulation_speed_factor;
  int m_simulation_step_iterations;
  float m_bike_wheel_radius;
  float m_bike_wheel_base;
  float m_bike_wheel_mass;
  float m_bike_wheel_roll_resistance;
  float m_bike_wheel_roll_resistance_max;
  float m_bike_wheel_roll_velocity_max;
  float m_bike_wheel_erp;
  float m_bike_wheel_cfm;
  float m_bike_wheelblock_grip;
  float m_rider_elbow_x;
  float m_rider_elbow_y;
  float m_rider_hand_x;
  float m_rider_hand_y;
  float m_rider_shoulder_x;
  float m_rider_shoulder_y;
  float m_rider_lowerbody_x;
  float m_rider_lowerbody_y;
  float m_rider_knee_x;
  float m_rider_knee_y;
  float m_rider_foot_x;
  float m_rider_foot_y;
  float m_rider_head_size;
  float m_rider_neck_length;
  float m_bike_rear_suspension_anchor_x;
  float m_bike_rear_suspension_anchor_y;
  float m_bike_front_suspension_anchor_x;
  float m_bike_front_suspension_anchor_y;
  float m_bike_suspensions_spring;
  float m_bike_suspensions_damp;
  float m_rider_spring;
  float m_rider_damp;
  float m_inertial_length;
  float m_inertial_height;
  float m_rider_attitude_torque;
  float m_rider_attitude_defactor;
  float m_mass_elevation;
  float m_engine_rpm_min;
  float m_engine_rpm_max;
  float m_engine_power_max;
  float m_depth_factor;
  float m_dead_wheel_detach_speed;
  float m_bike_brake_factor;
  float m_engine_damp;
  float m_bike_frame_mass;
  float m_rider_torso_mass;
  float m_rider_upperleg_mass;
  float m_rider_lowerleg_mass;
  float m_rider_upperarm_mass;
  float m_rider_lowerarm_mass;
  float m_rider_foot_mass;
  float m_rider_hand_mass;
  float m_rider_anchors_erp;
  float m_rider_anchors_cfm;
};

/*===========================================================================
  Collision.h / Collision.cpp (static lines only: no dynamic blocks, no
  entities, no layers; the dynamic-block loops are empty in that case)
  ===========================================================================*/
#define CD_EPSILON 0.01f

struct Line {
  float x1, y1, x2, y2;
  float fGrip;
};

struct GridCell {
  std::vector<Line *> Lines;
};

class CollisionSystem {
public:
  CollisionSystem() {
    m_pGrid = NULL;
    m_bDynamicTouched = false; /* uninitialized in X-Moto, see report */
  }

  void setDims(float fMinX, float fMinY, float fMaxX, float fMaxY);
  void defineLine(float x1, float y1, float x2, float y2, float grip);
  bool checkCircle(float x, float y, float r);
  int collideLine(float x1,
                  float y1,
                  float x2,
                  float y2,
                  dContact *pContacts,
                  int nMaxC,
                  PhysicsSettings *i_physicsSettings);
  int collideCircle(float x,
                    float y,
                    float r,
                    dContact *pContacts,
                    int nMaxC,
                    PhysicsSettings *i_physicsSettings);

  void clearDynamicTouched(void) { m_bDynamicTouched = false; }
  bool isDynamicTouched(void) { return m_bDynamicTouched; }

private:
  float m_fMinX, m_fMinY, m_fMaxX, m_fMaxY;
  std::vector<Line *> m_Lines;
  float m_fCellWidth, m_fCellHeight;
  int m_nGridWidth, m_nGridHeight;
  GridCell *m_pGrid;
  bool m_bDynamicTouched;

  bool _CheckCircleAndLine(Line *pLine, float x, float y, float r);
  int _CollideCircleAndLine(Line *pLine,
                            float x,
                            float y,
                            float r,
                            dContact *pContacts,
                            int nOldNumC,
                            int nMaxC,
                            float fGrip,
                            PhysicsSettings *i_physicsSettings);
  void _SetWheelContactParams(dContact *pc,
                              const Vector2f &Pos,
                              const Vector2f &NormalT,
                              double fDepth,
                              float fGrip,
                              PhysicsSettings *i_physicsSettings);
  double _CalculateDepth(const Vector2f &Cp, float Cr, Vector2f P);
  double _CalculateCircleLineDepth(const Vector2f &Cp,
                                   float Cr,
                                   Vector2f P1,
                                   Vector2f P2);
  int _AddContactToList(dContact *pContacts,
                        int nNumContacts,
                        dContact *pc,
                        int nMaxContacts);
};

void CollisionSystem::setDims(float fMinX,
                              float fMinY,
                              float fMaxX,
                              float fMaxY) {
  /* Horizontal */
  m_nGridWidth = (int)(ceil((fMaxX - fMinX) / 3.0));
  m_fCellWidth = (fMaxX - fMinX) / m_nGridWidth;

  /* Then vertical */
  m_nGridHeight = (int)ceil((fMaxY - fMinY) / 3.0);
  m_fCellHeight = (fMaxY - fMinY) / m_nGridHeight;

  /* Set bounding box */
  m_fMinX = fMinX;
  m_fMinY = fMinY;
  m_fMaxX = fMaxX;
  m_fMaxY = fMaxY;

  /* Allocate grid structure */
  m_pGrid = new GridCell[m_nGridWidth * m_nGridHeight];
}

void CollisionSystem::defineLine(float x1,
                                 float y1,
                                 float x2,
                                 float y2,
                                 float grip) {
  /* Define bounding box of line */
  float fLineMinX = std::min(x1, x2);
  float fLineMinY = std::min(y1, y2);
  float fLineMaxX = std::max(x1, x2);
  float fLineMaxY = std::max(y1, y2);

  /* Add line */
  Line *pNewLine = new Line;
  pNewLine->x1 = x1;
  pNewLine->y1 = y1;
  pNewLine->x2 = x2;
  pNewLine->y2 = y2;
  pNewLine->fGrip = grip;
  m_Lines.push_back(pNewLine);

  /* Calculate cell coordinates */
  int nMinCX =
    (int)floor(((fLineMinX - m_fMinX - CD_EPSILON) * (float)m_nGridWidth) /
               (m_fMaxX - m_fMinX));
  int nMinCY =
    (int)floor(((fLineMinY - m_fMinY - CD_EPSILON) * (float)m_nGridHeight) /
               (m_fMaxY - m_fMinY));
  int nMaxCX =
    (int)floor(((fLineMaxX - m_fMinX + CD_EPSILON) * (float)m_nGridWidth) /
               (m_fMaxX - m_fMinX));
  int nMaxCY =
    (int)floor(((fLineMaxY - m_fMinY + CD_EPSILON) * (float)m_nGridHeight) /
               (m_fMaxY - m_fMinY));

  if (nMinCX < 0)
    nMinCX = 0;
  if (nMinCY < 0)
    nMinCY = 0;
  if (nMaxCX > m_nGridWidth - 1)
    nMaxCX = m_nGridWidth - 1;
  if (nMaxCY > m_nGridHeight - 1)
    nMaxCY = m_nGridHeight - 1;

  /* Add line to touched cells */
  for (int cx = nMinCX; cx <= nMaxCX; cx++) {
    for (int cy = nMinCY; cy <= nMaxCY; cy++) {
      int i = cx + cy * m_nGridWidth;

      m_pGrid[i].Lines.push_back(pNewLine);
    }
  }
}

bool CollisionSystem::_CheckCircleAndLine(Line *pLine,
                                          float x,
                                          float y,
                                          float r) {
  /* Is circle "behind" the line? */
  float vx = pLine->x2 - pLine->x1;
  float vy = pLine->y2 - pLine->y1;
  float enx = -vy;
  float eny = vx;
  if (enx * x + eny * y < enx * pLine->x1 + eny * pLine->y1) {
    /* Yes it is, can't touch */
    return false;
  }

  /* Too small? */
  if (fabs(vx) < 0.0001f && fabs(vy) < 0.0001f) {
    return false;
  }

  /* Is line endings inside the circle? */
  float dx1 = pLine->x1 - x;
  float dy1 = pLine->y1 - y;
  if (dx1 * dx1 + dy1 * dy1 <= r * r) {
    /* We have a touch! */
    return true;
  }

  float dx2 = pLine->x2 - x;
  float dy2 = pLine->y2 - y;
  if (dx2 * dx2 + dy2 * dy2 <= r * r) {
    /* We have a touch! */
    return true;
  }

  /* Final check */
  Vector2f T1, T2;
  int n = intersectLineCircle2f(Vector2f(x, y),
                                r,
                                Vector2f(pLine->x1, pLine->y1),
                                Vector2f(pLine->x2, pLine->y2),
                                T1,
                                T2);
  if (n > 0)
    return true;
  return false;
}

bool CollisionSystem::checkCircle(float x, float y, float r) {
  /* Calculate bounding box of circle */
  float fMinX = x - r;
  float fMinY = y - r;
  float fMaxX = x + r;
  float fMaxY = y + r;

  /* Calculate cell coordinates */
  int nMinCX =
    (int)floor(((fMinX - m_fMinX - CD_EPSILON) * (float)m_nGridWidth) /
               (m_fMaxX - m_fMinX));
  int nMinCY =
    (int)floor(((fMinY - m_fMinY - CD_EPSILON) * (float)m_nGridHeight) /
               (m_fMaxY - m_fMinY));
  int nMaxCX =
    (int)floor(((fMaxX - m_fMinX + CD_EPSILON) * (float)m_nGridWidth) /
               (m_fMaxX - m_fMinX));
  int nMaxCY =
    (int)floor(((fMaxY - m_fMinY + CD_EPSILON) * (float)m_nGridHeight) /
               (m_fMaxY - m_fMinY));

  if (nMinCX < 0)
    nMinCX = 0;
  if (nMinCY < 0)
    nMinCY = 0;
  if (nMaxCX > m_nGridWidth - 1)
    nMaxCX = m_nGridWidth - 1;
  if (nMaxCY > m_nGridHeight - 1)
    nMaxCY = m_nGridHeight - 1;

  /* (dynamic blocks: none) */

  /* For each cell we might have touched something in... */
  for (int cx = nMinCX; cx <= nMaxCX; cx++) {
    for (int cy = nMinCY; cy <= nMaxCY; cy++) {
      int i = cx + cy * m_nGridWidth;

      /* Empty? That would be nice */
      if (m_pGrid[i].Lines.empty())
        continue;

      /* Check all lines in cell */
      for (unsigned int j = 0; j < m_pGrid[i].Lines.size(); j++) {
        if (_CheckCircleAndLine(m_pGrid[i].Lines[j], x, y, r))
          return true;
      }
    }
  }

  /* Woo, nothing touched */
  return false;
}

int CollisionSystem::collideLine(float x1,
                                 float y1,
                                 float x2,
                                 float y2,
                                 dContact *pContacts,
                                 int nMaxC,
                                 PhysicsSettings *i_physicsSettings) {
  int nNumC = 0;

  /* Calculate bounding box of line */
  float fMinX = std::min(x1, x2);
  float fMinY = std::min(y1, y2);
  float fMaxX = std::max(x1, x2);
  float fMaxY = std::max(y1, y2);

  /* Calculate cell coordinates */
  int nMinCX =
    (int)floor(((fMinX - m_fMinX - CD_EPSILON) * (float)m_nGridWidth) /
               (m_fMaxX - m_fMinX));
  int nMinCY =
    (int)floor(((fMinY - m_fMinY - CD_EPSILON) * (float)m_nGridHeight) /
               (m_fMaxY - m_fMinY));
  int nMaxCX =
    (int)floor(((fMaxX - m_fMinX + CD_EPSILON) * (float)m_nGridWidth) /
               (m_fMaxX - m_fMinX));
  int nMaxCY =
    (int)floor(((fMaxY - m_fMinY + CD_EPSILON) * (float)m_nGridHeight) /
               (m_fMaxY - m_fMinY));

  if (nMinCX < 0)
    nMinCX = 0;
  if (nMinCY < 0)
    nMinCY = 0;
  if (nMaxCX > m_nGridWidth - 1)
    nMaxCX = m_nGridWidth - 1;
  if (nMaxCY > m_nGridHeight - 1)
    nMaxCY = m_nGridHeight - 1;

  /* (dynamic blocks: none) */

  /* For each cell we might have touched something in... */
  for (int cx = nMinCX; cx <= nMaxCX; cx++) {
    for (int cy = nMinCY; cy <= nMaxCY; cy++) {
      int i = cx + cy * m_nGridWidth;

      /* Empty? That would be nice */
      if (m_pGrid[i].Lines.empty())
        continue;

      /* Check all lines in cell */
      for (unsigned int j = 0; j < m_pGrid[i].Lines.size(); j++) {
        float vx = m_pGrid[i].Lines[j]->x2 - m_pGrid[i].Lines[j]->x1;
        float vy = m_pGrid[i].Lines[j]->y2 - m_pGrid[i].Lines[j]->y1;

        /* Too small? */
        if (fabs(vx) < 0.0001f && fabs(vy) < 0.0001f) {
          continue;
        }

        /* Try calculating intersection point */
        Vector2f T;
        int n = intersectLineLine2f(
          Vector2f(x1, y1),
          Vector2f(x2, y2),
          Vector2f(m_pGrid[i].Lines[j]->x1, m_pGrid[i].Lines[j]->y1),
          Vector2f(m_pGrid[i].Lines[j]->x2, m_pGrid[i].Lines[j]->y2),
          T);
        if (n > 0) {
          dContact c;
          Vector2f W = Vector2f(vx, vy);
          W.normalize();

          _SetWheelContactParams(
            &c, T, W, 0.0f, m_pGrid[i].Lines[j]->fGrip, i_physicsSettings);
          nNumC = _AddContactToList(pContacts, nNumC, &c, nMaxC);
        }
      }
    }
  }

  /* Woo, nothing touched */
  return nNumC;
}

int CollisionSystem::_CollideCircleAndLine(Line *pLine,
                                           float x,
                                           float y,
                                           float r,
                                           dContact *pContacts,
                                           int nOldNumC,
                                           int nMaxC,
                                           float fGrip,
                                           PhysicsSettings *i_physicsSettings) {
  int nNumC = nOldNumC;

  /* Is circle "behind" the line? */
  float vx = pLine->x2 - pLine->x1;
  float vy = pLine->y2 - pLine->y1;
  float enx = -vy;
  float eny = vx;
  if (enx * x + eny * y < enx * pLine->x1 + eny * pLine->y1) {
    /* Yes it is, can't touch */
    return nNumC;
  }

  /* Too small? */
  if (fabs(vx) < 0.0001f && fabs(vy) < 0.0001f) {
    return nNumC;
  }

  /* Is line endings inside the circle? */
  float dx1 = pLine->x1 - x;
  float dy1 = pLine->y1 - y;
  if (sqrt(dx1 * dx1 + dy1 * dy1) <= r + 0.0001f) {
    /* We have a touch! */
    dContact c;
    Vector2f W = Vector2f(-dx1, -dy1);
    W.normalize();

    double fDepth =
      _CalculateDepth(Vector2f(x, y), r, Vector2f(pLine->x1, pLine->y1));
    _SetWheelContactParams(
      &c, Vector2f(pLine->x1, pLine->y1), W, fDepth, fGrip, i_physicsSettings);
    nNumC = _AddContactToList(pContacts, nNumC, &c, nMaxC);
  }

  float dx2 = pLine->x2 - x;
  float dy2 = pLine->y2 - y;
  if (sqrt(dx2 * dx2 + dy2 * dy2) <= r + 0.0001f) {
    /* We have a touch! */
    dContact c;
    Vector2f W = Vector2f(-dx2, -dy2);
    W.normalize();

    double fDepth =
      _CalculateDepth(Vector2f(x, y), r, Vector2f(pLine->x2, pLine->y2));
    _SetWheelContactParams(
      &c, Vector2f(pLine->x2, pLine->y2), W, fDepth, fGrip, i_physicsSettings);
    nNumC = _AddContactToList(pContacts, nNumC, &c, nMaxC);
  }

  /* Calculate intersection */
  Vector2f T1, T2;
  int n = intersectLineCircle2f(Vector2f(x, y),
                                r,
                                Vector2f(pLine->x1, pLine->y1),
                                Vector2f(pLine->x2, pLine->y2),
                                T1,
                                T2);
  if (n > 0) {
    dContact c;
    Vector2f W = Vector2f(enx, eny);
    W.normalize();

    double fDepth = _CalculateCircleLineDepth(Vector2f(x, y),
                                              r,
                                              Vector2f(pLine->x1, pLine->y1),
                                              Vector2f(pLine->x2, pLine->y2));

    _SetWheelContactParams(&c, T1, W, fDepth, fGrip, i_physicsSettings);
    nNumC = _AddContactToList(pContacts, nNumC, &c, nMaxC);

    if (n > 1) {
      _SetWheelContactParams(&c, T2, W, fDepth, fGrip, i_physicsSettings);
      nNumC = _AddContactToList(pContacts, nNumC, &c, nMaxC);
    }
  }

  return nNumC;
}

int CollisionSystem::collideCircle(float x,
                                   float y,
                                   float r,
                                   dContact *pContacts,
                                   int nMaxC,
                                   PhysicsSettings *i_physicsSettings) {
  int nNumC = 0;

  /* Calculate bounding box of circle */
  float fMinX = x - r;
  float fMinY = y - r;
  float fMaxX = x + r;
  float fMaxY = y + r;

  /* Calculate cell coordinates */
  int nMinCX =
    (int)floor(((fMinX - m_fMinX - CD_EPSILON) * (float)m_nGridWidth) /
               (m_fMaxX - m_fMinX));
  int nMinCY =
    (int)floor(((fMinY - m_fMinY - CD_EPSILON) * (float)m_nGridHeight) /
               (m_fMaxY - m_fMinY));
  int nMaxCX =
    (int)floor(((fMaxX - m_fMinX + CD_EPSILON) * (float)m_nGridWidth) /
               (m_fMaxX - m_fMinX));
  int nMaxCY =
    (int)floor(((fMaxY - m_fMinY + CD_EPSILON) * (float)m_nGridHeight) /
               (m_fMaxY - m_fMinY));

  if (nMinCX < 0)
    nMinCX = 0;
  if (nMinCY < 0)
    nMinCY = 0;
  if (nMaxCX > m_nGridWidth - 1)
    nMaxCX = m_nGridWidth - 1;
  if (nMaxCY > m_nGridHeight - 1)
    nMaxCY = m_nGridHeight - 1;

  /* (dynamic blocks: none) */

  /* For each cell we might have touched something in... */
  for (int cx = nMinCX; cx <= nMaxCX; cx++) {
    for (int cy = nMinCY; cy <= nMaxCY; cy++) {
      int i = cx + cy * m_nGridWidth;

      /* Empty? That would be nice */
      if (m_pGrid[i].Lines.empty())
        continue;

      /* Check all lines in cell */
      for (unsigned int j = 0; j < m_pGrid[i].Lines.size(); j++) {
        nNumC = _CollideCircleAndLine(m_pGrid[i].Lines[j],
                                      x,
                                      y,
                                      r,
                                      pContacts,
                                      nNumC,
                                      nMaxC,
                                      m_pGrid[i].Lines[j]->fGrip,
                                      i_physicsSettings);
      }
    }
  }

  /* Woo, nothing touched */
  return nNumC;
}

void CollisionSystem::_SetWheelContactParams(
  dContact *pc,
  const Vector2f &Pos,
  const Vector2f &NormalT,
  double fDepth,
  float fGrip,
  PhysicsSettings *i_physicsSettings) {
  memset(pc, 0, sizeof(dContact));
  Vector2f Normal = NormalT;
  Normal.normalize();
  if (fDepth < 0.01f)
    fDepth = 0.0f;
  pc->geom.depth = fDepth;

  pc->geom.normal[0] = Normal.x;
  pc->geom.normal[1] = Normal.y;
  pc->geom.pos[0] = Pos.x;
  pc->geom.pos[1] = Pos.y;
  pc->surface.mu = fGrip;
  pc->surface.soft_erp = i_physicsSettings->BikeWheelErp();
  pc->surface.soft_cfm = i_physicsSettings->BikeWheelCfm();
  pc->surface.mode = dContactApprox1_1 | dContactSlip1;
}

double CollisionSystem::_CalculateDepth(const Vector2f &Cp,
                                        float Cr,
                                        Vector2f P) {
  double fDist = (Cp - P).length();
  double fDepth = Cr - fDist;
  if (fDepth < 0.0f)
    fDepth = 0.0f;
  return fDepth;
}

double CollisionSystem::_CalculateCircleLineDepth(const Vector2f &Cp,
                                                  float Cr,
                                                  Vector2f P1,
                                                  Vector2f P2) {
  Vector2f N;
  N.x = P2.y - P1.y;
  N.y = -(P2.x - P1.x);
  Vector2f R = P1 - Cp;

  if (N.length() > 0.0f) {
    N.normalize();
    double f = R.x * N.x + R.y * N.y;
    return Cr - fabs(f);
  }
  return 0.0f;
}

int CollisionSystem::_AddContactToList(dContact *pContacts,
                                       int nNumContacts,
                                       dContact *pc,
                                       int nMaxContacts) {
  if (nNumContacts == nMaxContacts)
    return nNumContacts;

  for (int i = 0; i < nNumContacts; i++) {
    if (fabs(pContacts[i].geom.pos[0] - pc->geom.pos[0]) < 0.1f &&
        fabs(pContacts[i].geom.pos[1] - pc->geom.pos[1]) < 0.1f)
      return nNumContacts;
  }

  memcpy(&pContacts[nNumContacts], pc, sizeof(dContact));
  nNumContacts++;
  return nNumContacts;
}

/*===========================================================================
  BikeParameters / BikeAnchors
  ===========================================================================*/
class BikeParameters {
public:
  BikeParameters(PhysicsSettings *i_physicsSettings) {
    setDefaults(i_physicsSettings);
  }
  void setDefaults(PhysicsSettings *i_physicsSettings) {
    WR = i_physicsSettings->BikeWheelRadius();
    Wb = i_physicsSettings->BikeWheelBase();
    Wm = i_physicsSettings->BikeWheelMass();
    Ch = i_physicsSettings->MassElevation();
    RVx = i_physicsSettings->BikeRearSuspensionAnchorX();
    RVy = i_physicsSettings->BikeRearSuspensionAnchorY();
    FVx = i_physicsSettings->BikeFrontSuspensionAnchorX();
    FVy = i_physicsSettings->BikeFrontSuspensionAnchorY();
    PEVx = i_physicsSettings->RiderElbowX();
    PEVy = i_physicsSettings->RiderElbowY();
    PHVx = i_physicsSettings->RiderHandX();
    PHVy = i_physicsSettings->RiderHandY();
    PSVx = i_physicsSettings->RiderShoulderX();
    PSVy = i_physicsSettings->RiderShoulderY();
    PLVx = i_physicsSettings->RiderLowerbodyX();
    PLVy = i_physicsSettings->RiderLowerbodyY();
    PKVx = i_physicsSettings->RiderKneeX();
    PKVy = i_physicsSettings->RiderKneeY();
    PFVx = i_physicsSettings->RiderFootX();
    PFVy = i_physicsSettings->RiderFootY();
    BPm_torso = i_physicsSettings->RiderTorsoMass();
    BPm_uleg = i_physicsSettings->RiderUpperlegMass();
    BPm_lleg = i_physicsSettings->RiderLowerlegMass();
    BPm_uarm = i_physicsSettings->RiderUpperarmMass();
    BPm_larm = i_physicsSettings->RiderLowerarmMass();
    BPm_foot = i_physicsSettings->RiderFootMass();
    BPm_hand = i_physicsSettings->RiderHandMass();
    Fm = i_physicsSettings->BikeFrameMass();
    IL = i_physicsSettings->InertialLength();
    IH = i_physicsSettings->InertialHeight();
    RErp = i_physicsSettings->RiderAnchorsErp();
    RCfm = i_physicsSettings->RiderAnchorsCfm();
    fMaxEngine = i_physicsSettings->EnginePowerMax();
    fHeadSize = i_physicsSettings->RiderHeadSize();
    fNeckLength = i_physicsSettings->RiderNeckLength();
  }
  float WheelRadius() const { return WR; }
  float HeadSize() const { return fHeadSize; }
  float MaxEngine() const { return fMaxEngine; }

  float WR, Ch, Wb;
  float RVx, RVy, FVx, FVy;
  float PSVx, PSVy, PEVx, PEVy, PHVx, PHVy, PLVx, PLVy, PKVx, PKVy, PFVx, PFVy;
  float fHeadSize, fNeckLength;
  float Wm, BPm_torso, BPm_uleg, BPm_lleg, BPm_uarm, BPm_larm, BPm_foot,
    BPm_hand, Fm, IL, IH, RErp, RCfm;
  float fMaxEngine;
};

class BikeAnchors {
public:
  Vector2f GroundPoint() const { return Tp; }
  void update(BikeParameters *i_bikeParameters) {
    Tp = Vector2f(0, -i_bikeParameters->Ch);
    Rp = Tp + Vector2f(-0.5f * i_bikeParameters->Wb, i_bikeParameters->WR);
    Fp = Tp + Vector2f(0.5f * i_bikeParameters->Wb, i_bikeParameters->WR);

    AR = Vector2f(i_bikeParameters->RVx, i_bikeParameters->RVy);
    AR2 = Vector2f(-i_bikeParameters->RVx, i_bikeParameters->RVy);

    AF = Vector2f(i_bikeParameters->FVx, i_bikeParameters->FVy);
    AF2 = Vector2f(-i_bikeParameters->FVx, i_bikeParameters->FVy);

    PLAp = (Vector2f(i_bikeParameters->PEVx, i_bikeParameters->PEVy) +
            Vector2f(i_bikeParameters->PHVx, i_bikeParameters->PHVy)) *
           0.5f;
    PLAp2 = (Vector2f(-i_bikeParameters->PEVx, i_bikeParameters->PEVy) +
             Vector2f(-i_bikeParameters->PHVx, i_bikeParameters->PHVy)) *
            0.5f;
    PUAp = (Vector2f(i_bikeParameters->PEVx, i_bikeParameters->PEVy) +
            Vector2f(i_bikeParameters->PSVx, i_bikeParameters->PSVy)) *
           0.5f;
    PUAp2 = (Vector2f(-i_bikeParameters->PEVx, i_bikeParameters->PEVy) +
             Vector2f(-i_bikeParameters->PSVx, i_bikeParameters->PSVy)) *
            0.5f;
    PLLp = (Vector2f(i_bikeParameters->PFVx, i_bikeParameters->PFVy) +
            Vector2f(i_bikeParameters->PKVx, i_bikeParameters->PKVy)) *
           0.5f;
    PLLp2 = (Vector2f(-i_bikeParameters->PFVx, i_bikeParameters->PFVy) +
             Vector2f(-i_bikeParameters->PKVx, i_bikeParameters->PKVy)) *
            0.5f;
    PULp = (Vector2f(i_bikeParameters->PLVx, i_bikeParameters->PLVy) +
            Vector2f(i_bikeParameters->PKVx, i_bikeParameters->PKVy)) *
           0.5f;
    PULp2 = (Vector2f(-i_bikeParameters->PLVx, i_bikeParameters->PLVy) +
             Vector2f(-i_bikeParameters->PKVx, i_bikeParameters->PKVy)) *
            0.5f;
    PTp = (Vector2f(i_bikeParameters->PLVx, i_bikeParameters->PLVy) +
           Vector2f(i_bikeParameters->PSVx, i_bikeParameters->PSVy)) *
          0.5f;
    PTp2 = (Vector2f(-i_bikeParameters->PLVx, i_bikeParameters->PLVy) +
            Vector2f(-i_bikeParameters->PSVx, i_bikeParameters->PSVy)) *
           0.5f;
    PHp = Vector2f(i_bikeParameters->PHVx, i_bikeParameters->PHVy);
    PHp2 = Vector2f(-i_bikeParameters->PHVx, i_bikeParameters->PHVy);
    PFp = Vector2f(i_bikeParameters->PFVx, i_bikeParameters->PFVy);
    PFp2 = Vector2f(-i_bikeParameters->PFVx, i_bikeParameters->PFVy);
  }

  Vector2f Tp, Rp, Fp, AR, AF, AR2, AF2;
  Vector2f PTp, PULp, PLLp, PUAp, PLAp, PHp, PFp;
  Vector2f PTp2, PULp2, PLLp2, PUAp2, PLAp2, PHp2, PFp2;
};

/*===========================================================================
  BikeState (Bike.h / Bike.cpp)
  ===========================================================================*/
enum DriveDir { DD_RIGHT, DD_LEFT };

class BikeState {
public:
  DriveDir Dir;
  float fBikeEngineRPM;

  Vector2f RearWheelP, FrontWheelP, SwingAnchorP, FrontAnchorP, SwingAnchor2P,
    FrontAnchor2P, CenterP;

  float fFrontWheelRot[4];
  float fRearWheelRot[4];
  float fFrameRot[4];

  Vector2f WantedHandP, WantedFootP;
  Vector2f WantedHand2P, WantedFoot2P;

  Vector2f HandP, ElbowP, ShoulderP, LowerBodyP, KneeP, FootP, HeadP;
  Vector2f Hand2P, Elbow2P, Shoulder2P, LowerBody2P, Knee2P, Foot2P, Head2P;

  Vector2f RRearWheelP, RFrontWheelP;
  Vector2f PrevRq, PrevFq, PrevPFq, PrevPHq, PrevPFq2, PrevPHq2;

  BikeState(PhysicsSettings *i_physicsSettings) {
    m_bikeParameters = new BikeParameters(i_physicsSettings);
    m_bikeAnchors = new BikeAnchors();
    reInitializeAnchors();
    clear();
  }
  void reInitializeAnchors() { m_bikeAnchors->update(m_bikeParameters); }
  void clear() {
    CenterP = Vector2f(0, 0);
    Dir = DD_RIGHT;
    fBikeEngineRPM = 0.0f;
    Elbow2P = Vector2f(0, 0);
    ElbowP = Vector2f(0, 0);
    Foot2P = Vector2f(0, 0);
    FootP = Vector2f(0, 0);
    FrontAnchor2P = Vector2f(0, 0);
    FrontAnchorP = Vector2f(0, 0);
    FrontWheelP = Vector2f(0, 0);
    Hand2P = Vector2f(0, 0);
    HandP = Vector2f(0, 0);
    Head2P = Vector2f(0, 0);
    HeadP = Vector2f(0, 0);
    Knee2P = Vector2f(0, 0);
    KneeP = Vector2f(0, 0);
    LowerBody2P = Vector2f(0, 0);
    LowerBodyP = Vector2f(0, 0);
    PrevFq = Vector2f(0, 0);
    PrevRq = Vector2f(0, 0);
    PrevPFq = Vector2f(0, 0);
    PrevPHq = Vector2f(0, 0);
    PrevPFq2 = Vector2f(0, 0);
    PrevPHq2 = Vector2f(0, 0);
    RearWheelP = Vector2f(0, 0);
    RFrontWheelP = Vector2f(0, 0);
    RRearWheelP = Vector2f(0, 0);
    Shoulder2P = Vector2f(0, 0);
    ShoulderP = Vector2f(0, 0);
    SwingAnchor2P = Vector2f(0, 0);
    SwingAnchorP = Vector2f(0, 0);
  }
  BikeAnchors *Anchors() { return m_bikeAnchors; }
  BikeParameters *Parameters() { return m_bikeParameters; }

private:
  BikeParameters *m_bikeParameters;
  BikeAnchors *m_bikeAnchors;
};

/*===========================================================================
  BikeController.cpp (BikeControllerPlayer)
  ===========================================================================*/
class BikeControllerPlayer {
public:
  BikeControllerPlayer() {
    m_brokenBreaks = false;
    stopControls();
  }
  float Drive() const { return m_drive; }
  float Pull() const { return m_pull; }
  bool ChangeDir() const { return m_changeDir; }
  void stopControls() {
    m_drive = 0.0;
    m_pull = 0.0;
    m_changeDir = false;
    m_throttle = 0.0;
    m_break = 0.0;
  }
  void setThrottle(float i_throttle) {
    m_throttle = i_throttle;
    if (m_throttle > 0.0f) {
      m_drive = m_throttle;
    } else if (m_throttle == 0.0f) {
      m_drive = -m_break;
    }
  }
  void setBreak(float i_break) {
    if (m_brokenBreaks) {
      return;
    }
    m_break = i_break;
    if (m_break > 0.0f) {
      m_drive = -m_break;
    } else if (m_break == 0.0f) {
      m_drive = m_throttle;
    }
  }
  void setPull(float i_pull) { m_pull = i_pull; }
  void setChangeDir(bool i_changeDir) { m_changeDir = i_changeDir; }

private:
  float m_drive, m_pull;
  bool m_changeDir;
  float m_throttle, m_break;
  bool m_brokenBreaks;
};

/*===========================================================================
  Biker + PlayerLocalBiker (Bike.cpp / BikePlayer.cpp)
  ===========================================================================*/
#define PHYS_STEP_SIZE 1
#define PHYS_SLEEP_EPS 0.02
#define PHYS_SLEEP_FRAMES 20

class Scene;

class PlayerLocalBiker {
public:
  PlayerLocalBiker(PhysicsSettings *i_physicsSettings,
                   Vector2f i_position,
                   DriveDir i_direction,
                   Vector2f i_gravity,
                   Scene *i_scene);

  /* Biker */
  BikeState *m_bikeState;
  bool m_finished;
  bool m_dead;
  int m_deadTime;
  bool m_bodyDetach;
  bool m_wheelDetach;
  PhysicsSettings *m_physicsSettings;
  float m_changeDirPer;
  Scene *m_scene; /* stands for m_bikerHooks (SceneOnBikerHooks) */

  bool isFinished() const { return m_finished; }
  bool isDead() const { return m_dead; }
  void setDead(bool i_value, int i_deadTime = 0) {
    m_dead = i_value;
    m_deadTime = i_deadTime;
    /* (death sound) */
  }
  void clearStates() {
    m_bikeState->clear();
    if (isDead() == false && isFinished() == false) {
      getControler()->stopControls();
    }
  }
  BikeControllerPlayer *getControler() { return m_BikeC; }

  void updateToTime(int i_time,
                    int i_timeStep,
                    CollisionSystem *i_collisionSystem,
                    Vector2f i_gravity);
  void initToPosition(Vector2f i_position,
                      DriveDir i_direction,
                      Vector2f i_gravity);
  void setBodyDetach(bool state);
  float getBikeLinearVel();
  void resetAutoDisabler() { m_nStillFrames = 0; }

  /* PlayerLocalBiker */
  BikeControllerPlayer *m_BikeC;
  bool m_bFirstPhysicsUpdate;
  float m_fAttitudeCon;
  float m_fNextAttitudeCon;
  float m_fLastAttitudeDir;
  int m_nStillFrames;

  Vector2f m_PrevRearWheelP;
  Vector2f m_PrevFrontWheelP;
  Vector2f m_PrevHeadP;
  Vector2f m_PrevHead2P;
  Vector2f m_PrevActiveHead;

  dBodyID m_FrameBodyID;
  dMass m_FrameMass;
  dBodyID m_RearWheelBodyID;
  dMass m_RearWheelMass;
  dBodyID m_FrontWheelBodyID;
  dMass m_FrontWheelMass;
  dBodyID m_PlayerTorsoBodyID;
  dMass m_PlayerTorsoMass;
  dBodyID m_PlayerLArmBodyID;
  dMass m_PlayerLArmMass;
  dBodyID m_PlayerUArmBodyID;
  dMass m_PlayerUArmMass;
  dBodyID m_PlayerLLegBodyID;
  dMass m_PlayerLLegMass;
  dBodyID m_PlayerULegBodyID;
  dMass m_PlayerULegMass;
  dBodyID m_PlayerHandAnchorBodyID;
  dMass m_PlayerHandAnchorMass;
  dBodyID m_PlayerFootAnchorBodyID;
  dMass m_PlayerFootAnchorMass;
  dJointID m_FootHingeID;
  dJointID m_KneeHingeID;
  dJointID m_LowerBodyHingeID;
  dJointID m_ShoulderHingeID;
  dJointID m_ElbowHingeID;
  dJointID m_HandHingeID;
  dBodyID m_PlayerTorsoBodyID2;
  dBodyID m_PlayerLArmBodyID2;
  dBodyID m_PlayerUArmBodyID2;
  dBodyID m_PlayerLLegBodyID2;
  dBodyID m_PlayerULegBodyID2;
  dBodyID m_PlayerHandAnchorBodyID2;
  dBodyID m_PlayerFootAnchorBodyID2;
  dJointID m_FootHingeID2;
  dJointID m_KneeHingeID2;
  dJointID m_LowerBodyHingeID2;
  dJointID m_ShoulderHingeID2;
  dJointID m_ElbowHingeID2;
  dJointID m_HandHingeID2;
  dJointGroupID m_ContactGroup;
  bool bFrontWheelTouching;
  bool bRearWheelTouching;
  dWorldID m_WorldID;
  bool m_clearDynamicTouched;

  /* for the output only */
  int m_lastFrontContacts, m_lastRearContacts;

  void initPhysics(Vector2f i_gravity);
  void uninitPhysics();
  void updatePhysics(int i_time,
                     int i_timeStep,
                     CollisionSystem *v_collisionSystem,
                     Vector2f i_gravity);
  void updateGameState();
  void prepareBikePhysics(Vector2f StartPos);
  void prepareRider(Vector2f StartPos);
  bool intersectHeadLevel(Vector2f Cp,
                          float Cr,
                          const Vector2f &LastCp,
                          CollisionSystem *v_collisionSystem);
  int intersectWheelLevel(Vector2f Cp,
                          float Cr,
                          dContact *pContacts,
                          CollisionSystem *v_collisionSystem);
  int intersectBodyLevel(Vector2f Cp,
                         float Cr,
                         dContact *pContacts,
                         CollisionSystem *v_collisionSystem);
};

/*===========================================================================
  Scene (just what one local player needs)
  ===========================================================================*/
class Scene {
public:
  Scene() {
    m_time = 0;
    m_player = NULL;
    m_pendingPlayerDies = 0;
  }
  int getTime() const { return m_time; }

  /* SceneOnBikerHooks::onHeadTouches */
  void onHeadTouches() {
    if (m_player->isDead() == false) {
      /* createGameEvent(new MGE_PlayerDies(getTime(), false, 0)) */
      m_pendingPlayerDies++;
    }
  }

  void killPlayer() {
    if (m_player->isDead() == false && m_player->isFinished() == false) {
      m_player->setDead(true, getTime());
      m_player->setBodyDetach(true);
      m_player->getControler()->stopControls();
    }
  }

  void executeEvents() {
    while (m_pendingPlayerDies > 0) {
      killPlayer(); /* MGE_PlayerDies::doAction */
      m_pendingPlayerDies--;
    }
  }

  /* Scene::updateLevel(PHYS_STEP_SIZE, ...) with nothing but the player */
  void updateLevel(int timeStep) {
    m_time += timeStep;
    /* updatePlayers(timeStep, i_updateDiedPlayers = true) */
    m_player->updateToTime(m_time, timeStep, &m_Collision, m_PhysGravity);
    executeEvents();
  }

  int m_time;
  CollisionSystem m_Collision;
  Vector2f m_PhysGravity;
  PlayerLocalBiker *m_player;
  int m_pendingPlayerDies;
};

PlayerLocalBiker::PlayerLocalBiker(PhysicsSettings *i_physicsSettings,
                                   Vector2f i_position,
                                   DriveDir i_direction,
                                   Vector2f i_gravity,
                                   Scene *i_scene) {
  /* Biker::Biker */
  m_physicsSettings = i_physicsSettings;
  m_bikeState = new BikeState(m_physicsSettings);
  m_dead = false;
  m_deadTime = 0;
  m_finished = false;
  m_scene = i_scene;
  m_bodyDetach = false;
  m_wheelDetach = false;
  m_changeDirPer = 1.0;

  /* PlayerLocalBiker::PlayerLocalBiker */
  m_BikeC = new BikeControllerPlayer();

  bFrontWheelTouching = false;
  bRearWheelTouching = false;

  m_nStillFrames = 0;
  m_clearDynamicTouched = false;
  m_fLastAttitudeDir = 0.0f; /* uninitialized in X-Moto, see report */
  m_lastFrontContacts = m_lastRearContacts = 0;

  initPhysics(i_gravity);
  initToPosition(i_position, i_direction, i_gravity);
}

void PlayerLocalBiker::updateToTime(int i_time,
                                    int i_timeStep,
                                    CollisionSystem *i_collisionSystem,
                                    Vector2f i_gravity) {
  /* Biker::updateToTime */
  /* update direction - even if the biker is dead of finished */
  if (m_changeDirPer < 1.0) {
    m_changeDirPer += ((float)i_timeStep) * 3.0 / 100.0;
    if (m_changeDirPer > 1.0) {
      m_changeDirPer = 1.0;
    }
  }
  /* (engine sound) */

  if (isFinished()) {
    return;
  }

  updatePhysics(i_time, i_timeStep, i_collisionSystem, i_gravity);
  updateGameState();

  if (isDead()) {
    return;
  }

  /* controler */
  if (m_BikeC->ChangeDir()) {
    m_BikeC->setChangeDir(false);
    m_bikeState->Dir =
      m_bikeState->Dir == DD_LEFT ? DD_RIGHT : DD_LEFT; /* switch */
    m_changeDirPer = 0.0;
  }

  /* (somersault counter: hooks only) */
}

void PlayerLocalBiker::initPhysics(Vector2f i_gravity) {
  m_bFirstPhysicsUpdate = true;

  /* Setup ODE */
  m_WorldID = dWorldCreate();
  dWorldSetERP(m_WorldID, m_physicsSettings->WorldErp());
  dWorldSetCFM(m_WorldID, m_physicsSettings->WorldCfm());

  dWorldSetGravity(m_WorldID, i_gravity.x, i_gravity.y, 0);

  m_ContactGroup = dJointGroupCreate(0);

  dWorldSetQuickStepNumIterations(
    m_WorldID, m_physicsSettings->SimulationStepIterations());

  m_bikeState->Parameters()->setDefaults(m_physicsSettings);
}

void PlayerLocalBiker::uninitPhysics(void) {
  dJointGroupDestroy(m_ContactGroup);
  dWorldDestroy(m_WorldID);
}

void PlayerLocalBiker::updatePhysics(int i_time,
                                     int i_timeStep,
                                     CollisionSystem *v_collisionSystem,
                                     Vector2f i_gravity) {
  /* Update gravity vector */
  dWorldSetGravity(m_WorldID, i_gravity.x, i_gravity.y, 0);

  /* Should we disable stuff? Ok ODE has an autodisable feature, but i'd rather
     roll my own here. */
  const dReal *pfFront = dBodyGetLinearVel(m_FrontWheelBodyID);
  const dReal *pfRear = dBodyGetLinearVel(m_RearWheelBodyID);
  const dReal *pfFrame = dBodyGetLinearVel(m_FrameBodyID);

  if (fabs(pfFront[0]) < PHYS_SLEEP_EPS && fabs(pfFront[1]) < PHYS_SLEEP_EPS &&
      fabs(pfRear[0]) < PHYS_SLEEP_EPS && fabs(pfRear[1]) < PHYS_SLEEP_EPS &&
      fabs(pfFrame[0]) < PHYS_SLEEP_EPS && fabs(pfFrame[1]) < PHYS_SLEEP_EPS) {
    m_nStillFrames++;
  } else {
    m_nStillFrames = 0;
  }
  bool bSleep = false;

  if (m_nStillFrames > PHYS_SLEEP_FRAMES && !m_clearDynamicTouched) {
    bSleep = true;
    dBodyDisable(m_FrontWheelBodyID);
    dBodyDisable(m_RearWheelBodyID);
    dBodyDisable(m_FrameBodyID);
  } else {
    if (!dBodyIsEnabled(m_FrontWheelBodyID))
      dBodyEnable(m_FrontWheelBodyID);
    if (!dBodyIsEnabled(m_RearWheelBodyID))
      dBodyEnable(m_RearWheelBodyID);
    if (!dBodyIsEnabled(m_FrameBodyID))
      dBodyEnable(m_FrameBodyID);
  }

  /* (external forces: none) */

  if (!bSleep) {
    /* Update front suspension */
    Vector2f Fq = m_bikeState->RFrontWheelP - m_bikeState->FrontWheelP;
    Vector2f Fqv = Fq - m_bikeState->PrevFq;
    Vector2f FSpring = Fq * m_physicsSettings->BikeSuspensionsSpring();
    Vector2f FDamp = Fqv * m_physicsSettings->BikeSuspensionsDamp();
    Vector2f FTotal = FSpring + FDamp;
    if (m_wheelDetach == false || m_bikeState->Dir == DD_LEFT) {
      dBodyAddForce(m_FrontWheelBodyID, FTotal.x, FTotal.y, 0);
      dBodyAddForceAtPos(m_FrameBodyID,
                         -FTotal.x,
                         -FTotal.y,
                         0,
                         m_bikeState->RFrontWheelP.x,
                         m_bikeState->RFrontWheelP.y,
                         0);
    }
    m_bikeState->PrevFq = Fq;

    /* Update rear suspension */
    Vector2f Rq = m_bikeState->RRearWheelP - m_bikeState->RearWheelP;
    Vector2f Rqv = Rq - m_bikeState->PrevRq;
    Vector2f RSpring = Rq * m_physicsSettings->BikeSuspensionsSpring();
    Vector2f RDamp = Rqv * m_physicsSettings->BikeSuspensionsDamp();
    Vector2f RTotal = RSpring + RDamp;
    if (m_wheelDetach == false || m_bikeState->Dir == DD_RIGHT) {
      dBodyAddForce(m_RearWheelBodyID, RTotal.x, RTotal.y, 0);
      dBodyAddForceAtPos(m_FrameBodyID,
                         -RTotal.x,
                         -RTotal.y,
                         0,
                         m_bikeState->RRearWheelP.x,
                         m_bikeState->RRearWheelP.y,
                         0);
    }
    m_bikeState->PrevRq = Rq;

    /* (squeek: sound only) */
  }

  /* Apply attitude control (SIMPLISTIC!) */
  if (isDead() == false && isFinished() == false) {
    if ((m_BikeC->Pull() != 0.0f) &&
        (i_time / 100.0 > m_fNextAttitudeCon /*XXX*/ ||
         (m_BikeC->Pull() * m_fLastAttitudeDir < 0) /*XXX*/)) {
      m_fAttitudeCon =
        m_BikeC->Pull() * m_physicsSettings->RiderAttitudeTorque();
      m_fLastAttitudeDir = m_fAttitudeCon;
      m_fNextAttitudeCon = (i_time / 100.0) + (0.6f * fabsf(m_BikeC->Pull()));
    }
  }

  if (m_fAttitudeCon != 0.0f) {
    m_nStillFrames = 0;
    dBodyEnable(m_FrontWheelBodyID);
    dBodyEnable(m_RearWheelBodyID);
    dBodyEnable(m_FrameBodyID);
    dBodyAddTorque(m_FrameBodyID, 0, 0, m_fAttitudeCon);
  }

  m_fAttitudeCon *= m_physicsSettings->RiderAttitudeDefactor();
  if (fabs(m_fAttitudeCon) < 100) { /* make sure we glue to zero */
    m_fAttitudeCon = 0.0f;
  }

  float fRearWheelAngVel = dBodyGetAngularVel(m_RearWheelBodyID)[2];
  float fFrontWheelAngVel = dBodyGetAngularVel(m_FrontWheelBodyID)[2];

  /* Misc */
  if (!bSleep) {
    if (fRearWheelAngVel > -(m_physicsSettings->BikeWheelRoll_velocityMax()) &&
        fRearWheelAngVel < m_physicsSettings->BikeWheelRoll_velocityMax())
      dBodyAddTorque(m_RearWheelBodyID,
                     0,
                     0,
                     -dBodyGetAngularVel(m_RearWheelBodyID)[2] *
                       m_physicsSettings->BikeWheelRoll_resistance());
    else
      dBodyAddTorque(m_RearWheelBodyID,
                     0,
                     0,
                     -dBodyGetAngularVel(m_RearWheelBodyID)[2] *
                       m_physicsSettings->BikeWheelRoll_resistanceMax());

    if (fFrontWheelAngVel > -(m_physicsSettings->BikeWheelRoll_velocityMax()) &&
        fFrontWheelAngVel < m_physicsSettings->BikeWheelRoll_velocityMax())
      dBodyAddTorque(m_FrontWheelBodyID,
                     0,
                     0,
                     -dBodyGetAngularVel(m_FrontWheelBodyID)[2] *
                       m_physicsSettings->BikeWheelRoll_resistance());
    else
      dBodyAddTorque(m_FrontWheelBodyID,
                     0,
                     0,
                     -dBodyGetAngularVel(m_FrontWheelBodyID)[2] *
                       m_physicsSettings->BikeWheelRoll_resistanceMax());
  }

  /* Update RPM */
  if (isDead() == false && isFinished() == false) {
    if (m_bikeState->Dir == DD_RIGHT) {
      float f = -fRearWheelAngVel;
      if (f < 0.0f)
        f = 0.0f;
      m_bikeState->fBikeEngineRPM =
        m_physicsSettings->EngineRpmMin() +
        (m_physicsSettings->EngineRpmMax() -
         m_physicsSettings->EngineRpmMin()) *
          (f / m_physicsSettings->BikeWheelRoll_velocityMax()) *
          m_BikeC->Drive();
      if (m_bikeState->fBikeEngineRPM < m_physicsSettings->EngineRpmMin())
        m_bikeState->fBikeEngineRPM = m_physicsSettings->EngineRpmMin();
      if (m_bikeState->fBikeEngineRPM > m_physicsSettings->EngineRpmMax())
        m_bikeState->fBikeEngineRPM = m_physicsSettings->EngineRpmMax();
    } else if (m_bikeState->Dir == DD_LEFT) {
      float f = fFrontWheelAngVel;
      if (f < 0.0f)
        f = 0.0f;
      m_bikeState->fBikeEngineRPM =
        m_physicsSettings->EngineRpmMin() +
        (m_physicsSettings->EngineRpmMax() -
         m_physicsSettings->EngineRpmMin()) *
          (f / m_physicsSettings->BikeWheelRoll_velocityMax()) *
          m_BikeC->Drive();
      if (m_bikeState->fBikeEngineRPM < m_physicsSettings->EngineRpmMin())
        m_bikeState->fBikeEngineRPM = m_physicsSettings->EngineRpmMin();
      if (m_bikeState->fBikeEngineRPM > m_physicsSettings->EngineRpmMax())
        m_bikeState->fBikeEngineRPM = m_physicsSettings->EngineRpmMax();
    }
  }

  /* Apply motor/brake torques */
  if (isDead() == false && isFinished() == false) {
    if (m_BikeC->Drive() < 0.0f) {
      /* Brake! */
      if (!bSleep) {
        dBodyAddTorque(m_RearWheelBodyID,
                       0,
                       0,
                       dBodyGetAngularVel(m_RearWheelBodyID)[2] *
                         m_physicsSettings->BikeBrakeFactor() *
                         m_BikeC->Drive());
        dBodyAddTorque(m_FrontWheelBodyID,
                       0,
                       0,
                       dBodyGetAngularVel(m_FrontWheelBodyID)[2] *
                         m_physicsSettings->BikeBrakeFactor() *
                         m_BikeC->Drive());
      }
    } else {
      /* Throttle? */
      if (m_BikeC->Drive() > 0.0f) {
        if (m_bikeState->Dir == DD_RIGHT) {
          if (fRearWheelAngVel >
              -(m_physicsSettings->BikeWheelRoll_velocityMax())) {
            m_nStillFrames = 0;
            dBodyEnable(m_FrontWheelBodyID);
            dBodyEnable(m_RearWheelBodyID);
            dBodyEnable(m_FrameBodyID);
            dBodyAddTorque(m_RearWheelBodyID,
                           0,
                           0,
                           -m_bikeState->Parameters()->MaxEngine() *
                             m_physicsSettings->EngineDamp() *
                             m_BikeC->Drive());
          }
        } else {
          if (fFrontWheelAngVel <
              m_physicsSettings->BikeWheelRoll_velocityMax()) {
            m_nStillFrames = 0;
            dBodyEnable(m_FrontWheelBodyID);
            dBodyEnable(m_RearWheelBodyID);
            dBodyEnable(m_FrameBodyID);
            dBodyAddTorque(m_FrontWheelBodyID,
                           0,
                           0,
                           m_bikeState->Parameters()->MaxEngine() *
                             m_physicsSettings->EngineDamp() *
                             m_BikeC->Drive());
          }
        }
      }
    }
  }

  /* Perform collision detection between the bike and the level blocks */
  v_collisionSystem->clearDynamicTouched();

  int nNumContacts;
  dContact Contacts[100];

  nNumContacts = intersectWheelLevel(m_bikeState->FrontWheelP,
                                     m_bikeState->Parameters()->WheelRadius(),
                                     Contacts,
                                     v_collisionSystem);
  m_lastFrontContacts = nNumContacts;
  if (nNumContacts > 0) {
    if (bFrontWheelTouching == false) {
      bFrontWheelTouching = true;
    }
  } else {
    if (bFrontWheelTouching) {
      bFrontWheelTouching = false;
    }
  }
  if (v_collisionSystem->isDynamicTouched()) {
    if (!dBodyIsEnabled(m_FrontWheelBodyID))
      dBodyEnable(m_FrontWheelBodyID);
    if (!dBodyIsEnabled(m_RearWheelBodyID))
      dBodyEnable(m_RearWheelBodyID);
    if (!dBodyIsEnabled(m_FrameBodyID))
      dBodyEnable(m_FrameBodyID);
  }
  if (dBodyIsEnabled(m_FrontWheelBodyID)) {
    for (int i = 0; i < nNumContacts; i++) {
      dJointAttach(dJointCreateContact(m_WorldID, m_ContactGroup, &Contacts[i]),
                   m_FrontWheelBodyID,
                   0);
    }
    /* (wheel spin particles) */
  }

  nNumContacts = intersectWheelLevel(m_bikeState->RearWheelP,
                                     m_bikeState->Parameters()->WheelRadius(),
                                     Contacts,
                                     v_collisionSystem);
  m_lastRearContacts = nNumContacts;
  if (nNumContacts > 0) {
    if (bRearWheelTouching == false) {
      bRearWheelTouching = true;
    }
  } else {
    if (bRearWheelTouching) {
      bRearWheelTouching = false;
    }
  }

  if (v_collisionSystem->isDynamicTouched()) {
    if (!dBodyIsEnabled(m_FrontWheelBodyID))
      dBodyEnable(m_FrontWheelBodyID);
    if (!dBodyIsEnabled(m_RearWheelBodyID))
      dBodyEnable(m_RearWheelBodyID);
    if (!dBodyIsEnabled(m_FrameBodyID))
      dBodyEnable(m_FrameBodyID);
  }
  if (dBodyIsEnabled(m_RearWheelBodyID)) {
    for (int i = 0; i < nNumContacts; i++) {
      dJointAttach(dJointCreateContact(m_WorldID, m_ContactGroup, &Contacts[i]),
                   m_RearWheelBodyID,
                   0);
    }
    /* (wheel spin particles) */
  }

  /* body */
  if (m_bodyDetach) {
    float v_memberRay = 0.1;
    float v_detachGrip = 0.8;

    // ShoulderP
    if (m_bikeState->Dir == DD_RIGHT) {
      nNumContacts = intersectBodyLevel(
        m_bikeState->ShoulderP, v_memberRay, Contacts, v_collisionSystem);
    } else {
      nNumContacts = intersectBodyLevel(
        m_bikeState->Shoulder2P, v_memberRay, Contacts, v_collisionSystem);
    }
    for (int i = 0; i < nNumContacts; i++) {
      Contacts[i].surface.mu = v_detachGrip;
      dJointAttach(dJointCreateContact(m_WorldID, m_ContactGroup, &Contacts[i]),
                   m_bikeState->Dir == DD_RIGHT ? m_PlayerTorsoBodyID
                                                : m_PlayerTorsoBodyID2,
                   0);
      dJointAttach(dJointCreateContact(m_WorldID, m_ContactGroup, &Contacts[i]),
                   m_bikeState->Dir == DD_RIGHT ? m_PlayerUArmBodyID
                                                : m_PlayerUArmBodyID2,
                   0);
    }

    // LowerBodyP
    if (m_bikeState->Dir == DD_RIGHT) {
      nNumContacts = intersectBodyLevel(
        m_bikeState->LowerBodyP, v_memberRay, Contacts, v_collisionSystem);
    } else {
      nNumContacts = intersectBodyLevel(
        m_bikeState->LowerBody2P, v_memberRay, Contacts, v_collisionSystem);
    }
    for (int i = 0; i < nNumContacts; i++) {
      Contacts[i].surface.mu = v_detachGrip;
      dJointAttach(dJointCreateContact(m_WorldID, m_ContactGroup, &Contacts[i]),
                   m_bikeState->Dir == DD_RIGHT ? m_PlayerTorsoBodyID
                                                : m_PlayerTorsoBodyID2,
                   0);
      dJointAttach(dJointCreateContact(m_WorldID, m_ContactGroup, &Contacts[i]),
                   m_bikeState->Dir == DD_RIGHT ? m_PlayerULegBodyID
                                                : m_PlayerULegBodyID2,
                   0);
    }

    // ElbowP
    if (m_bikeState->Dir == DD_RIGHT) {
      nNumContacts = intersectBodyLevel(
        m_bikeState->ElbowP, v_memberRay, Contacts, v_collisionSystem);
    } else {
      nNumContacts = intersectBodyLevel(
        m_bikeState->Elbow2P, v_memberRay, Contacts, v_collisionSystem);
    }
    for (int i = 0; i < nNumContacts; i++) {
      Contacts[i].surface.mu = v_detachGrip;
      dJointAttach(dJointCreateContact(m_WorldID, m_ContactGroup, &Contacts[i]),
                   m_bikeState->Dir == DD_RIGHT ? m_PlayerUArmBodyID
                                                : m_PlayerUArmBodyID2,
                   0);
      dJointAttach(dJointCreateContact(m_WorldID, m_ContactGroup, &Contacts[i]),
                   m_bikeState->Dir == DD_RIGHT ? m_PlayerLArmBodyID
                                                : m_PlayerLArmBodyID2,
                   0);
    }

    // HandP
    if (m_bikeState->Dir == DD_RIGHT) {
      nNumContacts = intersectBodyLevel(
        m_bikeState->HandP, v_memberRay, Contacts, v_collisionSystem);
    } else {
      nNumContacts = intersectBodyLevel(
        m_bikeState->Hand2P, v_memberRay, Contacts, v_collisionSystem);
    }
    for (int i = 0; i < nNumContacts; i++) {
      Contacts[i].surface.mu = v_detachGrip;
      dJointAttach(dJointCreateContact(m_WorldID, m_ContactGroup, &Contacts[i]),
                   m_bikeState->Dir == DD_RIGHT ? m_PlayerLArmBodyID
                                                : m_PlayerLArmBodyID2,
                   0);
    }

    // KneeP
    if (m_bikeState->Dir == DD_RIGHT) {
      nNumContacts = intersectBodyLevel(
        m_bikeState->KneeP, v_memberRay, Contacts, v_collisionSystem);
    } else {
      nNumContacts = intersectBodyLevel(
        m_bikeState->Knee2P, v_memberRay, Contacts, v_collisionSystem);
    }
    for (int i = 0; i < nNumContacts; i++) {
      Contacts[i].surface.mu = v_detachGrip;
      dJointAttach(dJointCreateContact(m_WorldID, m_ContactGroup, &Contacts[i]),
                   m_bikeState->Dir == DD_RIGHT ? m_PlayerULegBodyID
                                                : m_PlayerULegBodyID2,
                   0);
      dJointAttach(dJointCreateContact(m_WorldID, m_ContactGroup, &Contacts[i]),
                   m_bikeState->Dir == DD_RIGHT ? m_PlayerLLegBodyID
                                                : m_PlayerLLegBodyID2,
                   0);
    }

    // FootP
    if (m_bikeState->Dir == DD_RIGHT) {
      nNumContacts = intersectBodyLevel(
        m_bikeState->FootP, v_memberRay, Contacts, v_collisionSystem);
    } else {
      nNumContacts = intersectBodyLevel(
        m_bikeState->Foot2P, v_memberRay, Contacts, v_collisionSystem);
    }
    for (int i = 0; i < nNumContacts; i++) {
      Contacts[i].surface.mu = v_detachGrip;
      dJointAttach(dJointCreateContact(m_WorldID, m_ContactGroup, &Contacts[i]),
                   m_bikeState->Dir == DD_RIGHT ? m_PlayerLLegBodyID
                                                : m_PlayerLLegBodyID2,
                   0);
    }
  }

  /* Player head */
  if (m_bikeState->Dir == DD_RIGHT) {
    if (intersectHeadLevel(m_bikeState->HeadP,
                           m_bikeState->Parameters()->HeadSize(),
                           m_PrevActiveHead,
                           v_collisionSystem)) {
      m_scene->onHeadTouches();
    }

    m_PrevActiveHead = m_bikeState->HeadP;
  } else if (m_bikeState->Dir == DD_LEFT) {
    if (intersectHeadLevel(m_bikeState->Head2P,
                           m_bikeState->Parameters()->HeadSize(),
                           m_PrevActiveHead,
                           v_collisionSystem)) {
      m_scene->onHeadTouches();
    }

    m_PrevActiveHead = m_bikeState->Head2P;
  }

  m_PrevFrontWheelP = m_bikeState->FrontWheelP;
  m_PrevRearWheelP = m_bikeState->RearWheelP;
  m_PrevHeadP = m_bikeState->HeadP;
  m_PrevHead2P = m_bikeState->Head2P;

  /* Move rider along bike -- calculate handlebar and footpeg coords */
  Vector2f FootRP, HandRP;

  FootRP = m_bikeState->WantedFootP;
  HandRP = m_bikeState->WantedHandP;

  Vector2f PFq = FootRP - m_bikeState->FootP;
  Vector2f PFqv = PFq - m_bikeState->PrevPFq;
  Vector2f PFSpring = PFq * m_physicsSettings->RiderSpring();
  Vector2f PFDamp = PFqv * m_physicsSettings->RiderDamp();
  Vector2f PFTotal = PFSpring + PFDamp;
  if (m_bodyDetach == false) {
    dBodyAddForce(m_PlayerFootAnchorBodyID, PFTotal.x, PFTotal.y, 0);
  }

  m_bikeState->PrevPFq = PFq;

  Vector2f PHq = HandRP - m_bikeState->HandP;
  Vector2f PHqv = PHq - m_bikeState->PrevPHq;
  Vector2f PHSpring = PHq * m_physicsSettings->RiderSpring();
  Vector2f PHDamp = PHqv * m_physicsSettings->RiderDamp();
  Vector2f PHTotal = PHSpring + PHDamp;
  if (m_bodyDetach == false) {
    dBodyAddForce(m_PlayerHandAnchorBodyID, PHTotal.x, PHTotal.y, 0);
  }
  m_bikeState->PrevPHq = PHq;

  FootRP = m_bikeState->WantedFoot2P;
  HandRP = m_bikeState->WantedHand2P;

  PFq = FootRP - m_bikeState->Foot2P;
  PFqv = PFq - m_bikeState->PrevPFq2;
  PFSpring = PFq * m_physicsSettings->RiderSpring();
  PFDamp = PFqv * m_physicsSettings->RiderDamp();
  PFTotal = PFSpring + PFDamp;
  if (m_bodyDetach == false) {
    dBodyAddForce(m_PlayerFootAnchorBodyID2, PFTotal.x, PFTotal.y, 0);
  }
  m_bikeState->PrevPFq2 = PFq;

  PHq = HandRP - m_bikeState->Hand2P;
  PHqv = PHq - m_bikeState->PrevPHq2;
  PHSpring = PHq * m_physicsSettings->RiderSpring();
  PHDamp = PHqv * m_physicsSettings->RiderDamp();
  PHTotal = PHSpring + PHDamp;
  if (m_bodyDetach == false) {
    dBodyAddForce(m_PlayerHandAnchorBodyID2, PHTotal.x, PHTotal.y, 0);
  }
  m_bikeState->PrevPHq2 = PHq;

  /* Perform world simulation step */
  dWorldQuickStep(m_WorldID,
                  ((float)i_timeStep / 100.0) *
                    m_physicsSettings->SimulationSpeedFactor());

  /* Empty contact joint group */
  dJointGroupEmpty(m_ContactGroup);

  m_clearDynamicTouched = v_collisionSystem->isDynamicTouched();

  m_bFirstPhysicsUpdate = false;
}

bool PlayerLocalBiker::intersectHeadLevel(Vector2f Cp,
                                          float Cr,
                                          const Vector2f &LastCp,
                                          CollisionSystem *v_collisionSystem) {
  // check the circle
  if (v_collisionSystem->checkCircle(Cp.x, Cp.y, Cr))
    return true;

  // check if the line between the line of 2 head moves.
  if (!m_bFirstPhysicsUpdate) {
    dContact c[100];
    int nNumContacts = v_collisionSystem->collideLine(
      LastCp.x, LastCp.y, Cp.x, Cp.y, c, 100, m_physicsSettings);
    if (nNumContacts > 0) {
      return true;
    }
  }

  return false;
}

int PlayerLocalBiker::intersectBodyLevel(Vector2f Cp,
                                         float Cr,
                                         dContact *pContacts,
                                         CollisionSystem *v_collisionSystem) {
  int nNumContacts = v_collisionSystem->collideCircle(
    Cp.x, Cp.y, Cr, pContacts, 100, m_physicsSettings);
  return nNumContacts;
}

int PlayerLocalBiker::intersectWheelLevel(Vector2f Cp,
                                          float Cr,
                                          dContact *pContacts,
                                          CollisionSystem *v_collisionSystem) {
  int nNumContacts = v_collisionSystem->collideCircle(
    Cp.x, Cp.y, Cr, pContacts, 100, m_physicsSettings);
  if (nNumContacts == 0) {
  } else {
    // detach the wheel if the player is dead and the velocity is too much
    if (isDead() &&
        getBikeLinearVel() > m_physicsSettings->DeadWheelDetachSpeed()) {
      m_wheelDetach = true;
    }
  }
  return nNumContacts;
}

void PlayerLocalBiker::initToPosition(Vector2f i_position,
                                      DriveDir i_direction,
                                      Vector2f i_gravity) {
  /* Clear stuff */
  clearStates();

  m_fNextAttitudeCon = -1000.0f;
  m_fAttitudeCon = 0.0f;

  m_PlayerFootAnchorBodyID = NULL;
  m_PlayerHandAnchorBodyID = NULL;
  m_PlayerTorsoBodyID = NULL;
  m_PlayerUArmBodyID = NULL;
  m_PlayerLArmBodyID = NULL;
  m_PlayerULegBodyID = NULL;
  m_PlayerLLegBodyID = NULL;
  m_PlayerFootAnchorBodyID2 = NULL;
  m_PlayerHandAnchorBodyID2 = NULL;
  m_PlayerTorsoBodyID2 = NULL;
  m_PlayerUArmBodyID2 = NULL;
  m_PlayerLArmBodyID2 = NULL;
  m_PlayerULegBodyID2 = NULL;
  m_PlayerLLegBodyID2 = NULL;

  /* Restart physics */
  uninitPhysics();
  initPhysics(i_gravity);

  resetAutoDisabler();

  /* Calculate bike stuff */
  m_bikeState->reInitializeAnchors();
  Vector2f C(i_position - m_bikeState->Anchors()->GroundPoint());
  prepareBikePhysics(C);

  setBodyDetach(false);

  m_bikeState->Dir = i_direction;

  updateGameState();
}

float PlayerLocalBiker::getBikeLinearVel() {
  Vector2f curpos = (m_bikeState->RearWheelP + m_bikeState->FrontWheelP);
  Vector2f lastpos = (m_PrevRearWheelP + m_PrevFrontWheelP);
  Vector2f delta = curpos - lastpos;
  float speed = (3.6 * 100 * sqrt(delta.x * delta.x + delta.y * delta.y)) /
                PHYS_STEP_SIZE;

  /* protection against invalid values */
  if (speed > 500)
    return 0;

  return speed;
}

void PlayerLocalBiker::updateGameState() {
  m_bikeState->RearWheelP.x = ((dReal *)dBodyGetPosition(m_RearWheelBodyID))[0];
  m_bikeState->RearWheelP.y = ((dReal *)dBodyGetPosition(m_RearWheelBodyID))[1];
  m_bikeState->FrontWheelP.x =
    ((dReal *)dBodyGetPosition(m_FrontWheelBodyID))[0];
  m_bikeState->FrontWheelP.y =
    ((dReal *)dBodyGetPosition(m_FrontWheelBodyID))[1];
  m_bikeState->CenterP.x = ((dReal *)dBodyGetPosition(m_FrameBodyID))[0];
  m_bikeState->CenterP.y = ((dReal *)dBodyGetPosition(m_FrameBodyID))[1];

  m_bikeState->fFrameRot[0] = ((dReal *)dBodyGetRotation(m_FrameBodyID))[0];
  m_bikeState->fFrameRot[1] = ((dReal *)dBodyGetRotation(m_FrameBodyID))[1];
  m_bikeState->fFrameRot[2] = ((dReal *)dBodyGetRotation(m_FrameBodyID))[4];
  m_bikeState->fFrameRot[3] = ((dReal *)dBodyGetRotation(m_FrameBodyID))[5];

  m_bikeState->fFrontWheelRot[0] =
    ((dReal *)dBodyGetRotation(m_FrontWheelBodyID))[0];
  m_bikeState->fFrontWheelRot[1] =
    ((dReal *)dBodyGetRotation(m_FrontWheelBodyID))[1];
  m_bikeState->fFrontWheelRot[2] =
    ((dReal *)dBodyGetRotation(m_FrontWheelBodyID))[4];
  m_bikeState->fFrontWheelRot[3] =
    ((dReal *)dBodyGetRotation(m_FrontWheelBodyID))[5];

  m_bikeState->fRearWheelRot[0] =
    ((dReal *)dBodyGetRotation(m_RearWheelBodyID))[0];
  m_bikeState->fRearWheelRot[1] =
    ((dReal *)dBodyGetRotation(m_RearWheelBodyID))[1];
  m_bikeState->fRearWheelRot[2] =
    ((dReal *)dBodyGetRotation(m_RearWheelBodyID))[4];
  m_bikeState->fRearWheelRot[3] =
    ((dReal *)dBodyGetRotation(m_RearWheelBodyID))[5];

  m_bikeState->SwingAnchorP.x =
    m_bikeState->Anchors()->AR.x * m_bikeState->fFrameRot[0] +
    m_bikeState->Anchors()->AR.y * m_bikeState->fFrameRot[1] +
    m_bikeState->CenterP.x;
  m_bikeState->SwingAnchorP.y =
    m_bikeState->Anchors()->AR.x * m_bikeState->fFrameRot[2] +
    m_bikeState->Anchors()->AR.y * m_bikeState->fFrameRot[3] +
    m_bikeState->CenterP.y;

  m_bikeState->SwingAnchor2P.x =
    m_bikeState->Anchors()->AR2.x * m_bikeState->fFrameRot[0] +
    m_bikeState->Anchors()->AR2.y * m_bikeState->fFrameRot[1] +
    m_bikeState->CenterP.x;
  m_bikeState->SwingAnchor2P.y =
    m_bikeState->Anchors()->AR2.x * m_bikeState->fFrameRot[2] +
    m_bikeState->Anchors()->AR2.y * m_bikeState->fFrameRot[3] +
    m_bikeState->CenterP.y;

  m_bikeState->FrontAnchorP.x =
    m_bikeState->Anchors()->AF.x * m_bikeState->fFrameRot[0] +
    m_bikeState->Anchors()->AF.y * m_bikeState->fFrameRot[1] +
    m_bikeState->CenterP.x;
  m_bikeState->FrontAnchor2P.x =
    m_bikeState->Anchors()->AF2.x * m_bikeState->fFrameRot[0] +
    m_bikeState->Anchors()->AF2.y * m_bikeState->fFrameRot[1] +
    m_bikeState->CenterP.x;

  m_bikeState->FrontAnchorP.y =
    m_bikeState->Anchors()->AF.x * m_bikeState->fFrameRot[2] +
    m_bikeState->Anchors()->AF.y * m_bikeState->fFrameRot[3] +
    m_bikeState->CenterP.y;
  m_bikeState->FrontAnchor2P.y =
    m_bikeState->Anchors()->AF2.x * m_bikeState->fFrameRot[2] +
    m_bikeState->Anchors()->AF2.y * m_bikeState->fFrameRot[3] +
    m_bikeState->CenterP.y;

  /* Calculate desired hand/foot positions */
  m_bikeState->WantedFootP.x =
    m_bikeState->Anchors()->PFp.x * m_bikeState->fFrameRot[0] +
    m_bikeState->Anchors()->PFp.y * m_bikeState->fFrameRot[1] +
    m_bikeState->CenterP.x;
  m_bikeState->WantedFootP.y =
    m_bikeState->Anchors()->PFp.x * m_bikeState->fFrameRot[2] +
    m_bikeState->Anchors()->PFp.y * m_bikeState->fFrameRot[3] +
    m_bikeState->CenterP.y;
  m_bikeState->WantedHandP.x =
    m_bikeState->Anchors()->PHp.x * m_bikeState->fFrameRot[0] +
    m_bikeState->Anchors()->PHp.y * m_bikeState->fFrameRot[1] +
    m_bikeState->CenterP.x;
  m_bikeState->WantedHandP.y =
    m_bikeState->Anchors()->PHp.x * m_bikeState->fFrameRot[2] +
    m_bikeState->Anchors()->PHp.y * m_bikeState->fFrameRot[3] +
    m_bikeState->CenterP.y;

  m_bikeState->WantedFoot2P.x =
    m_bikeState->Anchors()->PFp2.x * m_bikeState->fFrameRot[0] +
    m_bikeState->Anchors()->PFp2.y * m_bikeState->fFrameRot[1] +
    m_bikeState->CenterP.x;
  m_bikeState->WantedFoot2P.y =
    m_bikeState->Anchors()->PFp2.x * m_bikeState->fFrameRot[2] +
    m_bikeState->Anchors()->PFp2.y * m_bikeState->fFrameRot[3] +
    m_bikeState->CenterP.y;
  m_bikeState->WantedHand2P.x =
    m_bikeState->Anchors()->PHp2.x * m_bikeState->fFrameRot[0] +
    m_bikeState->Anchors()->PHp2.y * m_bikeState->fFrameRot[1] +
    m_bikeState->CenterP.x;
  m_bikeState->WantedHand2P.y =
    m_bikeState->Anchors()->PHp2.x * m_bikeState->fFrameRot[2] +
    m_bikeState->Anchors()->PHp2.y * m_bikeState->fFrameRot[3] +
    m_bikeState->CenterP.y;

  dVector3 T;
  dJointGetHingeAnchor(m_HandHingeID, T);
  m_bikeState->HandP.x = T[0];
  m_bikeState->HandP.y = T[1];

  dJointGetHingeAnchor(m_ElbowHingeID, T);
  m_bikeState->ElbowP.x = T[0];
  m_bikeState->ElbowP.y = T[1];

  dJointGetHingeAnchor(m_ShoulderHingeID, T);
  m_bikeState->ShoulderP.x = T[0];
  m_bikeState->ShoulderP.y = T[1];

  dJointGetHingeAnchor(m_LowerBodyHingeID, T);
  m_bikeState->LowerBodyP.x = T[0];
  m_bikeState->LowerBodyP.y = T[1];

  dJointGetHingeAnchor(m_KneeHingeID, T);
  m_bikeState->KneeP.x = T[0];
  m_bikeState->KneeP.y = T[1];

  dJointGetHingeAnchor(m_FootHingeID, T);
  m_bikeState->FootP.x = T[0];
  m_bikeState->FootP.y = T[1];

  dJointGetHingeAnchor(m_HandHingeID2, T);
  m_bikeState->Hand2P.x = T[0];
  m_bikeState->Hand2P.y = T[1];

  dJointGetHingeAnchor(m_ElbowHingeID2, T);
  m_bikeState->Elbow2P.x = T[0];
  m_bikeState->Elbow2P.y = T[1];

  dJointGetHingeAnchor(m_ShoulderHingeID2, T);
  m_bikeState->Shoulder2P.x = T[0];
  m_bikeState->Shoulder2P.y = T[1];

  dJointGetHingeAnchor(m_LowerBodyHingeID2, T);
  m_bikeState->LowerBody2P.x = T[0];
  m_bikeState->LowerBody2P.y = T[1];

  dJointGetHingeAnchor(m_KneeHingeID2, T);
  m_bikeState->Knee2P.x = T[0];
  m_bikeState->Knee2P.y = T[1];

  dJointGetHingeAnchor(m_FootHingeID2, T);
  m_bikeState->Foot2P.x = T[0];
  m_bikeState->Foot2P.y = T[1];

  Vector2f V;
  /* Calculate head position */
  V = (m_bikeState->ShoulderP - m_bikeState->LowerBodyP);
  V.normalize();
  m_bikeState->HeadP =
    m_bikeState->ShoulderP + V * m_bikeState->Parameters()->fNeckLength;

  /* Calculate head position (Alt.) */
  V = (m_bikeState->Shoulder2P - m_bikeState->LowerBody2P);
  V.normalize();
  m_bikeState->Head2P =
    m_bikeState->Shoulder2P + V * m_bikeState->Parameters()->fNeckLength;

  /* Internally we'd like to know the abs. relaxed position of the wheels */
  m_bikeState->RFrontWheelP.x =
    m_bikeState->Anchors()->Fp.x * m_bikeState->fFrameRot[0] +
    m_bikeState->Anchors()->Fp.y * m_bikeState->fFrameRot[1] +
    m_bikeState->CenterP.x;
  m_bikeState->RFrontWheelP.y =
    m_bikeState->Anchors()->Fp.x * m_bikeState->fFrameRot[2] +
    m_bikeState->Anchors()->Fp.y * m_bikeState->fFrameRot[3] +
    m_bikeState->CenterP.y;
  m_bikeState->RRearWheelP.x =
    m_bikeState->Anchors()->Rp.x * m_bikeState->fFrameRot[0] +
    m_bikeState->Anchors()->Rp.y * m_bikeState->fFrameRot[1] +
    m_bikeState->CenterP.x;
  m_bikeState->RRearWheelP.y =
    m_bikeState->Anchors()->Rp.x * m_bikeState->fFrameRot[2] +
    m_bikeState->Anchors()->Rp.y * m_bikeState->fFrameRot[3] +
    m_bikeState->CenterP.y;
}

/*===========================================================================
  Prepare rider
  ===========================================================================*/
static void makeRiderHinge(dJointID &o_id,
                           dWorldID i_world,
                           dBodyID b1,
                           dBodyID b2,
                           float ax,
                           float ay,
                           float fERP,
                           float fCFM) {
  o_id = dJointCreateHinge(i_world, 0);
  dJointAttach(o_id, b1, b2);
  dJointSetHingeAnchor(o_id, ax, ay, 0.0f);
  dJointSetHingeAxis(o_id, 0, 0, 1);
  dJointSetHingeParam(o_id, dParamLoStop, 0);
  dJointSetHingeParam(o_id, dParamHiStop, 0);
  dJointSetHingeParam(o_id, dParamStopERP, fERP);
  dJointSetHingeParam(o_id, dParamStopCFM, fCFM);
}

static void placeRiderBody(dBodyID b, float x, float y, dMass *m) {
  dBodySetPosition(b, x, y, 0.0f);
  dBodySetMass(b, m);
  dBodySetFiniteRotationMode(b, 1);
  dBodySetFiniteRotationAxis(b, 0, 0, 1);
}

void PlayerLocalBiker::prepareRider(Vector2f StartPos) {
  BikeAnchors *A = m_bikeState->Anchors();
  BikeParameters *P = m_bikeState->Parameters();

  /* Allocate bodies */
  m_PlayerTorsoBodyID = dBodyCreate(m_WorldID);
  m_PlayerLLegBodyID = dBodyCreate(m_WorldID);
  m_PlayerULegBodyID = dBodyCreate(m_WorldID);
  m_PlayerLArmBodyID = dBodyCreate(m_WorldID);
  m_PlayerUArmBodyID = dBodyCreate(m_WorldID);
  m_PlayerFootAnchorBodyID = dBodyCreate(m_WorldID);
  m_PlayerHandAnchorBodyID = dBodyCreate(m_WorldID);

  m_PlayerTorsoBodyID2 = dBodyCreate(m_WorldID);
  m_PlayerLLegBodyID2 = dBodyCreate(m_WorldID);
  m_PlayerULegBodyID2 = dBodyCreate(m_WorldID);
  m_PlayerLArmBodyID2 = dBodyCreate(m_WorldID);
  m_PlayerUArmBodyID2 = dBodyCreate(m_WorldID);
  m_PlayerFootAnchorBodyID2 = dBodyCreate(m_WorldID);
  m_PlayerHandAnchorBodyID2 = dBodyCreate(m_WorldID);

  /* Place and define the player bodies (same calls and order as X-Moto:
     position, mass (dMassSetSphereTotal(mass, 0.4) computed once for the
     first rider and reused for the Alt. one), finite rotation) */
  dMassSetSphereTotal(&m_PlayerTorsoMass, P->BPm_torso, 0.4);
  placeRiderBody(m_PlayerTorsoBodyID,
                 StartPos.x + A->PTp.x,
                 StartPos.y + A->PTp.y,
                 &m_PlayerTorsoMass);
  dMassSetSphereTotal(&m_PlayerLLegMass, P->BPm_lleg, 0.4);
  placeRiderBody(m_PlayerLLegBodyID,
                 StartPos.x + A->PLLp.x,
                 StartPos.y + A->PLLp.y,
                 &m_PlayerLLegMass);
  dMassSetSphereTotal(&m_PlayerULegMass, P->BPm_uleg, 0.4);
  placeRiderBody(m_PlayerULegBodyID,
                 StartPos.x + A->PULp.x,
                 StartPos.y + A->PULp.y,
                 &m_PlayerULegMass);
  dMassSetSphereTotal(&m_PlayerLArmMass, P->BPm_larm, 0.4);
  placeRiderBody(m_PlayerLArmBodyID,
                 StartPos.x + A->PLAp.x,
                 StartPos.y + A->PLAp.y,
                 &m_PlayerLArmMass);
  dMassSetSphereTotal(&m_PlayerUArmMass, P->BPm_uarm, 0.4);
  placeRiderBody(m_PlayerUArmBodyID,
                 StartPos.x + A->PUAp.x,
                 StartPos.y + A->PUAp.y,
                 &m_PlayerUArmMass);
  dMassSetSphereTotal(&m_PlayerFootAnchorMass, P->BPm_foot, 0.4);
  placeRiderBody(m_PlayerFootAnchorBodyID,
                 StartPos.x + A->PFp.x,
                 StartPos.y + A->PFp.y,
                 &m_PlayerFootAnchorMass);
  dMassSetSphereTotal(&m_PlayerHandAnchorMass, P->BPm_hand, 0.4);
  placeRiderBody(m_PlayerHandAnchorBodyID,
                 StartPos.x + A->PHp.x,
                 StartPos.y + A->PHp.y,
                 &m_PlayerHandAnchorMass);

  /* Place and define the player bodies (Alt.) */
  placeRiderBody(m_PlayerTorsoBodyID2,
                 StartPos.x + A->PTp2.x,
                 StartPos.y + A->PTp2.y,
                 &m_PlayerTorsoMass);
  placeRiderBody(m_PlayerLLegBodyID2,
                 StartPos.x + A->PLLp2.x,
                 StartPos.y + A->PLLp2.y,
                 &m_PlayerLLegMass);
  placeRiderBody(m_PlayerULegBodyID2,
                 StartPos.x + A->PULp2.x,
                 StartPos.y + A->PULp2.y,
                 &m_PlayerULegMass);
  placeRiderBody(m_PlayerLArmBodyID2,
                 StartPos.x + A->PLAp2.x,
                 StartPos.y + A->PLAp2.y,
                 &m_PlayerLArmMass);
  placeRiderBody(m_PlayerUArmBodyID2,
                 StartPos.x + A->PUAp2.x,
                 StartPos.y + A->PUAp2.y,
                 &m_PlayerUArmMass);
  placeRiderBody(m_PlayerFootAnchorBodyID2,
                 StartPos.x + A->PFp2.x,
                 StartPos.y + A->PFp2.y,
                 &m_PlayerFootAnchorMass);
  placeRiderBody(m_PlayerHandAnchorBodyID2,
                 StartPos.x + A->PHp2.x,
                 StartPos.y + A->PHp2.y,
                 &m_PlayerHandAnchorMass);

  float fERP = P->RErp;
  float fCFM = P->RCfm;

  /* Connect em */
  makeRiderHinge(m_KneeHingeID, m_WorldID, m_PlayerLLegBodyID,
                 m_PlayerULegBodyID, StartPos.x + P->PKVx,
                 StartPos.y + P->PKVy, fERP, fCFM);
  makeRiderHinge(m_LowerBodyHingeID, m_WorldID, m_PlayerULegBodyID,
                 m_PlayerTorsoBodyID, StartPos.x + P->PLVx,
                 StartPos.y + P->PLVy, fERP, fCFM);
  makeRiderHinge(m_ShoulderHingeID, m_WorldID, m_PlayerTorsoBodyID,
                 m_PlayerUArmBodyID, StartPos.x + P->PSVx,
                 StartPos.y + P->PSVy, fERP, fCFM);
  makeRiderHinge(m_ElbowHingeID, m_WorldID, m_PlayerUArmBodyID,
                 m_PlayerLArmBodyID, StartPos.x + P->PEVx,
                 StartPos.y + P->PEVy, fERP, fCFM);
  makeRiderHinge(m_FootHingeID, m_WorldID, m_PlayerFootAnchorBodyID,
                 m_PlayerLLegBodyID, StartPos.x + P->PFVx,
                 StartPos.y + P->PFVy, fERP, fCFM);
  makeRiderHinge(m_HandHingeID, m_WorldID, m_PlayerLArmBodyID,
                 m_PlayerHandAnchorBodyID, StartPos.x + P->PHVx,
                 StartPos.y + P->PHVy, fERP, fCFM);

  /* Connect em (Alt.) */
  makeRiderHinge(m_KneeHingeID2, m_WorldID, m_PlayerLLegBodyID2,
                 m_PlayerULegBodyID2, StartPos.x - P->PKVx,
                 StartPos.y + P->PKVy, fERP, fCFM);
  makeRiderHinge(m_LowerBodyHingeID2, m_WorldID, m_PlayerULegBodyID2,
                 m_PlayerTorsoBodyID2, StartPos.x - P->PLVx,
                 StartPos.y + P->PLVy, fERP, fCFM);
  makeRiderHinge(m_ShoulderHingeID2, m_WorldID, m_PlayerTorsoBodyID2,
                 m_PlayerUArmBodyID2, StartPos.x - P->PSVx,
                 StartPos.y + P->PSVy, fERP, fCFM);
  makeRiderHinge(m_ElbowHingeID2, m_WorldID, m_PlayerUArmBodyID2,
                 m_PlayerLArmBodyID2, StartPos.x - P->PEVx,
                 StartPos.y + P->PEVy, fERP, fCFM);
  makeRiderHinge(m_FootHingeID2, m_WorldID, m_PlayerFootAnchorBodyID2,
                 m_PlayerLLegBodyID2, StartPos.x - P->PFVx,
                 StartPos.y + P->PFVy, fERP, fCFM);
  makeRiderHinge(m_HandHingeID2, m_WorldID, m_PlayerLArmBodyID2,
                 m_PlayerHandAnchorBodyID2, StartPos.x - P->PHVx,
                 StartPos.y + P->PHVy, fERP, fCFM);
}

/*===========================================================================
  Set up bike physics
  ===========================================================================*/
void PlayerLocalBiker::prepareBikePhysics(Vector2f StartPos) {
  /* Create bodies */
  m_FrontWheelBodyID = dBodyCreate(m_WorldID);
  m_RearWheelBodyID = dBodyCreate(m_WorldID);
  m_FrameBodyID = dBodyCreate(m_WorldID);

  /* Place and define the rear wheel */
  dBodySetPosition(m_RearWheelBodyID,
                   StartPos.x + m_bikeState->Anchors()->Rp.x,
                   StartPos.y + m_bikeState->Anchors()->Rp.y,
                   0.0f);
  dMassSetSphereTotal(&m_RearWheelMass,
                      m_bikeState->Parameters()->Wm,
                      m_bikeState->Parameters()->WheelRadius());
  dBodySetMass(m_RearWheelBodyID, &m_RearWheelMass);
  dBodySetFiniteRotationMode(m_RearWheelBodyID, 1);
  dBodySetFiniteRotationAxis(m_RearWheelBodyID, 0, 0, 1);

  /* Place and define the front wheel */
  dBodySetPosition(m_FrontWheelBodyID,
                   StartPos.x + m_bikeState->Anchors()->Fp.x,
                   StartPos.y + m_bikeState->Anchors()->Fp.y,
                   0.0f);
  dMassSetSphereTotal(&m_FrontWheelMass,
                      m_bikeState->Parameters()->Wm,
                      m_bikeState->Parameters()->WheelRadius());
  dBodySetMass(m_FrontWheelBodyID, &m_FrontWheelMass);
  dBodySetFiniteRotationMode(m_FrontWheelBodyID, 1);
  dBodySetFiniteRotationAxis(m_FrontWheelBodyID, 0, 0, 1);

  /* Place and define the frame */
  dBodySetPosition(m_FrameBodyID, StartPos.x, StartPos.y, 0.0f);
  dMassSetBoxTotal(&m_FrameMass,
                   m_bikeState->Parameters()->Fm,
                   m_bikeState->Parameters()->IL,
                   m_bikeState->Parameters()->IH,
                   m_physicsSettings->DepthFactor());
  dBodySetMass(m_FrameBodyID, &m_FrameMass);
  dBodySetFiniteRotationMode(m_FrameBodyID, 1);
  dBodySetFiniteRotationAxis(m_FrameBodyID, 0, 0, 1);

  /* Prepare rider */
  prepareRider(StartPos);
}

void PlayerLocalBiker::setBodyDetach(bool state) {
  /* Biker::setBodyDetach */
  resetAutoDisabler();
  m_bodyDetach = state;

  if (m_bodyDetach) {
    // angle
    dJointSetHingeParam(m_KneeHingeID, dParamLoStop, 0.0);
    dJointSetHingeParam(m_KneeHingeID, dParamHiStop, 3.14159 / 2.0);
    dJointSetHingeParam(m_KneeHingeID2, dParamLoStop, 3.14159 / 2.0 * -1.0);
    dJointSetHingeParam(m_KneeHingeID2, dParamHiStop, 0.0 * -1.0);
    dJointSetHingeParam(m_KneeHingeID, dParamStopCFM, 0.2);
    dJointSetHingeParam(m_KneeHingeID2, dParamStopCFM, 0.2);

    dJointSetHingeParam(m_LowerBodyHingeID, dParamLoStop, -1.4);
    dJointSetHingeParam(m_LowerBodyHingeID, dParamHiStop, -1.2);
    dJointSetHingeParam(m_LowerBodyHingeID2, dParamLoStop, -1.2 * -1.0);
    dJointSetHingeParam(m_LowerBodyHingeID2, dParamHiStop, -1.4 * -1.0);
    dJointSetHingeParam(m_LowerBodyHingeID, dParamStopCFM, 0.2);
    dJointSetHingeParam(m_LowerBodyHingeID2, dParamStopCFM, 0.2);

    dJointSetHingeParam(m_ShoulderHingeID, dParamLoStop, -1.9);
    dJointSetHingeParam(m_ShoulderHingeID, dParamHiStop, 0.8);
    dJointSetHingeParam(m_ShoulderHingeID2, dParamLoStop, 0.8 * -1.0);
    dJointSetHingeParam(m_ShoulderHingeID2, dParamHiStop, -1.9 * -1.0);
    dJointSetHingeParam(m_ShoulderHingeID, dParamStopCFM, 0.2);
    dJointSetHingeParam(m_ShoulderHingeID2, dParamStopCFM, 0.2);

    dJointSetHingeParam(m_ElbowHingeID, dParamLoStop, -1.5);
    dJointSetHingeParam(m_ElbowHingeID, dParamHiStop, 1.0);
    dJointSetHingeParam(m_ElbowHingeID2, dParamLoStop, 1.0 * -1.0);
    dJointSetHingeParam(m_ElbowHingeID2, dParamHiStop, -1.5 * -1.0);
    dJointSetHingeParam(m_ElbowHingeID, dParamStopCFM, 0.2);
    dJointSetHingeParam(m_ElbowHingeID2, dParamStopCFM, 0.2);
  }
}

/*===========================================================================
  Scenario driver
  ===========================================================================*/
struct InputLine {
  int step;
  float drive, brake, pull;
  int changedir;
};

static void die(const char *msg, int line) {
  fprintf(stderr, "scenario error line %d: %s\n", line, msg);
  exit(1);
}

static void printBody(dBodyID b) {
  const dReal *p = dBodyGetPosition(b);
  const dReal *R = dBodyGetRotation(b);
  const dReal *v = dBodyGetLinearVel(b);
  const dReal *w = dBodyGetAngularVel(b);
  printf(" %.17g %.17g %.17g %.17g %.17g %.17g",
         p[0], p[1], atan2(R[4], R[0]), v[0], v[1], w[2]);
}

static void printPoint(const Vector2f &P) {
  printf(" %.17g %.17g", (double)P.x, (double)P.y);
}

int main(int argc, char **argv) {
  if (argc != 2) {
    fprintf(stderr, "usage: %s scenario.txt\n", argv[0]);
    return 1;
  }
  FILE *f = fopen(argv[1], "r");
  if (f == NULL) {
    perror(argv[1]);
    return 1;
  }

  bool hasBounds = false;
  float bminx = 0, bminy = 0, bmaxx = 0, bmaxy = 0;
  float startx = 0, starty = 0;
  DriveDir dir = DD_RIGHT;
  float gx = 0, gy = 0;
  bool hasGravity = false;
  int steps = 0;
  struct LineDef {
    float x1, y1, x2, y2, grip;
  };
  std::vector<LineDef> lines;
  std::vector<InputLine> inputs;

  char buf[1024];
  int lineno = 0;
  while (fgets(buf, sizeof(buf), f) != NULL) {
    lineno++;
    char *hash = strchr(buf, '#');
    if (hash != NULL)
      *hash = '\0';
    char cmd[64];
    if (sscanf(buf, "%63s", cmd) != 1)
      continue;
    const char *rest = buf + (strstr(buf, cmd) - buf) + strlen(cmd);
    std::string c = cmd;
    if (c == "bounds") {
      if (sscanf(rest, "%f %f %f %f", &bminx, &bminy, &bmaxx, &bmaxy) != 4)
        die("bounds minx miny maxx maxy", lineno);
      hasBounds = true;
    } else if (c == "start") {
      if (sscanf(rest, "%f %f", &startx, &starty) != 2)
        die("start x y", lineno);
    } else if (c == "dir") {
      char d[32];
      if (sscanf(rest, "%31s", d) != 1)
        die("dir right|left", lineno);
      if (strcmp(d, "right") == 0)
        dir = DD_RIGHT;
      else if (strcmp(d, "left") == 0)
        dir = DD_LEFT;
      else
        die("dir right|left", lineno);
    } else if (c == "gravity") {
      if (sscanf(rest, "%f %f", &gx, &gy) != 2)
        die("gravity gx gy", lineno);
      hasGravity = true;
    } else if (c == "steps") {
      if (sscanf(rest, "%d", &steps) != 1)
        die("steps N", lineno);
    } else if (c == "line") {
      LineDef l;
      if (sscanf(rest, "%f %f %f %f %f", &l.x1, &l.y1, &l.x2, &l.y2,
                 &l.grip) != 5)
        die("line x1 y1 x2 y2 grip", lineno);
      lines.push_back(l);
    } else if (c == "input") {
      InputLine in;
      if (sscanf(rest, "%d %f %f %f %d", &in.step, &in.drive, &in.brake,
                 &in.pull, &in.changedir) != 5)
        die("input step drive brake pull changedir", lineno);
      if (!inputs.empty() && in.step <= inputs.back().step)
        die("input steps must increase", lineno);
      inputs.push_back(in);
    } else {
      die("unknown directive", lineno);
    }
  }
  fclose(f);
  if (!hasBounds)
    die("missing bounds", 0);

  dInitODE();
  /* X-Moto never calls dRandSetSeed: the seed starts at 0 when the program
     starts and is never reset. REF_SEED (env) is only for sensitivity tests. */
  const char *seedEnv = getenv("REF_SEED");
  dRandSetSeed(seedEnv != NULL ? strtoul(seedEnv, NULL, 10) : 0);

  PhysicsSettings settings;
  Scene scene;
  if (hasGravity) {
    scene.m_PhysGravity = Vector2f(gx, gy);
  } else {
    scene.m_PhysGravity.x = 0;
    scene.m_PhysGravity.y = -(settings.WorldGravity());
  }

  /* Scene::prePlayLevel: setDims, then the blocks' lines (Block::loadToPlay
     -> defineLine) */
  scene.m_Collision.setDims(bminx, bminy, bmaxx, bmaxy);
  for (unsigned int i = 0; i < lines.size(); i++) {
    scene.m_Collision.defineLine(
      lines[i].x1, lines[i].y1, lines[i].x2, lines[i].y2, lines[i].grip);
  }

  PlayerLocalBiker *biker = new PlayerLocalBiker(
    &settings, Vector2f(startx, starty), dir, scene.m_PhysGravity, &scene);
  scene.m_player = biker;

  printf("# step dead dir changeDirPer");
  const char *bodies[] = { "frame",  "rearWheel",   "frontWheel",
                           "torso",  "lleg",        "uleg",
                           "larm",   "uarm",        "footAnchor",
                           "handAnchor", "torso2",  "lleg2",
                           "uleg2",  "larm2",       "uarm2",
                           "footAnchor2", "handAnchor2" };
  for (unsigned int i = 0; i < sizeof(bodies) / sizeof(bodies[0]); i++) {
    printf(" %s.x %s.y %s.a %s.vx %s.vy %s.w", bodies[i], bodies[i], bodies[i],
           bodies[i], bodies[i], bodies[i]);
  }
  const char *points[] = { "FootP",       "KneeP",       "LowerBodyP",
                           "ShoulderP",   "ElbowP",      "HandP",
                           "HeadP",       "Foot2P",      "Knee2P",
                           "LowerBody2P", "Shoulder2P",  "Elbow2P",
                           "Hand2P",      "Head2P" };
  for (unsigned int i = 0; i < sizeof(points) / sizeof(points[0]); i++) {
    printf(" %s.x %s.y", points[i], points[i]);
  }
  printf(" frontContacts rearContacts wheelDetach attitudeCon\n");

  unsigned int nextInput = 0;
  InputLine cur = { 0, 0, 0, 0, 0 };
  for (int step = 1; step <= steps; step++) {
    bool changeDirNow = false;
    if (nextInput < inputs.size() && inputs[nextInput].step == step) {
      cur = inputs[nextInput];
      changeDirNow = cur.changedir != 0;
      nextInput++;
    }
    /* StatePlaying input handling (before the physics of the frame) */
    if (step >= 1 && (nextInput > 0)) {
      BikeControllerPlayer *c = biker->getControler();
      c->setThrottle(cur.drive);
      c->setBreak(cur.brake);
      c->setPull(cur.pull);
      if (changeDirNow)
        c->setChangeDir(true);
    }

    scene.updateLevel(PHYS_STEP_SIZE);

    BikeState *s = biker->m_bikeState;
    printf("%d %d %d %.17g", step, biker->isDead() ? 1 : 0,
           s->Dir == DD_RIGHT ? 1 : -1, (double)biker->m_changeDirPer);
    printBody(biker->m_FrameBodyID);
    printBody(biker->m_RearWheelBodyID);
    printBody(biker->m_FrontWheelBodyID);
    printBody(biker->m_PlayerTorsoBodyID);
    printBody(biker->m_PlayerLLegBodyID);
    printBody(biker->m_PlayerULegBodyID);
    printBody(biker->m_PlayerLArmBodyID);
    printBody(biker->m_PlayerUArmBodyID);
    printBody(biker->m_PlayerFootAnchorBodyID);
    printBody(biker->m_PlayerHandAnchorBodyID);
    printBody(biker->m_PlayerTorsoBodyID2);
    printBody(biker->m_PlayerLLegBodyID2);
    printBody(biker->m_PlayerULegBodyID2);
    printBody(biker->m_PlayerLArmBodyID2);
    printBody(biker->m_PlayerUArmBodyID2);
    printBody(biker->m_PlayerFootAnchorBodyID2);
    printBody(biker->m_PlayerHandAnchorBodyID2);
    printPoint(s->FootP);
    printPoint(s->KneeP);
    printPoint(s->LowerBodyP);
    printPoint(s->ShoulderP);
    printPoint(s->ElbowP);
    printPoint(s->HandP);
    printPoint(s->HeadP);
    printPoint(s->Foot2P);
    printPoint(s->Knee2P);
    printPoint(s->LowerBody2P);
    printPoint(s->Shoulder2P);
    printPoint(s->Elbow2P);
    printPoint(s->Hand2P);
    printPoint(s->Head2P);
    printf(" %d %d %d %.17g\n", biker->m_lastFrontContacts,
           biker->m_lastRearContacts, biker->m_wheelDetach ? 1 : 0,
           (double)biker->m_fAttitudeCon);
  }

  return 0;
}
