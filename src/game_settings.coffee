# The settings of the drawing of the game: the antialiasing of the renderer,
# the fps meter (bind_fps_meter, src/main.coffee) and the resolution (pixels
# drawn per pixel of the page). On a phone, the menu of the gear changes them
# (TouchControls), kept by the browser (localStorage
# xmoto-js-original-settings); a computer has no menu. The defaults: the
# antialiasing on a computer (a phone: the speed first), no meter, the
# resolution of the screen (screen_resolution).
# A parameter of the URL wins (?antialiasing=false, ?fps=true,
# ?resolution=1.5: to compare).
class GameSettings

  KEY         = 'xmoto-js-original-settings'
  RESOLUTIONS = [1, 1.5, 2, 3] # (the gear: one after the other)

  @defaults: (mobile) ->
    { antialiasing: !mobile, fps: false, resolution: GameSettings.screen_resolution() }

  # The pixels of the screen per pixel of the page (a Mac 2, most computers 1
  # to 1.5, a phone 2 to 3; the zoom of the browser changes it), between 1 and
  # 2: sharp, without drawing more than a phone can
  @screen_resolution: ->
    Math.min(Math.max(window.devicePixelRatio || 1, 1), 2)

  # (read once: the fps meter asks at every frame)
  @saved: ->
    GameSettings.cache ?= try JSON.parse(localStorage.getItem(KEY)) || {} catch then {}

  @params: ->
    GameSettings.url ?= new URLSearchParams(location.search)

  # The value of a setting: the URL, else what the player chose (a phone),
  # else the default
  @get: (name, mobile) ->
    param = GameSettings.params().get(name)
    if param?
      if name == 'resolution'
        value = parseFloat(param)
        return Math.max(0.5, Math.min(3, value)) if value > 0
      else
        return param != 'false'

    saved = if mobile then GameSettings.saved()[name] else undefined
    if saved? then saved else GameSettings.defaults(mobile)[name]

  @set: (name, value) ->
    GameSettings.saved()[name] = value
    try localStorage.setItem(KEY, JSON.stringify(GameSettings.saved()))

  @is_default: (name, mobile) ->
    GameSettings.get(name, mobile) == GameSettings.defaults(mobile)[name]

  # (the next resolution, after the last one the first)
  @next_resolution: (value) ->
    RESOLUTIONS[(RESOLUTIONS.indexOf(value) + 1) % RESOLUTIONS.length]
