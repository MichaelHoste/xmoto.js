class Ghosts

  constructor: (level) ->
    @level   = level
    @assets  = level.assets
    @options = level.options

    @player = undefined
    @others = []

    @load_replays()

  load_assets: ->
    for part, textures of Constants.textures
      @assets.moto.push(textures.ghost)

  all_ghosts: ->
    ghosts = []
    ghosts = ghosts.concat(@others)
    ghosts.push(@player) if @player
    ghosts

  init: ->
    for ghost in @all_ghosts()
      if ghost.replay
        ghost.init()

  reload: ->
    for ghost in @all_ghosts()
      if ghost.replay
        ghost.reload()

  move: ->
    for ghost in @all_ghosts()
      if ghost.replay
        ghost.move()

  update: ->
    for ghost in @all_ghosts()
      if ghost.replay
        ghost.update()

  load_replays: ->
    for option_replay in @options.replays
      # official X-Moto replay (OfficialReplay)
      if option_replay.official
        if !@options.playable && option_replay.follow
          @player = new OfficialGhost(@level, option_replay.official, false)
        else
          @others.push(new OfficialGhost(@level, option_replay.official))
        continue

      replay = new Replay(@level)
      if !replay.load(option_replay.replay)
        console.warn("XMoto warning: a replay was ignored because it was made with an older physics.")

        # Nothing to watch: the level is played instead
        @options.playable = true if !@options.playable && option_replay.follow
        continue

      if !@options.playable && option_replay.follow
        @player = new Ghost(@level, replay, false)
      else
        @others.push(new Ghost(@level, replay))
