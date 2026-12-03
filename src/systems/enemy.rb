class EnemySystem
  def initialize(enemies)
    @enemies = enemies
  end

  def separate_enemies(physics)
    @enemies.combination(2).each do |a, b|

      next if a.dead? || b.dead?

      dx = b.x - a.x
      dy = b.y - a.y

      dist = Math.hypot(dx, dy)

      next if dist == 0

      ra = a.radius
      rb = b.radius

      min_dist = [ra, rb].min

      next if dist > min_dist

      overlap = min_dist - dist

      nx = dx / dist
      ny = dy / dist

      physics.move(
        a,
        -nx * overlap / 4,
        -ny * overlap / 4
      )

      physics.move(
        b,
        nx * overlap / 4,
        ny * overlap / 4
      )
    end
  end

  def update(player, physics, ui, item_pickups)

    @enemies.each do |enemy|
      next if enemy.dead?

      enemy.update(player, physics, ui)
    end

    @enemies.each do |enemy|

      next unless enemy.just_died?

      xp = enemy.xp_value

      xp *= 2 if $game&.rogue_mode?

      player.gain_xp(xp)

      ui.add_damage_world(
        enemy.x,
        enemy.y - 20,
        "+#{xp} XP",
        Gosu::Color::GREEN
      )

enemy.roll_loot.each_with_index do |item_id, index|
  data = item_data(item_id)
  next unless data

  item_pickups << ItemPickup.new(
    enemy.x + rand(-8..8),
    enemy.y + rand(-8..8),
    item_id
  )

  ui.add_damage_world(
    enemy.x,
    enemy.y - 40 - (index * 8),
    "+#{data['name']}",
    Gosu::Color::YELLOW
  )
end

      enemy.clear_just_died
    end

    separate_enemies(physics)
  end
end
