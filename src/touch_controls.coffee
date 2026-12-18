# The touch controls of a level played on a phone or a tablet
# (options.mobile, see mobile.js), like the mobile games of the kind
# (Trials, Bike Baron, Hill Climb Racing):
#
# - invisible zones at the bottom, bigger than their icons: under the left
#   thumb lean back (outside) and lean forward (inside), under the right thumb
#   brake (inside) and throttle (outside). Several fingers at once, and a
#   finger can slide from one zone to the next (the zone under it counts);
# - the icons show the action: a small bike leaning back or forward under a
#   short arrow, the pedals of the throttle (green when pressed) and of the
#   brake (red); a glow and a short vibration when pressed, they fade after a
#   while without a touch (the zones stay);
# - the change of direction: a double tap in the middle of the screen, where
#   no zone is (a quick tap again on the throttle doesn't turn the bike), a
#   "⇄" shows where;
# - buttons: restart alone in the top right corner, the list of levels next to
#   it (with the name of the level), the rest under a gear under the time
#   (sound, tilt, fullscreen);
# - the tilt: turning the phone like a steering wheel leans the bike, with
#   the angle (an analog lean like the axis of a joystick in X-Moto:
#   Input#tilt, setPull with its value). Off at first, kept by the browser.
#   The left thumb brakes then, the right one accelerates (like Bike Race);
# - after a death, a tap goes back to the checkpoint or restarts the level
#   (Backspace or Enter on a keyboard);
# - a watched replay (ReplayPlayer has its controls): only the list of levels.
class TouchControls

  TILT_KEY    = 'xmoto-js-original-tilt' # (localStorage)
  TILT_DEAD   = 4    # degrees: no lean
  TILT_FULL   = 24   # degrees: full lean
  TILT_SMOOTH = 0.35 # (low-pass filter of the gravity)
  TILT_WAIT   = 2000 # ms: no sensor data after that, the tilt isn't available
  DEAD_DELAY  = 400  # ms after a death before a tap goes on (the fingers still on the screen)
  DOUBLE_TAP  = 350  # ms between the 2 taps of a change of direction
  DOUBLE_NEAR = 45   # px between them
  TAP_LENGTH  = 250  # ms: the first tap is a tap, not a press
  FADE_DELAY  = 4000 # ms without a touch: the icons fade

  # The keys of the zones (the tilt leans: the left thumb brakes, the right
  # one accelerates)
  KEYS =
    normal: { 'lean-back': 'left', 'lean-forward': 'right', 'brake': 'down', 'throttle': 'up' }
    tilt:   { 'lean-back': 'down', 'lean-forward': 'down',  'brake': 'up',   'throttle': 'up' }

  # (a small bike, the arrow of its rotation above it: not the circle of restart)
  BIKE = '<g transform="rotate(-22 16 21)"><circle cx="9.5" cy="23" r="3.4"/><circle cx="22.5" cy="23" r="3.4"/>' +
         '<path d="M9.5 23l4.5-5.5h5.5l3 5.5"/><path d="M19.5 17.5l1-3.5h2.5"/><path d="M12 15.5h4"/></g>' +
         '<path d="M23 9a9 9 0 0 0-14 0"/><path d="M9 9l-.4-3.6M9 9l3.4-1"/>'

  ICONS =
    lean_back:    "<svg viewBox=\"0 0 32 32\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2.2\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\">#{BIKE}</svg>"
    lean_forward: "<svg viewBox=\"0 0 32 32\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2.2\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><g transform=\"translate(32 0) scale(-1 1)\">#{BIKE}</g></svg>"
    throttle:     '<svg viewBox="0 0 32 32" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="10.5" y="4.5" width="11" height="23" rx="3.5"/><path d="M14 10.5h4M14 16h4M14 21.5h4"/></svg>'
    brake:        '<svg viewBox="0 0 32 32" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="5" y="10" width="22" height="12" rx="3.5"/><path d="M11 13.5v5M16 13.5v5M21 13.5v5"/></svg>'
    flip:         '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 8h15"/><path d="M15 4l4 4-4 4"/><path d="M20 16H5"/><path d="M9 12l-4 4 4 4"/></svg>'
    levels:       '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true"><path d="M9 6h11M9 12h11M9 18h11"/><path d="M4.5 6h.01M4.5 12h.01M4.5 18h.01" stroke-width="3"/></svg>'
    restart:      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 12a8 8 0 1 0 2.4-5.7"/><path d="M4 4v4.5h4.5"/></svg>'
    settings:     '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>'
    sound:        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 9.5h3.5L12 5.5v13l-4.5-4H4z" fill="currentColor"/><path d="M15.5 9a4.5 4.5 0 0 1 0 6"/><path d="M18.3 6.3a8.2 8.2 0 0 1 0 11.4"/></svg>'
    muted:        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 9.5h3.5L12 5.5v13l-4.5-4H4z" fill="currentColor"/><path d="M16 9.5l5 5"/><path d="M21 9.5l-5 5"/></svg>'
    tilt:         '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="8" y="3.5" width="8" height="15" rx="1.8" transform="rotate(-28 12 11)"/><path d="M3.5 17.5a9 9 0 0 0 5 3.5"/><path d="M20.5 6.5a9 9 0 0 0-5-3.5"/></svg>'
    fullscreen:   '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M8 3H5a2 2 0 0 0-2 2v3"/><path d="M21 8V5a2 2 0 0 0-2-2h-3"/><path d="M3 16v3a2 2 0 0 0 2 2h3"/><path d="M16 21h3a2 2 0 0 0 2-2v-3"/></svg>'
    exit:         '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M8 3v3a2 2 0 0 1-2 2H3"/><path d="M21 8h-3a2 2 0 0 1-2-2V3"/><path d="M3 16h3a2 2 0 0 1 2 2v3"/><path d="M16 21v-3a2 2 0 0 1 2-2h3"/></svg>'

  constructor: (level) ->
    @level    = level
    @pointers = {} # pointerId => zone under the finger
    @pressed  = {} # key => pressed by a finger
    @tilt     = false
    @last_tap = null # (the change of direction: the first tap in the middle)

  # A level played on a phone (a watched replay has the player of ReplayPlayer)
  active: ->
    !!@level.options.mobile && !!@level.options.playable

  init: ->
    @container = $(@level.options.container)
    @container.find('.tc-layer').remove() # (the controls of the previous level)
    return if !@level.options.mobile

    @build()
    @bind()
    return if !@active()

    @wake()
    # (iOS asks the permission of the sensor again after a reload: on a tap,
    # resume_tilt; the tilt shows off until then)
    saved = TouchControls.tilt_enabled()
    if saved && TouchControls.needs_permission() then @show_tilt() else @set_tilt(saved, false)

  destroy: ->
    clearTimeout(@tilt_timer)
    clearTimeout(@fade_timer)
    window.removeEventListener('devicemotion', @motion)
    document.removeEventListener('fullscreenchange', @show_fullscreen)
    document.removeEventListener('webkitfullscreenchange', @show_fullscreen)
    @element?.remove()
    @element = null

  build: ->
    zone = (name, icon, label, extra = '') ->
      "<div class=\"tc-zone tc-#{name}\" data-zone=\"#{name}\" aria-label=\"#{label}\"><span class=\"tc-pad\">#{ICONS[icon]}#{extra}</span></div>"

    levels = "<button class=\"tc-button tc-levels\" type=\"button\" title=\"Levels\">#{ICONS.levels}<span class=\"tc-level-name\"></span></button>"

    if !@active()
      # (a watched replay: the list of levels only, the rest is ReplayPlayer's)
      @element = $("<div class=\"tc-layer tc-watching\"><div class=\"tc-top\">#{levels}</div></div>")
    else
      fullscreen = document.fullscreenEnabled || document.webkitFullscreenEnabled
      # (with the tilt, the left thumb brakes: the pedal of the brake there)
      brake_too = "<span class=\"tc-tilt-icon\">#{ICONS.brake}</span>"
      @element = $("""
        <div class="tc-layer">
          #{zone('lean-back',    'lean_back',    'Lean back', brake_too)}
          #{zone('lean-forward', 'lean_forward', 'Lean forward')}
          #{zone('brake',        'brake',        'Brake')}
          #{zone('throttle',     'throttle',     'Throttle')}
          <div class="tc-zone tc-middle" data-zone="middle" aria-label="Double tap: change of direction"></div>
          <div class="tc-top">
            #{levels}
            <button class="tc-button tc-restart" type="button" title="Restart">#{ICONS.restart}</button>
          </div>
          <div class="tc-settings">
            <button class="tc-button tc-gear" type="button" title="Settings" aria-expanded="false">#{ICONS.settings}</button>
            <span class="tc-menu">
              <button class="tc-button tc-sound" type="button"></button>
              <button class="tc-button tc-tilt" type="button" title="Lean by tilting the phone">#{ICONS.tilt}</button>
              #{if fullscreen then '<button class="tc-button tc-fullscreen" type="button" title="Fullscreen"></button>' else ''}
            </span>
          </div>
        </div>
      """)
    @element.find('.tc-level-name').text(@level.infos.name || '')
    @container.append(@element)
    @show_sound()
    @show_fullscreen()

  bind: ->
    layer = @element[0]

    if @active()
      layer.addEventListener('pointerdown',   @pointer_down)
      layer.addEventListener('pointermove',   @pointer_move)
      layer.addEventListener('pointerup',     @pointer_up)
      layer.addEventListener('pointercancel', @pointer_up)
      # (no zoom, scroll or selection by the fingers on the zones; the buttons
      # keep their clicks)
      buttons = '.tc-top, .tc-settings'
      layer.addEventListener('touchstart', ((event) -> event.preventDefault() if !event.target.closest(buttons)), { passive: false })
      layer.addEventListener('touchmove',  ((event) -> event.preventDefault()), { passive: false })
    layer.addEventListener('contextmenu', (event) -> event.preventDefault()) # (a long press)

    button = (name, action) =>
      @element.find(".tc-#{name}").on('click', (event) =>
        action()
        event.currentTarget.blur()
      )
    button('levels',  => @show_menu(false); @level.options.open_levels?())
    button('restart', => @level.need_to_restart = true)
    button('gear',    => @show_menu(!@menu))
    button('sound',   => Sounds.set_muted(!Sounds.muted); @show_sound())
    button('tilt',    => @toggle_tilt())
    button('fullscreen', => @level.toggle_fullscreen())

    document.addEventListener('fullscreenchange',       @show_fullscreen)
    document.addEventListener('webkitfullscreenchange', @show_fullscreen)

  # FINGERS

  # The zone under a point of the screen (the layer may be turned:
  # elementFromPoint follows the transforms)
  zone_at: (x, y) ->
    element = document.elementFromPoint(x, y)
    zone    = element?.closest?('.tc-zone')
    if zone && @element?[0].contains(zone) then zone.getAttribute('data-zone') else null

  key_of: (zone) ->
    KEYS[if @tilt then 'tilt' else 'normal'][zone] || null

  pointer_down: (event) =>
    return if event.target.closest('.tc-top, .tc-settings') # (the buttons)
    event.preventDefault()
    @wake()
    @show_menu(false)

    # after a death: a tap goes on (checkpoint, or the level again), and the
    # finger still presses its zone
    if @level.moto.dead && @dead_since? && performance.now() - @dead_since > DEAD_DELAY
      if @level.scene.checkpoint then @level.scene.play_to_checkpoint() else @level.need_to_restart = true

    zone = @zone_at(event.clientX, event.clientY)
    @double_tap(event) if zone == 'middle'
    @pointers[event.pointerId] = zone
    @apply()

  pointer_move: (event) =>
    return if !(event.pointerId of @pointers)
    zone = @zone_at(event.clientX, event.clientY)
    return if zone == @pointers[event.pointerId]
    @pointers[event.pointerId] = zone
    @apply()

  pointer_up: (event) =>
    return if !(event.pointerId of @pointers)
    delete @pointers[event.pointerId]
    if @last_tap?.id == event.pointerId
      @last_tap.length = performance.now() - @last_tap.time
    @apply()
    @wake() if Object.keys(@pointers).length == 0 # (the fade starts again)

  # The change of direction: a second short tap, near the first one, in the
  # middle of the screen (where no zone is: a single tap does nothing, nothing
  # waits)
  double_tap: (event) ->
    now   = performance.now()
    first = @last_tap
    if first && now - first.time < DOUBLE_TAP && (first.length ? 0) < TAP_LENGTH &&
       Math.hypot(event.clientX - first.x, event.clientY - first.y) < DOUBLE_NEAR
      @last_tap = null
      @level.input.space = true
      @flash(event)
      navigator.vibrate?(12)
    else
      @last_tap = { id: event.pointerId, time: now, x: event.clientX, y: event.clientY }

  # "⇄" where the double tap was (in the axes of the layer: it may be turned)
  flash: (event) ->
    rect = @element[0].getBoundingClientRect()
    [x, y] = if window.XMotoMobile?.turned
      [event.clientY - rect.top, rect.right - event.clientX]
    else
      [event.clientX - rect.left, event.clientY - rect.top]
    flash = $("<span class=\"tc-flash\">#{ICONS.flip}</span>").css({ left: x, top: y })
    @element.append(flash)
    setTimeout((-> flash.remove()), 600)

  # Every frame (Level#update): the time of the death of the player
  update: ->
    return if !@element || !@active()
    dead = @level.moto.dead
    @dead_since = performance.now() if dead && !@dead_since?
    @dead_since = null if !dead

  # All the fingers lifted (the window loses the focus, the list of levels opens)
  release: ->
    @pointers = {}
    @apply()

  # The keys of the zones under the fingers: only those that change are set,
  # a keyboard can be used too
  apply: ->
    input   = @level.input
    pressed = {}
    for id, zone of @pointers
      key = @key_of(zone)
      pressed[key] = true if key

    for key in ['left', 'right', 'down', 'up'] when !!pressed[key] != !!@pressed[key]
      input[key] = !!pressed[key]
      navigator.vibrate?(8) if pressed[key] # (Android: a short feedback)
    @pressed = pressed

    return if !@element
    for zone of KEYS.normal
      @element.find(".tc-zone[data-zone=#{zone}]").toggleClass('tc-on', !!pressed[@key_of(zone)])

  # The icons are bright while the fingers play, they fade after a while
  wake: ->
    @element?.removeClass('tc-faded')
    clearTimeout(@fade_timer)
    @fade_timer = setTimeout((=> @element?.addClass('tc-faded') if Object.keys(@pointers).length == 0), FADE_DELAY)

  show_menu: (open) ->
    @menu = open
    @element?.find('.tc-settings').toggleClass('tc-open', open)
    @element?.find('.tc-gear').attr('aria-expanded', String(open))

  # TILT

  @tilt_enabled: ->
    try localStorage.getItem(TILT_KEY) == 'true' catch then false

  # (iOS, recent browsers: the permission of the sensor is asked on a tap,
  # once per page)
  @permission_granted: false
  @needs_permission: ->
    typeof window.DeviceMotionEvent?.requestPermission == 'function' && !TouchControls.permission_granted

  toggle_tilt: ->
    if !@tilt && TouchControls.needs_permission()
      DeviceMotionEvent.requestPermission()
        .then((state) =>
          if state == 'granted'
            TouchControls.permission_granted = true
            @set_tilt(true)
          else
            @tilt_refused()
        ).catch(=> @tilt_refused())
    else
      @set_tilt(!@tilt)

  # A tap ("Tap to play", mobile.js): the tilt saved on asks its permission
  resume_tilt: ->
    @toggle_tilt() if @active() && !@tilt && TouchControls.tilt_enabled()

  # (no permission, or no sensor: the button shakes)
  tilt_refused: ->
    @set_tilt(false)
    button = @element?.find('.tc-tilt')
    button?.attr('title', 'The tilt of the phone is not available').removeClass('tc-refused')
    button?[0]?.offsetWidth # (the animation again)
    button?.addClass('tc-refused')

  set_tilt: (on_, save = true) ->
    @tilt         = on_ && !!window.DeviceMotionEvent
    @gravity      = null
    @sign_checked = false
    try localStorage.setItem(TILT_KEY, String(@tilt)) if save
    window.removeEventListener('devicemotion', @motion)
    window.addEventListener('devicemotion', @motion) if @tilt
    @level.input.tilt = null
    @show_tilt()
    @apply() # (the zones change: the left thumb brakes with the tilt)

    # (no data from the sensor: not available)
    clearTimeout(@tilt_timer)
    @tilt_seen  = false
    @tilt_timer = setTimeout((=> @tilt_refused() if @tilt && !@tilt_seen), TILT_WAIT) if @tilt

  show_tilt: ->
    @element?.toggleClass('tc-tilting', @tilt)
    @element?.find('.tc-tilt').toggleClass('tc-active', @tilt).attr('aria-pressed', String(@tilt))

  # The gravity in the plane of the screen gives the angle of the phone, like
  # a steering wheel: turned clockwise, the bike leans clockwise (forward when
  # it goes right)
  motion: (event) =>
    a = event.accelerationIncludingGravity
    return if !a || !a.x? || !a.y?
    @tilt_seen = true

    # the gravity in the axes of the device (x: right, y: up, when it is held
    # upright): Android gives the opposite of the gravity, iOS the gravity
    # (checked below with the first values)
    @inverted ?= TouchControls.ios()
    sign = if @inverted then 1 else -1
    gx   = sign * a.x
    gy   = sign * a.y

    # in the axes of the game: the rotation of the screen, and the one of the
    # game when the page stays upright (mobile.js turns the game)
    angle = (TouchControls.screen_angle() + (if window.XMotoMobile?.turned then 90 else 0)) * Math.PI / 180
    x =  gx * Math.cos(angle) - gy * Math.sin(angle)
    y =  gx * Math.sin(angle) + gy * Math.cos(angle)

    @gravity ?= { x: x, y: y }
    @gravity.x += (x - @gravity.x) * TILT_SMOOTH
    @gravity.y += (y - @gravity.y) * TILT_SMOOTH

    # (the phone lies flat: no angle)
    if Math.hypot(@gravity.x, @gravity.y) < 3
      @level.input.tilt = 0
      return

    degrees = Math.atan2(@gravity.x, -@gravity.y) * 180 / Math.PI # (> 0: turned clockwise)

    # (the first values: a phone held to play is roughly level; upside down,
    # the browser gives the other signs)
    if !@sign_checked
      @sign_checked = true
      if Math.abs(degrees) > 120
        @inverted = !@inverted
        @gravity  = null
        return
    amount  = Math.min(1, Math.max(0, (Math.abs(degrees) - TILT_DEAD) / (TILT_FULL - TILT_DEAD)))
    @level.input.tilt = -Math.sign(degrees) * amount # (pull: 1 counterclockwise, -1 clockwise)

  # The rotation of the screen in degrees (90: the phone turned
  # counterclockwise, the top on the left)
  @screen_angle: ->
    if window.orientation? then Number(window.orientation) else (screen.orientation?.angle ? 0)

  # (iOS gives the gravity with the opposite signs; recent browsers elsewhere
  # also have DeviceMotionEvent.requestPermission: the device tells)
  @ios: ->
    /iPad|iPhone|iPod/.test(navigator.userAgent) || (navigator.platform == 'MacIntel' && navigator.maxTouchPoints > 1)

  # BUTTONS

  show_sound: ->
    @element?.find('.tc-sound').html(if Sounds.muted then ICONS.muted else ICONS.sound)
                               .attr('title', if Sounds.muted then 'Sound off' else 'Sound on')

  show_fullscreen: =>
    full = !!(document.fullscreenElement || document.webkitFullscreenElement)
    @element?.find('.tc-fullscreen').html(if full then ICONS.exit else ICONS.fullscreen)
