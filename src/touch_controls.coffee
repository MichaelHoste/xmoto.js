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
#   brake (red); a glow when pressed, they fade after a while without a touch
#   (the zones stay);
# - vibrations (Android, Chrome: not Firefox nor an iPhone): a small one for a
#   strawberry, a big one for a crash (vibrate);
# - the change of direction: a tap anywhere else on the screen (the zones
#   stay close around their icons: just above the throttle turns the bike),
#   a "⇄" shows where;
# - buttons: restart alone in the top right corner, the list of levels next to
#   it (with the name of the level), the settings and the fullscreen (when the
#   game isn't fullscreen) next to restart;
# - the settings (the gear): a menu over the game, paused while it's open:
#   the sound (on/off, Sounds.muted), antialiasing (on/off), the resolution
#   (1, 1.5, 2, 3: one after the other), the fps meter (on/off) (GameSettings);
#   a value that isn't the default is blue. The antialiasing and the
#   resolution are the renderer's: closing the menu starts the level again
#   with them ($.xmoto.reload);
# - after a death, a tap goes back to the checkpoint or restarts the level
#   (Backspace or Enter on a keyboard);
# - a watched replay (ReplayPlayer has its controls): only the list of levels.
class TouchControls

  DEAD_DELAY  = 400  # ms after a death before a tap goes on (the fingers still on the screen)
  FADE_DELAY  = 4000 # ms without a touch: the icons fade

  # The keys of the zones
  KEYS = { 'lean-back': 'left', 'lean-forward': 'right', 'brake': 'down', 'throttle': 'up' }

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
    fullscreen:   '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M8 3H5a2 2 0 0 0-2 2v3"/><path d="M21 8V5a2 2 0 0 0-2-2h-3"/><path d="M3 16v3a2 2 0 0 0 2 2h3"/><path d="M16 21h3a2 2 0 0 0 2-2v-3"/></svg>'
    settings:     '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/></svg>'
    close:        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" aria-hidden="true"><path d="M6.5 6.5l11 11M17.5 6.5l-11 11"/></svg>'
    exit:         '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M8 3v3a2 2 0 0 1-2 2H3"/><path d="M21 8h-3a2 2 0 0 1-2-2V3"/><path d="M3 16h3a2 2 0 0 1 2 2v3"/><path d="M16 21v-3a2 2 0 0 1 2-2h3"/></svg>'

  constructor: (level) ->
    @level    = level
    @pointers = {} # pointerId => zone under the finger
    @pressed  = {} # key => pressed by a finger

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

  destroy: ->
    clearTimeout(@fade_timer)
    document.removeEventListener('fullscreenchange', @show_fullscreen)
    document.removeEventListener('webkitfullscreenchange', @show_fullscreen)
    @element?.remove()
    @element = null

  build: ->
    zone = (name, icon, label, extra = '') ->
      "<div class=\"tc-zone tc-#{name}\" data-zone=\"#{name}\" aria-label=\"#{label}\"><span class=\"tc-pad\">#{ICONS[icon]}#{extra}</span></div>"

    levels = "<button class=\"tc-button tc-levels\" type=\"button\" title=\"Levels\">#{ICONS.levels}<span class=\"tc-level-name\"></span></button>"

    # (the buttons at the top right, the same played and watched: in the
    # corner, restart, or a watched replay is left)
    fullscreen = document.fullscreenEnabled || document.webkitFullscreenEnabled
    corner = if @active()
      "<button class=\"tc-button tc-restart\" type=\"button\" title=\"Restart\">#{ICONS.restart}</button>"
    else if @level.options.exit_replay
      "<button class=\"tc-button tc-close\" type=\"button\" title=\"Leave the replay (play the level)\">#{ICONS.close}</button>"
    else
      ''
    top = """
      <div class="tc-top">
        #{levels}
        <span class="tc-group">
          #{if fullscreen then '<button class="tc-button tc-fullscreen" type="button" title="Fullscreen"></button>' else ''}
          <button class="tc-button tc-settings" type="button" title="Settings" aria-haspopup="true">#{ICONS.settings}</button>
          #{corner}
        </span>
        <div class="tc-menu" role="menu" aria-label="Settings">
          <button class="tc-option" type="button" data-setting="sound"><span>Sound</span><span class="tc-value"></span></button>
          <button class="tc-option" type="button" data-setting="antialiasing"><span>Antialiasing</span><span class="tc-value"></span></button>
          <button class="tc-option" type="button" data-setting="resolution"><span>Resolution</span><span class="tc-value"></span></button>
          <button class="tc-option" type="button" data-setting="fps"><span>Show FPS</span><span class="tc-value"></span></button>
        </div>
      </div>
    """

    if !@active()
      # (a watched replay: the buttons only, the rest is ReplayPlayer's)
      @element = $("<div class=\"tc-layer tc-watching\">#{top}</div>")
    else
      @element = $("""
        <div class="tc-layer">
          #{zone('lean-back',    'lean_back',    'Lean back')}
          #{zone('lean-forward', 'lean_forward', 'Lean forward')}
          #{zone('brake',        'brake',        'Brake')}
          #{zone('throttle',     'throttle',     'Throttle')}
          <div class="tc-zone tc-middle" data-zone="middle" aria-label="Tap: change of direction"></div>
          #{top}
        </div>
      """)
    @element.find('.tc-level-name').text(@level.infos.name || '')
    @zones = {} # (the elements of the zones of the keys, found once: zone => element)
    @zones[zone] = @element.find(".tc-zone[data-zone=#{zone}]")[0] for zone of KEYS
    @faded = false
    @container.append(@element)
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
      buttons = '.tc-top'
      layer.addEventListener('touchstart', ((event) -> event.preventDefault() if !event.target.closest(buttons)), { passive: false })
      layer.addEventListener('touchmove',  ((event) -> event.preventDefault()), { passive: false })
    else
      # (a watched replay: the layer catches the taps only while the menu is
      # open, a tap beside it closes it, not a pause of the replay)
      layer.addEventListener('pointerdown', (event) =>
        return if !@menu_open || event.target.closest('.tc-top')
        event.preventDefault()
        event.stopPropagation()
        @close_menu()
      )
    layer.addEventListener('contextmenu', (event) -> event.preventDefault()) # (a long press)

    # (pressed: lit while the finger is on it, see style.css)
    pressable = @element.find('.tc-button, .tc-option')
    pressable.on('pointerdown', (event) -> $(event.currentTarget).addClass('tc-pressed'))
    pressable.on('pointerup pointercancel pointerleave', (event) -> $(event.currentTarget).removeClass('tc-pressed'))

    button = (name, action) =>
      @element.find(".tc-#{name}").on('click', (event) =>
        action()
        event.currentTarget.blur()
      )
    button('levels',  => @level.options.open_levels?())
    button('restart', => @level.need_to_restart = true)
    button('close',   => @level.options.exit_replay?())
    button('fullscreen', => @level.toggle_fullscreen())
    button('settings',   => if @menu_open then @close_menu() else @open_menu())
    @element.find('.tc-option').on('click', (event) =>
      @change_setting(event.currentTarget.getAttribute('data-setting'))
      event.currentTarget.blur()
    )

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
    KEYS[zone] || null

  pointer_down: (event) =>
    return if event.target.closest('.tc-top') # (the buttons, the menu)
    event.preventDefault()
    if @menu_open # (a tap beside the menu closes it, and does nothing else)
      @close_menu()
      return
    @wake()

    # after a death: a tap goes on (checkpoint, or the level again), and the
    # finger still presses its zone
    going_on = @level.moto.dead && @dead_since? && performance.now() - @dead_since > DEAD_DELAY
    if going_on
      if @level.scene.checkpoint then @level.scene.play_to_checkpoint() else @level.need_to_restart = true

    zone = @zone_at(event.clientX, event.clientY)
    @flip(event) if zone == 'middle' && !going_on && !@level.moto.dead # (the tap after a death doesn't turn the new bike)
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
    @apply()
    @wake() if Object.keys(@pointers).length == 0 # (the fade starts again)

  # The change of direction: a tap in the middle of the screen (where no zone is)
  flip: (event) ->
    @level.input.space = true
    @flash(event)

  # "⇄" where the tap was (in the axes of the layer: it may be turned)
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
    @pressed = pressed

    # (only the zones that change: a press restyles nothing else)
    return if !@element
    for zone, element of @zones when element
      on_ = !!pressed[@key_of(zone)]
      element.classList.toggle('tc-on', on_) if element.classList.contains('tc-on') != on_

  # The icons are bright while the fingers play, they fade after a while
  # (the class only changes when the state changes: every touch restyled the
  # whole layer)
  wake: ->
    if @faded
      @faded = false
      @element?.removeClass('tc-faded')
    clearTimeout(@fade_timer)
    @fade_timer = setTimeout((=>
      return if Object.keys(@pointers).length != 0 || @faded
      @faded = true
      @element?.addClass('tc-faded')
    ), FADE_DELAY)

  # A vibration of the phone (ms, or a pattern), for the level played or
  # watched (not the steps played to move in time in a watched replay). In
  # time with the sound of the event: it comes out of the phone later, after
  # the buffers of the audio (~80ms and more, mobile.js), a vibration at once
  # came before it. At most 200ms (Bluetooth headphones: the sound is later,
  # but the vibration would be far after the image)
  vibrate: (pattern) ->
    return if !@level.options.mobile || @level.silent || !navigator.vibrate
    context = PIXI.sound.context?.audioContext
    delay   = if context then ((context.baseLatency || 0) + (context.outputLatency || 0)) * 1000 else 0
    if delay > 0
      setTimeout((-> navigator.vibrate(pattern)), Math.min(delay, 200))
    else
      navigator.vibrate(pattern)

  # SETTINGS (GameSettings)

  # The game waits while the menu is open (like the list of levels)
  open_menu: ->
    @menu_open   = true
    @was_paused  = @level.paused
    @level.paused = true
    @renderer_settings = @renderer_key()
    @show_settings()
    @element.find('.tc-menu').addClass('tc-menu-open')
    @element.addClass('tc-menu-shown')
    @element.find('.tc-settings').addClass('tc-active').attr('aria-expanded', 'true')

  close_menu: ->
    @menu_open = false
    @element.find('.tc-menu').removeClass('tc-menu-open')
    @element.removeClass('tc-menu-shown')
    @element.find('.tc-settings').removeClass('tc-active').attr('aria-expanded', 'false')
    # (the antialiasing or the resolution changed: a new renderer, the level again)
    return $.xmoto.reload() if @renderer_key() != @renderer_settings
    @level.paused = @was_paused

  renderer_key: ->
    "#{GameSettings.get('antialiasing', true)} #{GameSettings.get('resolution', true)}"

  # (the sound: the button of the sound of the game, Sounds.muted, on at first)
  change_setting: (name) ->
    if name == 'sound'
      Sounds.set_muted(!Sounds.muted)
    else
      value = GameSettings.get(name, true)
      GameSettings.set(name, if name == 'resolution' then GameSettings.next_resolution(value) else !value)
    @show_settings()

  # The values in the menu: blue when it isn't the default
  show_settings: ->
    for option in @element.find('.tc-option')
      name = option.getAttribute('data-setting')
      if name == 'sound'
        value   = !Sounds.muted
        default_ = value
      else
        value    = GameSettings.get(name, true)
        default_ = GameSettings.is_default(name, true)
      $(option).find('.tc-value')
        .text(if name == 'resolution' then "×#{value}" else (if value then 'On' else 'Off'))
        .toggleClass('tc-changed', !default_)

  # BUTTONS

  show_fullscreen: =>
    full = !!(document.fullscreenElement || document.webkitFullscreenElement)
    @element?.find('.tc-fullscreen').html(if full then ICONS.exit else ICONS.fullscreen)
