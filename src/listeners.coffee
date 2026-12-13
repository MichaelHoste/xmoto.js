class Listeners

  constructor: (level) ->
    @level  = level
    @assets = level.assets
    @world  = level.physics.world

  active_moto: ->
    if @level.options.playable
      @level.moto
    else
      @level.ghosts.player.moto

  init: ->
    # List of events here: https://piqnt.com/planck.js/docs/api/classes/World.html#on
    # https://piqnt.com/planck.js/docs/contacts.html#contact-events
    @world.on('begin-contact', (contact) =>
      moto = @active_moto()

      a = contact.getFixtureA().getBody().getUserData()
      b = contact.getFixtureB().getBody().getUserData()

      if !moto.dead
        # Strawberries
        if Listeners.does_contact_moto_rider(a, b, 'strawberry')
          strawberry = if a.name == 'strawberry' then contact.getFixtureA() else contact.getFixtureB()

          entity = strawberry.getBody().getUserData().entity
          if entity.display
            entity.display = false
            @level.sounds.play('PickUpStrawberry', entity.position)

        # End of level
        else if Listeners.does_contact_moto_rider(a, b, 'end_of_level') and not @level.need_to_restart
          if @level.got_strawberries()
            if a.name == 'rider' || b.name == 'rider'
              moto = if a.name == 'rider' then a.rider.moto else b.rider.moto
            else
              moto = if a.name == 'moto' then a.moto else b.moto

            entity = if a.name == 'end_of_level' then a.entity else b.entity
            @trigger_ends_and_restart(moto, entity)

        # Fall of rider
        else if Constants.hooking == false and
                Listeners.does_contact(a, b, 'rider', 'ground') and
                a.part != 'lower_leg' and b.part != 'lower_leg'
          moto = if a.name == 'rider' then a.rider.moto else b.rider.moto
          @kill_moto(moto, Listeners.impact(contact))

        else if Constants.hooking == true and
                Listeners.does_contact(a, b, 'rider', 'ground') and
                (a.part == 'head' or b.part == 'head')
          moto = if a.name == 'rider' then a.rider.moto else b.rider.moto
          @kill_moto(moto, Listeners.impact(contact))

        # Wrecker contact
        else if Listeners.does_contact_moto_rider(a, b, 'wrecker')
          if a.name == 'rider' || b.name == 'rider'
            moto = if a.name == 'rider' then a.rider.moto else b.rider.moto
          else
            moto = if a.name == 'moto' then a.moto else b.moto
          @kill_moto(moto)
    )

  @does_contact_moto_rider: (a, b, obj) ->
    collision = Listeners.does_contact(a, b, obj, 'rider') || Listeners.does_contact(a, b, obj, 'moto')
    player    = a.type == 'player' || b.type == 'player'

    return (collision && player)

  @does_contact: (a, b, obj1, obj2) ->
    (a.name == obj1 && b.name == obj2) || (a.name == obj2 && b.name == obj1)

  # Where the rider hits the ground: { point, normal (ground -> rider), block, velocity (of the rider there) } or undefined
  @impact: (contact) ->
    manifold = contact.getWorldManifold(null)
    return unless manifold?.points?.length

    ground_first = contact.getFixtureA().getBody().getUserData().name == 'ground'
    ground       = if ground_first then contact.getFixtureA().getBody() else contact.getFixtureB().getBody()
    rider        = if ground_first then contact.getFixtureB().getBody() else contact.getFixtureA().getBody()
    sign         = if ground_first then 1 else -1 # normal: from A to B
    point        = manifold.points[0]
    velocity     = rider.getLinearVelocityFromWorldPoint(point)

    point:    { x: point.x, y: point.y }
    normal:   { x: sign * manifold.normal.x, y: sign * manifold.normal.y }
    block:    ground.getUserData().block
    velocity: { x: velocity.x, y: velocity.y }

  trigger_ends_and_restart: (moto, entity) ->
    @level.sounds.play('EndOfLevel', entity.position)

    if moto.ghost
      moto.dead = true
    else
      @level.replay.success  = true
      @level.need_to_restart = true

  kill_moto: (moto, impact) ->
    if !moto.dead
      moto.dead = true

      # Cause the game to "hard" crash because reactivation of collisions when in the middle of it
      #@level.moto.rider.torso.GetFixtureList().SetSensor(false)
      #@level.moto.rider.lower_leg.GetFixtureList().SetSensor(false)
      #@level.moto.rider.upper_leg.GetFixtureList().SetSensor(false)
      #@level.moto.rider.lower_arm.GetFixtureList().SetSensor(false)
      #@level.moto.rider.upper_arm.GetFixtureList().SetSensor(false)
      #@level.moto.body.GetFixtureList().SetSensor(false)
      #@level.moto.left_axle.GetFixtureList().SetSensor(false)
      #@level.moto.right_axle.GetFixtureList().SetSensor(false)

      @level.sounds.play('Headcrash', moto.rider.torso.getPosition())

      moto.crash(impact)
