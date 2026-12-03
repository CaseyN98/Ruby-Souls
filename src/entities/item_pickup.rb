class ItemPickup
  attr_reader :x, :y, :dead

  def initialize(x, y, item_id)
    @x = x
    @y = y
    @item_id = item_id
    @dead = false

    data = item_data(@item_id)
    return unless data

    @sprite = Gosu::Image.new(data["sprite"], retro: true)
  end

  def update(player, ui)
    return if @dead

    if Gosu.distance(player.x, player.y, @x, @y) < 12
      data = item_data(@item_id)
      return unless data

      item = Item.new(@item_id, data)

      player.pickup(item)

      ui.add_damage_world(
        @x,
        @y - 16,
        "+#{item.name}",
        Gosu::Color::GREEN
      )

      @dead = true
    end
  end

  def draw(cam_x, cam_y)
    return if @dead
    return unless @sprite

    @sprite.draw(
      @x - cam_x - 8,
      @y - cam_y - 8,
      5
    )
  end
end