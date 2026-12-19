# The bar at the bottom of the game (hidden after a while without moving the
# mouse), the same for a level played and a watched replay.
#
# Played: restart (like Enter), the sound and the fullscreen. In the middle,
# "Race" and a chip for the ghost of the best run of the player ("Your best")
# and for the one of the world record ("WR"), when they exist: a click on
# its name shows or hides the ghost (Ghosts#toggle, kept by the browser), its
# ▶ watches that run (options.watch_replay).
#
# Watched, the replay has a player like a video: a click on the game plays or
# pauses it (a big icon fades in the middle), the timeline (a click or a drag
# moves in time), play/pause, the time, the speed (×0.5 to ×3), the sound and
# the fullscreen. Space plays or pauses, ← and → move by 5 seconds. In the
# middle of the bar, "Replay WR" (the label of the replay, or its player)
# blinks slowly, with a × that leaves the replay: the level is played
# (options.exit_replay).
#
# Moving in time: the level is played again without drawing nor sound, from
# the start (back in time) or from now (forward). Watched, the level only
# applies the events recorded in the replay: it is the same at each time.
class ReplayPlayer

  SPEEDS    = [0.5, 1, 2, 3]
  JUMP      = 500  # hundredths (← and →)
  IDLE_TIME = 5000 # ms without moving the mouse (or a tap): the bar is hidden

  ICONS =
    play:       '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M8 5.5v13l10.5-6.5z" fill="currentColor"/></svg>'
    pause:      '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M7 5h3.5v14H7zM13.5 5H17v14h-3.5z" fill="currentColor"/></svg>'
    replay:     '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 12a8 8 0 1 0 2.4-5.7"/><path d="M4 4v4.5h4.5"/></svg>'
    fullscreen: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M8 3H5a2 2 0 0 0-2 2v3"/><path d="M21 8V5a2 2 0 0 0-2-2h-3"/><path d="M3 16v3a2 2 0 0 0 2 2h3"/><path d="M16 21h3a2 2 0 0 0 2-2v-3"/></svg>'
    restart:    '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 12a8 8 0 1 0 2.4-5.7"/><path d="M4 4v4.5h4.5"/></svg>'
    sound:      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 9.5h3.5L12 5.5v13l-4.5-4H4z" fill="currentColor"/><path d="M15.5 9a4.5 4.5 0 0 1 0 6"/><path d="M18.3 6.3a8.2 8.2 0 0 1 0 11.4"/></svg>'
    muted:      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 9.5h3.5L12 5.5v13l-4.5-4H4z" fill="currentColor"/><path d="M16 9.5l5 5"/><path d="M21 9.5l-5 5"/></svg>'
    watch:      '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M8 5.5v13l10.5-6.5z" fill="currentColor"/></svg>'
    close:      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" aria-hidden="true"><path d="M7 7l10 10M17 7L7 17"/></svg>'
    exit:       '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M8 3v3a2 2 0 0 1-2 2H3"/><path d="M21 8h-3a2 2 0 0 1-2-2V3"/><path d="M3 16h3a2 2 0 0 1 2 2v3"/><path d="M16 21v-3a2 2 0 0 1 2-2h3"/></svg>'

  constructor: (level) ->
    @level = level

  # A watched replay (not a level played)
  active: ->
    !@level.options.playable && !!@level.ghosts.player?.official

  init: ->
    @container = $(@level.options.container)
    @container.find('.rp-player').remove() # (the bar of the previous level)
    @watching  = @active()
    @container.toggleClass('rp-active', @watching)

    if @watching
      replay    = @level.ghosts.player.replay
      states    = replay.states
      @duration = if replay.finished then replay.finish_time else states[states.length - 1].game_time
      @ended    = false
      @pending  = null # time asked by the timeline (moved at the next frame)

    @build()
    @bind()
    @show_bar()

  destroy: ->
    @element?.remove()
    @element = null
    document.removeEventListener('keydown', @keys) if @keys
    clearTimeout(@idle_timer)

  build: ->
    if @watching then @build_replay() else @build_game()
    @container.append(@element)
    @element.find('.rp-fullscreen').html(if document.fullscreenElement then ICONS.exit else ICONS.fullscreen)
    @show_sound()

  # A level played: restart, the sound and the fullscreen
  build_game: ->
    @element = $("""
      <div class="rp-player rp-game">
        <div class="rp-bar">
          <div class="rp-controls">
            <button class="rp-button rp-restart" type="button" title="Restart (enter)"></button>
            <div class="rp-center">
              <span class="rp-mode">Race</span>
              <span class="rp-ghosts"></span>
            </div>
            <span class="rp-spacer"></span>
            <button class="rp-button rp-sound" type="button"></button>
            <button class="rp-button rp-fullscreen" type="button" title="Fullscreen (f)"></button>
          </div>
        </div>
      </div>
    """)
    @element.find('.rp-restart').html(ICONS.restart)

  build_replay: ->
    speeds = ("<button class=\"rp-speed-option\" type=\"button\" data-speed=\"#{speed}\">#{ReplayPlayer.speed_label(speed)}</button>" for speed in SPEEDS by -1).join('')
    @element = $("""
      <div class="rp-player">
        <div class="rp-screen"></div>
        <div class="rp-feedback"></div>
        <div class="rp-bar">
          <div class="rp-timeline">
            <div class="rp-track"><div class="rp-hover"></div><div class="rp-progress"></div></div>
            <div class="rp-handle"></div>
            <div class="rp-tooltip"></div>
          </div>
          <div class="rp-controls">
            <button class="rp-button rp-play" type="button"></button>
            <span class="rp-time"></span>
            <div class="rp-center">
              <span class="rp-mode">Replay</span>
              <span class="rp-ghosts"></span>
            </div>
            <span class="rp-spacer"></span>
            <div class="rp-speed">
              <button class="rp-button rp-speed-button" type="button" title="Speed"></button>
              <div class="rp-speed-menu">#{speeds}</div>
            </div>
            <button class="rp-button rp-sound" type="button"></button>
            <button class="rp-button rp-fullscreen" type="button" title="Fullscreen (f)"></button>
          </div>
        </div>
      </div>
    """)

    @feedback = @element.find('.rp-feedback')
    @progress = @element.find('.rp-progress')
    @handle   = @element.find('.rp-handle')
    @hover    = @element.find('.rp-hover')
    @tooltip  = @element.find('.rp-tooltip')
    @time     = @element.find('.rp-time')
    @show_speed()

    # the chip of the replay, like those of the ghosts of a level played: its
    # name, and × (instead of ▶) to leave it
    ghost = @level.ghosts.player
    label = ghost.label || ghost.replay.player
    chip  = $('<span class="rp-ghost"></span>')
    chip.append($('<span class="rp-ghost-name"></span>').text(label)) if label
    if @level.options.exit_replay
      chip.append($('<button class="rp-ghost-action rp-exit" type="button" title="Exit the replay"></button>').html(ICONS.close))
    @element.find('.rp-ghosts').append(chip) if chip.children().length
    @element.find('.rp-center').toggleClass('rp-alone', !chip.children().length)

  bind: ->
    element = @element

    element.find('.rp-sound').on('click', (event) =>
      Sounds.set_muted(!Sounds.muted)
      @show_sound()
      event.currentTarget.blur()
    )
    element.find('.rp-fullscreen').on('click', (event) =>
      @level.toggle_fullscreen()
      event.currentTarget.blur()
    )
    $(document).off('fullscreenchange.rp').on('fullscreenchange.rp', =>
      @element?.find('.rp-fullscreen').html(if document.fullscreenElement then ICONS.exit else ICONS.fullscreen)
    )

    # the bar is hidden after a while without moving the mouse (the game
    # played, the replay playing; the container: the level at its top right
    # too, index.html)
    @container.off('.rp-idle').on('mousemove.rp-idle', => @show_bar())
                              .on('mouseleave.rp-idle', => @hide_bar_later(0))

    if @watching then @bind_replay() else @bind_game()

  bind_game: ->
    @element.find('.rp-restart').on('click', (event) =>
      @level.need_to_restart = true
      event.currentTarget.blur() # (Space flips the bike: it would press the button)
    )
    @element.on('click', '.rp-ghost-toggle', (event) =>
      @level.ghosts.toggle($(event.currentTarget).closest('.rp-ghost').data('kind'))
      event.currentTarget.blur()
      @show_ghosts()
    )
    @element.on('click', '.rp-ghost-watch', (event) =>
      @level.options.watch_replay?($(event.currentTarget).closest('.rp-ghost').data('kind'))
    )
    @show_ghosts()

  # The chips of the ghosts (in the middle of the bar of a level played),
  # built again when they change (ex. a first finished run: "Your best")
  GHOSTS =
    record:   { name: 'WR',        title: 'the world record' }
    personal: { name: 'Your best', title: 'your best run' }

  show_ghosts: ->
    ghosts = @level.ghosts
    kinds  = []
    kinds.push('personal') if ghosts.replays.personal
    kinds.push('record')   if @level.options.world_record?.replay
    key = ("#{kind}:#{Ghosts.enabled[kind]}" for kind in kinds).join(' ')
    return if key == @ghosts_key
    @ghosts_key = key

    chips = for kind in kinds
      on_   = Ghosts.enabled[kind]
      chip  = $('<span class="rp-ghost"></span>').attr('data-kind', kind).toggleClass('rp-off', !on_)
      chip.append($('<button class="rp-ghost-name rp-ghost-toggle" type="button"></button>').text(GHOSTS[kind].name)
                    .attr('title', "#{if on_ then 'Hide' else 'Show'} the ghost of #{GHOSTS[kind].title}")
                    .attr('aria-pressed', String(on_)))
      chip.append($('<button class="rp-ghost-action rp-ghost-watch" type="button"></button>').html(ICONS.watch)
                    .attr('title', "Watch #{GHOSTS[kind].title}"))
      chip
    @element.find('.rp-ghosts').empty().append(chips)
    @element.find('.rp-center').toggleClass('rp-alone', !chips.length) # (no chip: the word centered)

  bind_replay: ->
    element  = @element
    timeline = element.find('.rp-timeline')

    # a click on the game: play or pause, the bar shown (a double click: the
    # fullscreen). Paused, the bar stays; playing, it's hidden after a while,
    # or on a phone by a tap on it beside its buttons
    element.find('.rp-screen').on('click', => @toggle(true))
    element.find('.rp-bar').on('click', (event) =>
      return if !@level.options.mobile || @level.paused
      @hide_bar() if $(event.target).is('.rp-bar, .rp-controls, .rp-time, .rp-spacer')
    )
    element.find('.rp-play').on('click', (event) => @toggle(false); event.currentTarget.blur())
    element.find('.rp-exit').on('click', => @level.options.exit_replay?())

    # the timeline: a click or a drag moves in time, the time under the cursor.
    # Held, the replay waits at the time of the cursor (no sound: the engine
    # fades out, no sound of the events between 2 moves), then goes on (or
    # stays paused) where it's released
    # (jQuery 1.10 doesn't copy clientX in the pointer events: the event of the browser)
    time_at = (event) =>
      [x, length] = ReplayPlayer.along(event.originalEvent || event, timeline[0])
      Math.max(0, Math.min(1, x / length)) * @duration
    timeline.on('pointerdown', (event) =>
      event.preventDefault()
      try timeline[0].setPointerCapture((event.originalEvent || event).pointerId) # (the drag follows the finger out of the bar)
      @was_paused   = @level.paused if !@dragging
      @dragging     = true
      @level.paused = true
      element.addClass('rp-dragging')
      @pending  = time_at(event)
      @show_progress(@pending)
    )
    timeline.on('pointermove', (event) =>
      time = time_at(event)
      @show_tooltip(time, event.originalEvent || event)
      if @dragging
        @pending = time
        @show_progress(time)
    )
    timeline.on('pointerup pointercancel', (event) =>
      return if !@dragging
      @dragging     = false
      @level.paused = @was_paused || @ended # (released at the end: it stays there)
      element.removeClass('rp-dragging')
    )
    timeline.on('pointerleave', => @tooltip.removeClass('rp-shown'); @hover.css('width', 0))

    # the speed
    menu = element.find('.rp-speed-menu')
    element.find('.rp-speed-button').on('click', (event) =>
      menu.toggleClass('rp-open')
      event.currentTarget.blur()
    )
    element.find('.rp-speed-option').on('click', (event) =>
      @level.speed = parseFloat($(event.currentTarget).data('speed'))
      menu.removeClass('rp-open')
      @show_speed()
    )

    # the keys (not when the list of levels or a field has them)
    @keys = (event) =>
      return if event.target.closest?('input, textarea, select') || event.metaKey || event.ctrlKey || event.altKey
      switch event.key
        when ' '          then @toggle(true)
        when 'ArrowLeft'  then @seek(@level.scene.time - JUMP)
        when 'ArrowRight' then @seek(@level.scene.time + JUMP)
        else return
      event.preventDefault()
      @show_bar()
    document.addEventListener('keydown', @keys)

  # Every frame (Level#update): the time asked by the timeline, the end of the
  # replay, the bar
  update: ->
    return if !@element
    return @show_ghosts() if !@watching

    if @pending?
      @seek(@pending)
      @pending = null

    scene = @level.scene
    if @ended && scene.time < @duration # (Enter: the replay again)
      @ended        = false
      @level.paused = false
    if !@ended && scene.time >= @duration
      @ended         = true
      @level.paused  = true
      @show_bar()

    @element.removeClass('rp-idle') if @level.paused # (paused: the bar stays)
    @show_progress(Math.min(scene.time, @duration)) if !@dragging
    # (the icon only replaced when it changes: replaced under the cursor between
    # the press and the release, the click is lost)
    paused = if @dragging then @was_paused else @level.paused # (held: the button doesn't change)
    state  = if @ended then 'replay' else if paused then 'play' else 'pause'
    if state != @button_state
      @button_state = state
      @element.find('.rp-play').html(ICONS[state])
                              .attr('title', { replay: 'Watch again', play: 'Play (space)', pause: 'Pause (space)' }[state])

  # Play or pause (at the end: watch again), with the big icon in the middle
  toggle: (feedback) ->
    if @ended
      @seek(0)
      @level.paused = false
    else
      @level.paused = !@level.paused
    @element.find('.rp-speed-menu').removeClass('rp-open')
    @show_feedback(if @level.paused then ICONS.pause else ICONS.play) if feedback
    @show_bar()

  # Moves in time (hundredths): the level is played without drawing nor sound,
  # from the start if it goes back
  seek: (time) ->
    level = @level
    return if !isFinite(time)
    time  = Math.round(Math.max(0, Math.min(@duration, time)))
    level.silent = true
    if time < level.scene.time
      level.rewind()
      level.physics.init()
    guard = 0
    level.physics.step() while level.scene.time < time && guard++ < 1000000
    level.ghosts.player.apply_moving_blocks(level.scene.time) # (skipped while silent)
    level.physics.last_step_ms = level.time
    level.physics.alpha        = 1
    level.camera.snap          = true
    level.sounds.engine.snap   = true # (the engine at the speed of the new time at once, not a glide to it)
    level.silent = false
    @ended = false if level.scene.time < @duration

  show_progress: (time) ->
    ratio = if @duration > 0 then time / @duration else 0
    @progress.css('width', "#{ratio * 100}%")
    @handle.css('left', "#{ratio * 100}%")
    @time.text("#{ReplayPlayer.format(time)} / #{ReplayPlayer.format(@duration)}")

  show_tooltip: (time, event) ->
    [x, length] = ReplayPlayer.along(event, @element.find('.rp-timeline')[0])
    @hover.css('width', "#{Math.max(0, Math.min(length, x))}px")
    @tooltip.text(ReplayPlayer.format(time)).addClass('rp-shown')
    half  = @tooltip.outerWidth() / 2
    @tooltip.css('left', "#{Math.max(half, Math.min(length - half, x))}px")

  show_feedback: (icon) ->
    @feedback.html(icon).removeClass('rp-show')
    @feedback[0].offsetWidth # (the animation again)
    @feedback.addClass('rp-show')

  show_speed: ->
    speed = @level.speed
    @element.find('.rp-speed-button').text(ReplayPlayer.speed_label(speed))
    @element.find('.rp-speed-option').each(->
      $(this).toggleClass('rp-current', parseFloat($(this).data('speed')) == speed)
    )

  show_sound: ->
    @element.find('.rp-sound').html(if Sounds.muted then ICONS.muted else ICONS.sound)
                              .attr('title', if Sounds.muted then 'Sound off' else 'Sound on')
                              .toggleClass('rp-off', Sounds.muted)

  show_bar: ->
    @element?.removeClass('rp-idle')
    @hide_bar_later(IDLE_TIME)

  # A tap on the bar on a phone: it goes at once
  hide_bar: ->
    clearTimeout(@idle_timer)
    @element.find('.rp-speed-menu').removeClass('rp-open')
    @element.addClass('rp-idle')

  hide_bar_later: (delay) ->
    clearTimeout(@idle_timer)
    @idle_timer = setTimeout(=>
      return if !@element || (@watching && @level.paused) || @dragging || @element.find('.rp-speed-menu').hasClass('rp-open')
      return if delay > 0 && @element.find('.rp-bar:hover').length
      @element.addClass('rp-idle')
    , delay)

  # The position of a point of the screen along an element, and its length
  # (a phone held upright: the game is turned a quarter clockwise, mobile.js)
  @along: (event, element) ->
    rect = element.getBoundingClientRect()
    if window.XMotoMobile?.turned
      [event.clientY - rect.top, rect.height]
    else
      [event.clientX - rect.left, rect.width]

  # "1:05.10": minutes, seconds and hundredths
  @format: (time) ->
    time    = Math.max(0, Math.round(time))
    minutes = Math.floor(time / 6000)
    seconds = Math.floor(time / 100) % 60
    cents   = time % 100
    "#{minutes}:#{String(seconds).padStart(2, '0')}.#{String(cents).padStart(2, '0')}"

  @speed_label: (speed) ->
    "×#{speed}"
