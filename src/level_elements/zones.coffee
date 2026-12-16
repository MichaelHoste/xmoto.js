# Zones of the level (<zone id=""><box left="" right="" top="" bottom=""/></zone>):
# rectangles used by the scripts (Game.IsPlayerInZone, MyZone.OnEnter...)
class Zones

  constructor: (level) ->
    @level = level
    @list  = []
    @by_id = {}

  parse: (xml) ->
    F = Math.fround

    for xml_zone in $(xml).find('zone')
      zone =
        id:    $(xml_zone).attr('id')
        boxes: []

      for xml_box in $(xml_zone).find('box')
        zone.boxes.push(
          left:   F(parseFloat($(xml_box).attr('left')   ? '0'))
          right:  F(parseFloat($(xml_box).attr('right')  ? '0'))
          top:    F(parseFloat($(xml_box).attr('top')    ? '0'))
          bottom: F(parseFloat($(xml_box).attr('bottom') ? '0'))
        )

      @list.push(zone)
      @by_id[zone.id] = zone

    this

  # Zone::doesCircleTouch (ZonePrimBox): AABB of the circle against the box
  @circle_touch: (zone, center, radius) ->
    F = Math.fround

    for box in zone.boxes
      c_min_x = F(center.x - radius)
      c_min_y = F(center.y - radius)
      c_max_x = F(center.x + radius)
      c_max_y = F(center.y + radius)

      f_min_x = Math.min(c_min_x, box.left)
      f_min_y = Math.min(c_min_y, box.bottom)
      f_max_x = Math.max(c_max_x, box.right)
      f_max_y = Math.max(c_max_y, box.top)

      if F(f_max_x - f_min_x) < F(F(F(c_max_x - c_min_x) + box.right) - box.left) &&
         F(f_max_y - f_min_y) < F(F(F(c_max_y - c_min_y) + box.top)   - box.bottom)
        return true

    false
