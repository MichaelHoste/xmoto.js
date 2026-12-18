# The bikes of the replays (OfficialGhost): the replays of options.replays
# (the world record, a dropped .rpl...) and the best run of the player
# (LocalRecords). @player is the bike that is watched (follow: true, the
# level isn't played), @personal the best run of the player.
class Ghosts

  constructor: (level) ->
    @level   = level
    @assets  = level.assets
    @options = level.options

    @player   = undefined
    @personal = undefined
    @others   = []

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

  rewind: ->
    ghost.rewind() for ghost in @all_ghosts()

  move: ->
    ghost.move() for ghost in @all_ghosts()

  update: ->
    ghost.update() for ghost in @all_ghosts()

  load_replays: ->
    for option_replay in @options.replays
      if !@options.playable && option_replay.follow
        @player = new OfficialGhost(@level, option_replay.official, false)
      else
        @others.push(new OfficialGhost(@level, option_replay.official))

  # The best run of the player (an OfficialReplay): its ghost (replaced, and
  # started now if the level is already played)
  set_personal: (replay, started = false) ->
    @personal?.moto.destroy()
    @personal = new OfficialGhost(@level, replay)
    @personal.init() if started
