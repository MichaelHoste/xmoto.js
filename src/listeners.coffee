# Events of the game that go beyond the bike: sounds, end of the level
class Listeners

  constructor: (level) ->
    @level  = level
    @assets = level.assets

  # The player reached the end of the level
  trigger_ends_and_restart: (moto) ->
    return if moto.ghost

    @level.sounds.play_theme_sound('EndOfLevel', moto.sound_options())
    @level.replay.success  = true
    @level.need_to_restart = true if !@level.options.check_replay # (the replay check stops at the end)

  # The rider of the player died
  # (louder with the speed, like Biker::setDead)
  kill_moto: (moto) ->
    options         = moto.sound_options()
    options.volume *= Math.min(1.0, moto.physics.linear_velocity() / 80.0 + 0.2)
    @level.sounds.play_theme_sound('Headcrash', options)
