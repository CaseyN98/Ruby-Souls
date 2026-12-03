class Player
  attr_reader :inventory
  attr_reader :level, :xp, :xp_to_next

  SPEED        = 1.5
  STAMINA_MAX  = 100
  ANIM_SPEED   = 10

  ROLL_COST        = 20
  ROLL_SPEED       = 4.0
  ROLL_DURATION    = 12
  BOW_STAMINA_COST = 15

  ATTACK_STAMINA_COST = 25
  SCROLL_COOLDOWN     = 150

  STAFF_PATTERN = /^(water_staff|water_sword|flame_staff)(_\d+)?$/

  attr_accessor :x, :y, :direction
  attr_reader   :hp, :stamina, :state, :frame
  attr_reader   :stamina_buff_timer
  attr_accessor :attack_hit_applied
  attr_accessor :kills, :play_time, :last_hit_by

  HIT_FRAME = 2

  def load_animation(path, frame_count)
    return nil unless File.exist?(path)
    img = Gosu::Image.new(path, retro: true)
    frame_w = img.width / frame_count
    frame_h = img.height
    frames = []
    frame_count.times { |i| frames << img.subimage(i * frame_w, 0, frame_w, frame_h) }
    frames
  rescue
    nil
  end

  def initialize(x, y)
    @x, @y = x, y
    @inventory_open = false

    @inventory = Inventory.new

    @direction = :down
    @state     = :idle

    @level        = 1
    @xp           = 0
    @xp_to_next   = 100
    @base_attack  = 10
    @base_defense = 5

    @hp      = max_hp
    @stamina = max_stamina

    @kills       = 0
    @play_time   = 0.0
    @last_hit_by = nil

    @stamina_regen_multiplier = 1.0
    @stamina_buff_timer       = 0

    @frame           = 0
    @last_frame_time = Gosu.milliseconds

    @roll_timer   = 0
    @invulnerable = false
    @vx = @vy     = 0

    @attack_hit_applied = false
    @last_scroll_time   = 0

    @animations = {}
    [:idle, :walk, :atk, :roll].each do |state|
      @animations[state] = {}
      [:up, :down, :left, :right].each do |dir|
        path = "assets/sprites/player/Char1_#{state}_#{dir}.png"
        @animations[state][dir] = load_animation(path, 6)
      end
    end
  end

  def inventory_open?
    @inventory_open
  end

  # -------------------------------------------------------------
  # XP / LEVELS
  # -------------------------------------------------------------
  def gain_xp(amount)
    @xp += amount
    check_level_up
  end

  def check_level_up
    while @xp >= @xp_to_next
      @xp -= @xp_to_next
      level_up
    end
  end

  def level_up
    @level        += 1
    @hp            = max_hp
    @stamina       = max_stamina
    @base_attack  += 2
    @base_defense += 5
    @xp_to_next    = (100 * (@level ** 1.5)).to_i
    puts "LEVEL UP! You are now level #{@level}"
  end

  # -------------------------------------------------------------
  # STATS
  # -------------------------------------------------------------
  def equipped_weapon
    @inventory.equipped_weapon
  end

  def attack_power
    @base_attack + prop(equipped_weapon, :atk, 0)
  end

  def defense_power
    @base_defense + prop(@inventory.equipped_armor, :def, 0)
  end

  def max_hp
    100 + (@level * 20)
  end

  def max_stamina
    STAMINA_MAX + (@level * 10)
  end

  # Reads a prop whether it's stored under a symbol or string key
  def prop(item, key, default = nil)
    return default unless item

    props = item.props
    return default unless props

    value = props[key]
    value = props[key.to_s] if value.nil?
    value.nil? ? default : value
  end

  # -------------------------------------------------------------
  # UPDATE
  # -------------------------------------------------------------
  def update(input, collision, game)
    @play_time += 1.0 / 60.0
    handle_hotbar_scroll(input)

    if input.inventory_toggle?
      @inventory_open = !@inventory_open
    end

    update_state_and_direction(input, game)

    if @state == :walk || @state == :roll
      collision.move(self, @vx, @vy)
    end

    update_animation
    regen_stamina
  end

  # -------------------------------------------------------------
  # HOTBAR
  # -------------------------------------------------------------
  def update_hotbar(input, game)
    use_hotbar_item(game) if input.ui_confirm_pressed?
  end

  def handle_hotbar_scroll(input)
    now = Gosu.milliseconds
    return if now - @last_scroll_time < SCROLL_COOLDOWN

    if input.hotbar_next?
      @inventory.select_next
      @last_scroll_time = now
    elsif input.hotbar_prev?
      @inventory.select_prev
      @last_scroll_time = now
    end
  end

  # The selected slot is either a unique Item or a HotbarStack (potions)
  def use_hotbar_item(game = nil)
    slot = @inventory.selected_item
    return unless slot

    if slot.is_a?(HotbarStack)
      use_consumable_stack(slot.id)
      return
    end

    case slot.kind
    when "weapon", "bow"
      @inventory.equip_weapon(slot)   # also clears it from the hotbar

    when "level_warp"
      game.next_level if game
      @inventory.remove(slot)         # also clears it from the hotbar
    end
  end

  def use_consumable_stack(id)
    return unless @inventory.quantity(id) > 0

    data = item_data(id)
    return unless data

    apply_consumable(Item.new(id, data))

    # Removes one and clears the hotbar slot when the stack runs out
    @inventory.remove_by_id(id, 1)
  end

  def apply_consumable(item)
    heal = prop(item, :heal)
    @hp = [@hp + heal, max_hp].min if heal

    if prop(item, :stamina_buff)
      @stamina_regen_multiplier = prop(item, :multiplier, 2.0)
      @stamina_buff_timer       = prop(item, :duration, 300)
    end
  end

  # -------------------------------------------------------------
  # PICKUP
  # -------------------------------------------------------------
  def pickup(item)
    if (item.kind == "weapon" || item.kind == "bow") && @inventory.equipped_weapon.nil?
      @inventory.equip_weapon(item)
      return
    end

    @inventory.add(item)

    if @inventory.stackable?(item)
      auto_assign_stack(item) if item.kind == "consumable"
    else
      auto_assign_item(item)
    end
  end

  # Unique items go in the first empty slot
  def auto_assign_item(item)
    slot_index = @inventory.hotbar.slots.index(nil)
    @inventory.assign_to_hotbar(slot_index, item) if slot_index
  end

  # Potions go in the first empty slot, but only if that potion
  # isn't already on the hotbar
  def auto_assign_stack(item)
    already = @inventory.hotbar.slots.any? do |s|
      s.is_a?(HotbarStack) && s.id == item.id
    end
    return if already

    slot_index = @inventory.hotbar.slots.index(nil)
    @inventory.assign_stack_to_hotbar(slot_index, item.id) if slot_index
  end

  # -------------------------------------------------------------
  # COMBAT
  # -------------------------------------------------------------
  def hit(dmg, source = nil)
    return if @invulnerable
    @hp = [@hp - dmg, 0].max

    if source && source.respond_to?(:name)
      @last_hit_by = source.name
    elsif source && source.respond_to?(:type)
      @last_hit_by = source.type
    end
  end

  def hit_frame?
    @state == :atk && @frame == HIT_FRAME
  end

  def update_state_and_direction(input, game)
    if @state == :roll
      @roll_timer -= 1

      case @direction
      when :up    then @vy = -ROLL_SPEED
      when :down  then @vy =  ROLL_SPEED
      when :left  then @vx = -ROLL_SPEED
      when :right then @vx =  ROLL_SPEED
      end

      if @roll_timer <= 0
        @state        = :idle
        @invulnerable = false
      end

      return
    end

    if input.roll_pressed? && @stamina >= ROLL_COST
      @state        = :roll
      @stamina     -= ROLL_COST
      @roll_timer   = ROLL_DURATION
      @invulnerable = true
      @vx = @vy     = 0
      return
    end

    if input.attack_pressed?
      weapon = equipped_weapon

      # Bow projectiles
      if weapon && weapon.kind == "bow"
        if @stamina >= BOW_STAMINA_COST
          @stamina -= BOW_STAMINA_COST
          fire_projectile(game)
          @state = :walk
        end
        return
      end

      # Staffs / elemental swords
      if weapon && weapon.kind == "weapon" && weapon.id =~ STAFF_PATTERN
        if @stamina >= ATTACK_STAMINA_COST
          @stamina -= ATTACK_STAMINA_COST
          fire_melee_projectile(game, weapon)
        end

        @state              = :atk
        @frame              = 0
        @attack_hit_applied = false
        @vx = @vy           = 0
        return
      end

      # Normal melee
      if @stamina >= ATTACK_STAMINA_COST && @state != :atk
        @state              = :atk
        @frame              = 0
        @attack_hit_applied = false
        @stamina           -= ATTACK_STAMINA_COST
        @vx = @vy           = 0
        return
      end
    end

    if @state == :atk && @frame < 5
      @vx = @vy = 0
      return
    end

    @vx = input.move_x * SPEED
    @vy = input.move_y * SPEED

    if @vx != 0 || @vy != 0
      @state = :walk
      if @vx.abs > @vy.abs
        @direction = @vx > 0 ? :right : :left
      else
        @direction = @vy > 0 ? :down : :up
      end
    else
      @state = :idle
    end
  end

  # -------------------------------------------------------------
  # PROJECTILES
  # -------------------------------------------------------------
  def facing_angle
    case @direction
    when :right then 0
    when :down  then Math::PI / 2
    when :left  then Math::PI
    when :up    then -Math::PI / 2
    end
  end

  def element_for(id)
    case id
    when /water/        then :water
    when /fire|flame/   then :fire
    when /slime/        then :slime
    when /bone/         then :bone
    when /lightning/    then :lightning
    end
  end

  def fire_melee_projectile(game, weapon)
    game.projectiles << Projectile.new(
      @x, @y, facing_angle,
      damage:  attack_power,
      owner:   self,
      element: element_for(weapon.id)
    )
  end

  def fire_projectile(game)
    bow = equipped_weapon
    return unless bow && bow.kind == "bow"

    game.projectiles << Projectile.new(
      @x, @y, facing_angle,
      damage:  prop(bow, :atk, 5),
      owner:   self,
      element: element_for(bow.id)
    )

    # Durability
    if bow.props[:durability]
      bow.props[:durability] -= 1

      if bow.props[:durability] <= 0
        @inventory.unequip_weapon
        game.ui.add_damage_screen(300, 200, "Bow broke!", Gosu::Color::RED)
      end
    end
  end

  # -------------------------------------------------------------
  # ANIMATION / STAMINA / DRAW
  # -------------------------------------------------------------
  def update_animation
    if Gosu.milliseconds - @last_frame_time > 100
      @frame = (@frame + 1) % 6
      @last_frame_time = Gosu.milliseconds
    end
  end

  def mark_attack_hit
    @attack_hit_applied = true
  end

  def regen_stamina
    regen    = 0.2 * @stamina_regen_multiplier
    @stamina = [@stamina + regen, max_stamina].min

    if @stamina_buff_timer > 0
      @stamina_buff_timer -= 1
      @stamina_regen_multiplier = 1.0 if @stamina_buff_timer <= 0
    end
  end

  def draw(cam_x, cam_y)
    anim_set = @animations[@state][@direction]

    screen_x = (@x - cam_x).to_i - 8
    screen_y = (@y - cam_y).to_i - 8

    if anim_set && anim_set[@frame]
      anim_set[@frame].draw(screen_x, screen_y, 10)
    else
      Gosu.draw_rect(screen_x, screen_y, 16, 16, Gosu::Color::WHITE, 10)
    end
  end
end