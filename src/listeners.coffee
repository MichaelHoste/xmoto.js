# Events of the game that go beyond the bike: sounds, end of the level
class Listeners

  VIBRATION_CRASH = [90, 40, 160] # (ms: a phone, the rider crashed: a jolt, then a longer shake)

  constructor: (level) ->
    @level  = level
    @assets = level.assets

  # The player reached the end of the level: the run is kept if it's the best
  # one, and the panel of the end shows it (FinishPanel: try again, the next
  # level...). The level doesn't start again by itself (X-Moto's StateFinished)
  trigger_ends: (moto) ->
    return if moto.ghost

    @level.sounds.play_theme_sound('EndOfLevel', moto.sound_options())
    @level.recorder.finish(true)
    previous_best = @level.personal_best
    @level.save_personal_best(@level.recorder)
    @level.finish_panel.finish(@level.recorder, previous_best)

  # The rider of the player died
  # (louder with the speed, like Biker::setDead)
  kill_moto: (moto) ->
    options         = moto.sound_options()
    options.volume *= Math.min(1.0, moto.physics.linear_velocity() / 80.0 + 0.2)
    @level.sounds.play_theme_sound('Headcrash', options)

    # the player (not a watched replay): how to go on (StateDeadJust)
    options = @level.options
    return if options.check_replay
    @level.scene.show_dead_message() if moto == @level.moto && options.playable

    # the bike played or watched: a phone vibrates (a strawberry: a small one,
    # GameScene#destroy_entity)
    @level.touch_controls?.vibrate(VIBRATION_CRASH) if moto == @level.scene.player()
