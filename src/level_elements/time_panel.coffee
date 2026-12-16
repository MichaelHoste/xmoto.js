# Time of the game drawn in the canvas, like X-Moto's GameRenderer::renderTimePanel:
# top left corner, medium font (DejaVu Sans, 22px), white with a black copy
# one pixel up-left ("shadow effect"), "mm:ss.cc". The time of the bike
# followed by the camera stops when it dies or finishes.
class TimePanel

  FONT_SIZE = 22

  constructor: (level) ->
    @level = level

  load_assets: ->
    @level.assets.fonts.push('DejaVuSans.ttf')

  init: ->
    style =
      fontFamily: 'DejaVuSans, DejaVu Sans, Verdana, sans-serif'
      fontSize:   FONT_SIZE

    @shadow = new PIXI.Text({ text: '', style: Object.assign({ fill: 0x000000 }, style) })
    @text   = new PIXI.Text({ text: '', style: Object.assign({ fill: 0xFFFFFF }, style) })
    @shadow.position.set(0, 0)
    @text  .position.set(1, 1)

    @container = new PIXI.Container()
    @container.addChild(@shadow)
    @container.addChild(@text)

  # Every frame, above everything else
  render: ->
    stage = @level.stage
    stage.addChild(@container) if @container.parent != stage || stage.children[stage.children.length - 1] != @container

    value         = TimePanel.format(@time())
    @shadow.text  = value
    @text.text    = value

  time: ->
    moto = @level.camera.active_object()
    if moto && (moto.dead || moto.finished) && moto.end_time?
      moto.end_time
    else
      @level.scene.time

  # formatTime (helpers/Text.cpp): hundredths => "mm:ss.cc"
  @format: (time) ->
    minutes  = Math.floor(time / 6000)
    seconds  = Math.floor((time - minutes * 6000) / 100)
    cents    = time - minutes * 6000 - seconds * 100
    pad      = (n) -> String(n).padStart(2, '0')

    "#{pad(minutes)}:#{pad(seconds)}.#{pad(cents)}"
