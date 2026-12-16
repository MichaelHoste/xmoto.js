class Script

  constructor: (level) ->
    @level  = level
    @assets = level.assets

  parse: (xml) ->
    xml_script = $(xml).find('script')
    @code      = xml_script.text()
    @source    = xml_script.attr('source') # script in another file of the Levels folder (tutorials)

    return this

  # Loads the script file of the level, if any
  load: (callback) ->
    return callback() if !@source

    $.ajax({
      type:     'GET'
      url:      "#{@level.options.data_path}/Levels/#{@source}"
      dataType: 'text'
      success:  (code) => @code = code; callback()
      error:    => console.error("XMoto error: script \"#{@source}\" was not found."); callback()
    })

  # Sounds of the theme played by the script (Game.PlaySound("name"))
  sound_names: ->
    names = []
    regex = /PlaySound\s*\(\s*["']([^"']+)["']/g
    while match = regex.exec(@code || '')
      names.push(match[1])
    names

  init: ->

  display: (ctx) ->
