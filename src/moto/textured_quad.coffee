# A texture drawn on any 4 points (2 triangles), like X-Moto draws the parts
# of the bike and the rider (DrawLib::drawImage).
class TexturedQuad

  UVS     = [0, 0, 1, 0, 1, 1, 0, 1]
  INDICES = [0, 1, 2, 0, 2, 3]

  constructor: (texture, container, label) ->
    @positions = new Float32Array(8)

    @geometry = new PIXI.MeshGeometry({
      positions: @positions
      uvs:       new Float32Array(UVS)
      indices:   new Uint32Array(INDICES)
    })

    @mesh       = new PIXI.Mesh({ geometry: @geometry, texture: texture })
    @mesh.label = label
    @container  = container
    container.addChild(@mesh)

  destroy: ->
    @container.removeChild(@mesh)
    @mesh.destroy()
    @geometry.destroy()

  # World points (Y-up) of the top-left, top-right, bottom-right and
  # bottom-left corners of the texture
  set: (a, b, c, d) ->
    p    = @positions
    p[0] = a.x
    p[1] = -a.y
    p[2] = b.x
    p[3] = -b.y
    p[4] = c.x
    p[5] = -c.y
    p[6] = d.x
    p[7] = -d.y
    @geometry.attributes.aPosition.buffer.update()

  # _RenderAlphaBlendedSection(p0, p1, p2, p3) of X-Moto: drawImage(p3, p2, p1, p0)
  section: (p0, p1, p2, p3) ->
    @set(p3, p2, p1, p0)

  set_visible: (visible) ->
    @mesh.visible = visible
