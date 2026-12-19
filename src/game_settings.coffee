# The settings of the drawing of the game: the antialiasing of the renderer,
# the fps meter (bind_fps_meter, src/main.coffee) and the resolution (pixels
# drawn per pixel of the page). On a phone, the menu of the gear changes them
# (TouchControls), kept by the browser (localStorage
# xmoto-js-original-settings); its defaults: no antialiasing, no meter, 2. On
# a computer: no menu, antialiasing, no meter, 1. A parameter of the URL wins
# (?antialiasing=false, ?fps=true, ?resolution=1.5: to compare).
class GameSettings

  KEY         = 'xmoto-js-original-settings'
  RESOLUTIONS = [1, 1.5, 2, 3] # (the gear: one after the other)

  @defaults: (mobile) ->
    if mobile
      { antialiasing: false, fps: false, resolution: 2 }
    else
      { antialiasing: true, fps: false, resolution: 1 }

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
