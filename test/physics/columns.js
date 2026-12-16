// Columns kept in the reference files (test/physics/reference/*.txt), every
// STEP_INTERVAL steps, from the output of reference_simulator/ref_sim.
module.exports = {
  STEP_INTERVAL: 10,
  COLUMNS: [
    'step', 'dead', 'dir',
    'frame.x', 'frame.y', 'frame.a', 'frame.vx', 'frame.vy', 'frame.w',
    'rearWheel.x', 'rearWheel.y', 'rearWheel.w',
    'frontWheel.x', 'frontWheel.y', 'frontWheel.w',
    'HeadP.x', 'HeadP.y', 'Head2P.x', 'Head2P.y'
  ]
};
