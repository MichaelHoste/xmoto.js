# The end of a level played (X-Moto's StateFinished): the level doesn't start
# again by itself. At the flower, a panel over the game shows the number of
# the level ("Level #54": X-Moto's "Finished!"; its name can be very long),
# the time of the run, "New World Record!" or "New Personal Record!" (X-Moto:
# "New highscore!", "New personal highscore!"), and the run compared with the
# best run of the player before it and with the world record (green: earlier,
# red: later, like the times of the strawberries; the world record only when
# its ghost is on, Ghosts.enabled). Its buttons:
# - try again (the default one, Enter: Input, like X-Moto's TRYAGAIN_BUTTON);
# - the next level (→), in the order of the list of levels, like the arrows
#   of the page (options.next_level, only if there is one: has_next_level).
# A run back from a checkpoint isn't kept (ReplayRecorder#savable).
# The level goes on behind it (the ghosts ride to their end).
class FinishPanel

  ICONS =
    retry: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 12a8 8 0 1 0 2.4-5.7"/><path d="M4 4v4.5h4.5"/></svg>'
    next:  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 12h14"/><path d="M13 6l6 6-6 6"/></svg>'

  constructor: (level) ->
    @level   = level
    @element = null

  # Another run (Level#restart) or another level (Level#destroy)
  hide: ->
    return if !@element
    @element.remove()
    @element = null
    $(document).off('keydown.finish-panel')

  # The player reached the end of the level (Listeners#trigger_ends):
  # previous_best, the best time of the player before this run (or null)
  finish: (recorder, previous_best) ->
    options = @level.options
    return if !options.playable || options.check_replay
    @hide()

    time      = recorder.finish_time
    best      = previous_best
    record    = if Ghosts.enabled.record then options.world_record else null # (its ghost off: not raced)
    kept      = recorder.savable()
    @has_next = !!options.has_next_level?()

    caption = if !kept then ''
    else if record && time < record.time then 'New World Record!'
    else if !best? || time < best then 'New Personal Record!'
    else ''

    lines = []
    lines.push(@line('Your best', best, time)) if best?
    lines.push(@line("WR (#{record.player})", record.time, time)) if record

    number = (@level.file || '').replace(/\D/g, '')
    touch  = !!options.mobile
    key   = (text) -> if touch then '' else "<kbd>#{text}</kbd>"
    @element = $("""
      <div class="fp-panel#{if touch then ' fp-touch' else ''}" role="dialog" aria-label="Finished">
        <div class="fp-card">
          <div class="fp-title">#{if number then "Level ##{number}" else 'Finished!'}</div>
          <div class="fp-time">#{TimePanel.format(time)}</div>
          #{if caption then "<div class=\"fp-caption\">#{caption}</div>" else ''}
          #{if !kept then '<div class="fp-note">From a checkpoint: this run isn\'t kept</div>' else ''}
          #{if lines.length then "<div class=\"fp-lines\">#{lines.join('')}</div>" else ''}
          <div class="fp-buttons">
            <button type="button" class="fp-button fp-primary fp-retry"><span class="fp-text">#{if touch then ICONS.retry else ''}Try again</span>#{key('Enter')}</button>
            #{if @has_next then "<button type=\"button\" class=\"fp-button fp-next\"><span class=\"fp-text\">Next level#{if touch then ICONS.next else ''}</span>#{key('→')}</button>" else ''}
          </div>
        </div>
      </div>
    """)

    # (a click on a button: no focus left on it, Space flips the bike)
    action = (selector, callback) =>
      @element.find(selector).on('click', (event) ->
        event.currentTarget.blur()
        callback()
      )
    action('.fp-retry', => @hide(); @level.need_to_restart = true)
    action('.fp-next',  => @next())
    # (the touch controls and the game don't get the touches of the panel)
    @element.on('pointerdown touchstart', (event) -> event.stopPropagation())

    $(options.container).append(@element)
    $(document).on('keydown.finish-panel', @keydown)

  # "Your best 00:12:34 +0.42": the time compared with the run
  line: (label, reference, time) ->
    diff  = time - reference
    klass = if diff < 0 then 'fp-ahead' else if diff > 0 then 'fp-behind' else ''
    """
      <div class="fp-line">
        <span class="fp-label" title="#{$('<span>').text(label).html()}">#{$('<span>').text(label).html()}</span>
        <span class="fp-value">#{TimePanel.format(reference)}</span>
        <span class="fp-diff #{klass}">#{GameScene.format_diff(diff)}</span>
      </div>
    """

  # → : the next level (a new press, not a key held since the end of the run)
  keydown: (event) =>
    return if (event.which || event.keyCode) != 39 || event.originalEvent?.repeat || !@has_next
    event.preventDefault()
    @next()

  next: ->
    @level.options.next_level?()
