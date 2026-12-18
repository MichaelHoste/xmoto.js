# The bikes of the replays (OfficialGhost): the replays of options.replays
# (the world record, a dropped .rpl...) and the best run of the player
# (LocalRecords). @player is the bike that is watched (follow: true, the
# level isn't played), @personal the best run of the player.
# The ghosts raced against have a label under them (GhostLabels): "Your
# best" (@personal) or the label of their replay (options.replays, "WR").
class Ghosts

  PERSONAL_LABEL = 'Your best' # GAMETEXT_GHOST_BEST

  constructor: (level) ->
    @level   = level
    @assets  = level.assets
    @options = level.options

    @player   = undefined
    @personal = undefined
    @others   = []
    @labels   = new GhostLabels(level)

    @load_replays()

  load_assets: ->
    for part, textures of Constants.textures
      @assets.moto.push(textures.ghost)

  all_ghosts: ->
    ghosts = []
    ghosts = ghosts.concat(@others)
    ghosts.push(@personal) if @personal
    ghosts.push(@player) if @player
    ghosts

  init: ->
    ghost.init() for ghost in @all_ghosts()

  reload: ->
    ghost.reload() for ghost in @all_ghosts()
    @labels.reset()

  rewind: ->
    ghost.rewind() for ghost in @all_ghosts()

  move: ->
    ghost.move() for ghost in @all_ghosts()

  update: ->
    ghost.update() for ghost in @all_ghosts()
    @labels.render(ghost for ghost in @all_ghosts() when ghost != @player)

  load_replays: ->
    for option_replay in @options.replays
      if !@options.playable && option_replay.follow
        @player = new OfficialGhost(@level, option_replay.official, false, { teleports: true })
        @player.label = option_replay.label # (in the bar: "Replay (WR)")
      else
        ghost = new OfficialGhost(@level, option_replay.official)
        ghost.label = option_replay.label
        @others.push(ghost)

  # The best run of the player (an OfficialReplay): its ghost (replaced, and
  # started now if the level is already played)
  set_personal: (replay, started = false) ->
    @personal?.moto.destroy()
    @personal = new OfficialGhost(@level, replay)
    @personal.label = PERSONAL_LABEL
    @personal.init() if started


# The texts under the ghosts, like X-Moto's GameRenderer::_RenderGhost
# ("ghost description", option "DisplayGhostInfo"): only the label here, not
# "Ghost of <player>" nor the time. Small font, white with its shadow,
# centered 1m under the center of the bike (2m to the right for each ghost
# before it that is closer than 2m). It shows when the ghost comes into the
# screen (its center 2m inside the edges; out: 2m outside them): fades in
# for 0.5s, stays 3s, fades out for 0.5s (the real time, GameApp::getXMTime).
class GhostLabels

  INFO_DURATION       = 3.0 # GHOST_INFO_DURATION
  INFO_FADE_TIME      = 0.5 # GHOST_INFO_FADE_TIME
  INFO_INSCREEN_MARGE = 2.0 # GHOST_INFO_INSCREEN_MARGE
  SMALL_FONT_SIZE     = 14  # (like TimePanel)

  constructor: (level) ->
    @level  = level
    @labels = new Map() # ghost => { item, in, last_in }

  # ghosts: those that have a label (the others are ignored)
  render: (ghosts) ->
    ghosts = (ghost for ghost in ghosts when ghost.label && ghost.moto.current)
    @remove_old(ghosts)
    return if ghosts.length == 0

    @init_container()
    now    = performance.now() / 1000
    aabb   = @level.camera.aabb
    min_x  = Math.min(aabb.lowerBound.x, aabb.upperBound.x)
    max_x  = Math.max(aabb.lowerBound.x, aabb.upperBound.x)
    min_y  = Math.min(aabb.lowerBound.y, aabb.upperBound.y)
    max_y  = Math.max(aabb.lowerBound.y, aabb.upperBound.y)
    marge  = INFO_INSCREEN_MARGE
    points = (ghost.moto.position() for ghost in ghosts)

    for ghost, i in ghosts
      label = @label(ghost)
      p     = points[i]

      # Camera::setGhostIn / setGhostOut
      if min_x + marge < p.x && max_x - marge > p.x && min_y + marge < p.y && max_y - marge > p.y
        label.last_in = now if !label.in
        label.in = true
      else if min_x - marge > p.x || max_x + marge < p.x || min_y - marge > p.y || max_y + marge < p.y
        label.in = false

      # (the text of each ghost that is near one before it moves 2m to the right)
      offset = 0
      offset += 2.0 for before in points[0...i] when Math.abs(before.x - p.x) < 2.0 && Math.abs(before.y - p.y) < 2.0

      alpha = @alpha(label, now)
      label.item.container.visible = alpha > 0 && !Constants.debug_physics
      continue if !label.item.container.visible

      @set_text(label.item, ghost.label)
      # (the sprites of the level are drawn with -y: TexturedQuad)
      point = @level.layers.static_level.toGlobal({ x: p.x + offset, y: -(p.y - 1.0) })
      label.item.container.alpha = alpha
      label.item.container.position.set(Math.round(point.x - label.item.text.width / 2), Math.round(point.y))

  # A restart: the labels show again (X-Moto builds a new scene and camera)
  reset: ->
    @labels.forEach (label) -> label.in = false

  # GameRenderer::_RenderGhost: the transparency of the text
  alpha: (label, now) ->
    return 0 if !label.in
    diff = now - label.last_in
    if diff < INFO_FADE_TIME
      diff / INFO_FADE_TIME
    else if diff < INFO_FADE_TIME + INFO_DURATION
      1
    else
      Math.max(0, 1 - (diff - INFO_FADE_TIME - INFO_DURATION) / INFO_FADE_TIME)

  label: (ghost) ->
    label = @labels.get(ghost)
    return label if label
    label = { item: @new_item(), in: false, last_in: 0 }
    @labels.set(ghost, label)
    label

  # White with a black copy one pixel up-left (printString with the shadow effect)
  new_item: ->
    style =
      fontFamily: 'DejaVuSans, DejaVu Sans, Verdana, sans-serif'
      fontSize:   SMALL_FONT_SIZE
    container = new PIXI.Container()
    shadow    = new PIXI.Text({ text: '', style: Object.assign({ fill: 0x000000 }, style) })
    text      = new PIXI.Text({ text: '', style: Object.assign({ fill: 0xFFFFFF }, style) })
    text.position.set(1, 1)
    container.addChild(shadow)
    container.addChild(text)
    @container.addChild(container)
    { container: container, shadow: shadow, text: text }

  set_text: (item, value) ->
    return if item.text.text == value
    item.shadow.text = value
    item.text.text   = value

  # Above the level (and its ghosts), under the rest (death shade, messages, time)
  init_container: ->
    stage = @level.stage
    @container ?= new PIXI.Container()
    index = stage.getChildIndex(@level.layers.scale_layer) + 1
    stage.addChildAt(@container, index) if @container.parent != stage
    stage.setChildIndex(@container, index) if stage.getChildIndex(@container) != index

  # (the ghosts replaced: a new best run of the player)
  remove_old: (ghosts) ->
    @labels.forEach (label, ghost) =>
      return if ghost in ghosts
      label.item.container.destroy({ children: true })
      @labels.delete(ghost)
