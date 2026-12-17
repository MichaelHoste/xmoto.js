# The best runs of the player, kept in the browser (IndexedDB): for each level
# file, the best time and its X-Moto replay (.rpl, ReplayRecorder). The name
# of the database keeps them apart from the other versions of XMoto.js on the
# same site. Two stores: the times (small, read for the list of levels) and
# the replays.
#
#   LocalRecords.get(file)  => { file, level_id, time, date, player, rpl } or null
#   LocalRecords.times()    => { file: { time, date, player } }
#   LocalRecords.save(record)
#
# A new record sends the event "xmoto-local-record" ({ file, time }) on window.
class LocalRecords

  DB_NAME = 'xmoto-js-original'
  VERSION = 1
  TIMES   = 'times'
  REPLAYS = 'replays'

  PLAYER_KEY     = 'xmoto-js-original-player'
  DEFAULT_PLAYER = 'XMoto.js'

  # null if the browser keeps nothing (no IndexedDB, blocked...)
  @open: ->
    LocalRecords.db ?= new Promise((resolve) ->
      return resolve(null) if typeof indexedDB == 'undefined'
      try
        request = indexedDB.open(DB_NAME, VERSION)
      catch error
        return resolve(null)
      request.onupgradeneeded = ->
        db = request.result
        db.createObjectStore(TIMES,   { keyPath: 'file' }) if !db.objectStoreNames.contains(TIMES)
        db.createObjectStore(REPLAYS, { keyPath: 'file' }) if !db.objectStoreNames.contains(REPLAYS)
      request.onsuccess = -> resolve(request.result)
      request.onerror   = -> resolve(null)
      request.onblocked = -> resolve(null)
    )

  # A promise of the result of the requests made by action(stores)
  @transaction: (mode, names, action) ->
    LocalRecords.open().then((db) ->
      return null if !db
      new Promise((resolve) ->
        transaction = db.transaction(names, mode)
        stores      = (transaction.objectStore(name) for name in names)
        request     = action(stores...)
        transaction.oncomplete = -> resolve(request?.result ? null)
        transaction.onerror    = -> resolve(null)
        transaction.onabort    = -> resolve(null)
      )
    ).catch(-> null)

  @get: (file) ->
    times   = LocalRecords.transaction('readonly', [TIMES],   (store) -> store.get(file))
    replays = LocalRecords.transaction('readonly', [REPLAYS], (store) -> store.get(file))
    Promise.all([times, replays]).then(([time, replay]) ->
      return null if !time || !replay
      Object.assign({}, time, { rpl: replay.rpl })
    )

  @times: ->
    LocalRecords.transaction('readonly', [TIMES], (store) -> store.getAll()).then((list) ->
      result = {}
      result[r.file] = { time: r.time, date: r.date, player: r.player } for r in list || []
      result
    )

  @save: (record) ->
    LocalRecords.transaction('readwrite', [TIMES, REPLAYS], (times, replays) ->
      times.put({ file: record.file, level_id: record.level_id, time: record.time, date: record.date, player: record.player })
      replays.put({ file: record.file, rpl: record.rpl })
    ).then((saved) ->
      if saved? && typeof window != 'undefined'
        window.dispatchEvent(new CustomEvent('xmoto-local-record', { detail: { file: record.file, time: record.time } }))
      saved?
    )

  # The name of the player in the replays
  @player_name: ->
    try
      localStorage.getItem(PLAYER_KEY) || DEFAULT_PLAYER
    catch error
      DEFAULT_PLAYER

# For the pages (index.html: the list of levels)
window.LocalRecords = LocalRecords if typeof window != 'undefined'
