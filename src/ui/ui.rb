require_relative "damage_number"

class UI
  attr_reader :damage_numbers_world, :damage_numbers_screen

  SLOT_SIZE   = 48
  SLOT_PAD    = 12
  INV_COLS    = 6
  MAX_CRAFT   = 3

  INV_WIN_X   = 100
  INV_WIN_Y   = 150
  INV_WIN_W   = 580
  INV_WIN_H   = 360
  INV_START_X = INV_WIN_X + 20
  INV_START_Y = INV_WIN_Y + 60

  CRAFT_BTN = { x: 500, y: 450, w: 140, h: 40 }.freeze

  def initialize(window, player)
    @window = window
    @player = player
    @font   = Gosu::Font.new(20, name: "Courier") rescue nil

    @damage_numbers_world  = []
    @damage_numbers_screen = []

    # Controller inventory cursor
    @cursor_index   = 0
    @cursor_active  = false
    @last_mouse_pos = [0, 0]

    # Hovered inventory ENTRY (hash from #inventory_entries)
    @hovered_entry = nil
    @hovered_index = nil

    # Crafting
    # Holds entry KEYS (see #entry_key). A stack key may appear more than
    # once, one per unit selected.
    @crafting_mode      = false
    @selected_for_craft = []

    @sprite_cache = {}
  end

  # -------------------------------------------------------------
  # DAMAGE NUMBERS
  # -------------------------------------------------------------
  def add_damage_world(x, y, amount, color = Gosu::Color::WHITE)
    @damage_numbers_world << DamageNumber.new(x, y, amount, color)
  end

  def add_damage_screen(x, y, amount, color = Gosu::Color::WHITE)
    @damage_numbers_screen << DamageNumber.new(x, y, amount, color)
  end

  # -------------------------------------------------------------
  # UPDATE
  # -------------------------------------------------------------
  def update
    update_damage_numbers
    update_crafting_toggle
    update_mouse_tracking

    if @player.inventory_open?
      entries = inventory_entries

      update_inventory_navigation(entries)
      update_mouse_hover(entries)
      update_crafting_input
      update_hotbar_assignment
      update_craft_button
    else
      reset_inventory_state
      update_weapon_unequip
    end
  end

  # -------------------------------------------------------------
  # UPDATE HELPERS
  # -------------------------------------------------------------
  def update_damage_numbers
    @damage_numbers_world.reject!(&:finished)
    @damage_numbers_screen.reject!(&:finished)

    @damage_numbers_world.each(&:update)
    @damage_numbers_screen.each(&:update)
  end

  def update_crafting_toggle
    return unless Input.craft_toggle?

    @crafting_mode = !@crafting_mode
    @selected_for_craft.clear unless @crafting_mode
  end

  def update_mouse_tracking
    curr_mouse = Input.mouse_pos(@window)

    if curr_mouse != @last_mouse_pos
      @cursor_active  = false
      @last_mouse_pos = curr_mouse
    end
  end

  def update_inventory_navigation(entries)
    @cursor_active = true if Input.any_inventory_stick?

    if entries.empty?
      @cursor_index  = 0
      @hovered_entry = nil
      @hovered_index = nil
      return
    end

    return unless @cursor_active

    count = entries.length

    if Input.inv_right?
      @cursor_index += 1
    elsif Input.inv_left?
      @cursor_index -= 1
    elsif Input.inv_down?
      @cursor_index += INV_COLS
    elsif Input.inv_up?
      @cursor_index -= INV_COLS
    end

    # Wrap, and also fixes the cursor if a stack was used up / removed
    @cursor_index %= count

    @hovered_entry = entries[@cursor_index]
    @hovered_index = @cursor_index
  end

  def update_mouse_hover(entries)
    return if @cursor_active

    @hovered_entry = nil
    @hovered_index = nil

    mx, my = Input.mouse_pos(@window)

    entries.each_index do |i|
      x, y = slot_position(i)

      next unless mx.between?(x, x + SLOT_SIZE) && my.between?(y, y + SLOT_SIZE)

      @hovered_entry = entries[i]
      @hovered_index = i
      break
    end
  end

  def update_crafting_input
    return unless @crafting_mode
    return unless @hovered_entry

    confirm =
      (@cursor_active && Input.interact_pressed?) ||
      (!@cursor_active && Input.mouse_left_pressed?)

    toggle_craft_selection(@hovered_entry) if confirm
  end

  def update_hotbar_assignment
    return if @crafting_mode
    return unless @hovered_entry

    confirm =
      (@cursor_active && Input.interact_pressed?) ||
      (!@cursor_active && Input.mouse_left_pressed?)

    assign_hovered_to_hotbar if confirm
  end

  def update_craft_button
    return unless @crafting_mode
    return unless @selected_for_craft.size >= 2

    mx, my = Input.mouse_pos(@window)

    try_craft if Input.craft_confirm_down?
    try_craft if mouse_over_craft_button?(mx, my) && Input.mouse_left_pressed?
  end

  def update_weapon_unequip
    base_x = 20
    base_y = 80

    mx, my = Input.mouse_pos(@window)

    hovered_weapon_slot =
      mx.between?(base_x, base_x + SLOT_SIZE) &&
      my.between?(base_y, base_y + SLOT_SIZE)

    unequip_weapon if hovered_weapon_slot && Input.mouse_left_pressed?
    unequip_weapon if Input.drop_pressed?
  end

  def reset_inventory_state
    @hovered_entry = nil
    @hovered_index = nil

    @selected_for_craft.clear

    @cursor_active = false
    @cursor_index  = 0
  end

  # -------------------------------------------------------------
  # INVENTORY ENTRIES (stacks first, then unique items)
  # -------------------------------------------------------------
  def inventory_entries
    entries = []

    @player.inventory.stacked_items.each do |stack|
      entries << {
        type:   :stack,
        id:     stack[:id],
        amount: stack[:amount],
        data:   stack[:data]
      }
    end

    @player.inventory.items.each do |item|
      entries << { type: :item, item: item }
    end

    entries
  end

  def entry_name(entry)
    if entry[:type] == :item
      entry[:item].name
    else
      "#{entry[:data]['name']} x#{entry[:amount]}"
    end
  end

  def entry_id(entry)
    entry[:type] == :item ? entry[:item].id : entry[:id]
  end

  def entry_sprite(entry)
    if entry[:type] == :item
      entry[:item].sprite
    else
      @sprite_cache[entry[:id]] ||= Gosu::Image.new(
        entry[:data]["sprite"],
        retro: true
      )
    end
  end

  # Entries are rebuilt every frame, so they can't be compared directly.
  # A key stays stable between frames.
  def entry_key(entry)
    entry[:type] == :item ? [:item, entry[:item]] : [:stack, entry[:id]]
  end

  def key_id(key)
    key[0] == :item ? key[1].id : key[1]
  end

  def entry_available(entry)
    entry[:type] == :item ? 1 : entry[:amount]
  end

  def selected_count(entry)
    @selected_for_craft.count(entry_key(entry))
  end

  def slot_position(index)
    col = index % INV_COLS
    row = index / INV_COLS

    [
      INV_START_X + col * (SLOT_SIZE + SLOT_PAD),
      INV_START_Y + row * (SLOT_SIZE + SLOT_PAD)
    ]
  end

  # -------------------------------------------------------------
  # CRAFTING
  # -------------------------------------------------------------
  # Each click adds one unit of the entry. Stacks can be selected multiple
  # times (up to their amount) so recipes like 2x wood work. Clicking an
  # entry that is already at its max clears it from the selection.
  def toggle_craft_selection(entry)
    return unless entry

    key = entry_key(entry)

    if selected_count(entry) >= entry_available(entry)
      @selected_for_craft.delete(key)
    elsif @selected_for_craft.size < MAX_CRAFT
      @selected_for_craft << key
    end
  end

  def try_craft
    return unless @crafting_mode
    return unless @selected_for_craft.size >= 2

    ids       = @selected_for_craft.map { |key| key_id(key) }.sort
    result_id = $crafting_system.craft(ids)

    unless result_id
      add_damage_screen(300, 200, "Invalid recipe", Gosu::Color::RED)
      return
    end

    data = item_data(result_id)

    unless data && ingredients_available?
      add_damage_screen(300, 200, "Craft failed", Gosu::Color::RED)
      return
    end

    consume_selected_ingredients

    # Inventory#add routes it to a stack or the items list by kind
    new_item = Item.new(result_id, data)
    @player.inventory.add(new_item)

    add_damage_screen(300, 200, "Crafted: #{new_item.name}", Gosu::Color::CYAN)

    @selected_for_craft.clear
    @cursor_index = 0
  end

  # Safety check so a stale selection can't consume more than exists
  def ingredients_available?
    inv = @player.inventory

    @selected_for_craft.group_by(&:itself).all? do |key, picks|
      if key[0] == :item
        inv.items.include?(key[1])
      else
        inv.quantity(key[1]) >= picks.size
      end
    end
  end

  # Inventory#remove takes an Item and decrements the stack by item.id,
  # so stack ingredients get a throwaway Item built from their data.
 def consume_selected_ingredients
  inv = @player.inventory

  @selected_for_craft.each do |key|
    if key[0] == :item
      inv.remove(key[1])
    else
      inv.remove_by_id(key[1], 1)
    end
  end
end
  # -------------------------------------------------------------
  # HOTBAR ASSIGNMENT / EQUIPMENT ACTIONS
  # -------------------------------------------------------------
def assign_hovered_to_hotbar
  return unless @hovered_entry

  inv = @player.inventory
  idx = inv.selected_index

  if @hovered_entry[:type] == :item
    inv.assign_to_hotbar(idx, @hovered_entry[:item])
  else
    inv.assign_stack_to_hotbar(idx, @hovered_entry[:id])
  end
end

  def unequip_weapon
    return unless @player.equipped_weapon

    @player.inventory.unequip_weapon

    add_damage_screen(300, 200, "Weapon removed", Gosu::Color::YELLOW)
  end

  # -------------------------------------------------------------
  # WORLD DRAWING
  # -------------------------------------------------------------
  def draw_world(cam_x, cam_y)
    return unless @font

    @damage_numbers_world.sort_by!(&:y) rescue nil

    @damage_numbers_world.each do |n|
      n.draw(@font, cam_x, cam_y)
    end
  end

  # -------------------------------------------------------------
  # EQUIPMENT
  # -------------------------------------------------------------
  def draw_equipment
    return unless @font

    base_x = 20
    base_y = 80

    Gosu.draw_rect(base_x, base_y, SLOT_SIZE, SLOT_SIZE, Gosu::Color::GRAY, 20)

    weapon = @player.equipped_weapon

    if weapon
      icon = weapon.icon || weapon.sprite

      if icon
        scale = [40.0 / icon.width, 40.0 / icon.height].min
        icon.draw(base_x + 4, base_y + 4, 22, scale, scale)
      end

      @font.draw_text(weapon.name, base_x + 60, base_y + 8, 23)
    else
      @font.draw_text("None", base_x + 60, base_y + 8, 23, 1, 1, Gosu::Color::GRAY)
    end

    @font.draw_text("ATK: #{@player.attack_power}", base_x, base_y + 58, 24)
    @font.draw_text("DEF: #{@player.defense_power}", base_x, base_y + 78, 24)

    if weapon&.kind == "bow" && weapon.props[:durability]
      @font.draw_text(
        "DUR: #{weapon.props[:durability]}",
        base_x,
        base_y + 98,
        24,
        1,
        1,
        Gosu::Color::CYAN
      )
    end
  end

  # -------------------------------------------------------------
  # HOTBAR
  # -------------------------------------------------------------
  def draw_hotbar
    icons    = @player.inventory.hotbar_icons
    selected = @player.inventory.selected_index

    base_x  = 20
    base_y  = 520
    padding = 8

    icons.each_with_index do |icon, i|
      x = base_x + i * (SLOT_SIZE + padding)

      Gosu.draw_rect(x, base_y, SLOT_SIZE, SLOT_SIZE, Gosu::Color::GRAY, 10)

      if i == selected
        Gosu.draw_rect(
          x - 2,
          base_y - 2,
          SLOT_SIZE + 4,
          SLOT_SIZE + 4,
          Gosu::Color::YELLOW,
          9
        )
      end

      next unless icon

      scale = [40.0 / icon.width, 40.0 / icon.height].min
      icon.draw(x + 4, base_y + 4, 11, scale, scale)
	  slot = @player.inventory.hotbar.slots[i]

if slot.is_a?(HotbarStack)
  qty = @player.inventory.quantity(slot.id)
  @font.draw_text(qty.to_s, x + 28, base_y + 28, 12, 1, 1, Gosu::Color::YELLOW)
end
    end
  end

  # -------------------------------------------------------------
  # INVENTORY
  # -------------------------------------------------------------
  def draw_inventory
    entries = inventory_entries

    Gosu.draw_rect(
      INV_WIN_X,
      INV_WIN_Y,
      INV_WIN_W,
      INV_WIN_H,
      Gosu::Color.argb(0xaa000000),
      40
    )

    title       = @crafting_mode ? "Crafting Mode" : "Inventory"
    title_color = @crafting_mode ? Gosu::Color::CYAN : Gosu::Color::WHITE

    @font.draw_text(title, INV_WIN_X + 20, INV_WIN_Y + 10, 41, 1.2, 1.2, title_color)

    if entries.empty?
      @font.draw_text("(empty)", INV_START_X, INV_START_Y, 41, 1, 1, Gosu::Color::GRAY)
      return
    end

    scale = 48.0 / 32.0

    entries.each_with_index do |entry, i|
      x, y = slot_position(i)

      Gosu.draw_rect(x, y, SLOT_SIZE, SLOT_SIZE, Gosu::Color::GRAY, 42)

      # Mouse hover
      if !@cursor_active && i == @hovered_index
        Gosu.draw_rect(x, y, SLOT_SIZE, SLOT_SIZE, Gosu::Color.argb(0x55ffffff), 43)
      end

      # Controller highlight
      if @cursor_active && i == @cursor_index
        Gosu.draw_rect(x, y, SLOT_SIZE, SLOT_SIZE, Gosu::Color.argb(0x55ffff00), 46)
      end

      # Craft highlight
      picked = @crafting_mode ? selected_count(entry) : 0

      if picked > 0
        Gosu.draw_rect(x, y, SLOT_SIZE, SLOT_SIZE, Gosu::Color.argb(0x5500aaff), 44)
      end

      entry_sprite(entry)&.draw(x + 4, y + 4, 45, scale, scale)

      # Stack amount (bottom-right)
      if entry[:type] == :stack
        @font.draw_text(entry[:amount].to_s, x + 28, y + 28, 46, 1, 1, Gosu::Color::YELLOW)
      end

      # How many units of this entry are queued for crafting (top-left)
      if picked > 0 && entry[:type] == :stack
        @font.draw_text("-#{picked}", x + 4, y + 2, 47, 1, 1, Gosu::Color::CYAN)
      end
    end

    draw_hovered_item_tooltip
    draw_craft_selection_summary
    draw_craft_button if @crafting_mode && @selected_for_craft.size >= 2
  end

  def draw_hovered_item_tooltip
    return unless @hovered_entry

    if @cursor_active && @hovered_index
      sx, sy = slot_position(@hovered_index)
      tx = sx + 60
      ty = sy
    else
      mx, my = Input.mouse_pos(@window)
      tx = mx + 12
      ty = my + 12
    end

    @font.draw_text(entry_name(@hovered_entry), tx, ty, 50)
  end

  # Shows the queued ingredients at the bottom of the inventory window
  def draw_craft_selection_summary
    return unless @crafting_mode

    names = @selected_for_craft.map do |key|
      key[0] == :item ? key[1].name : (stack_name_for(key[1]) || key[1].to_s)
    end

    text = names.empty? ? "Select 2-#{MAX_CRAFT} ingredients" : names.join(" + ")

    @font.draw_text(text, INV_WIN_X + 20, INV_WIN_Y + INV_WIN_H - 30, 41, 1, 1, Gosu::Color::CYAN)
  end

  def stack_name_for(id)
    stack = @player.inventory.stacked_items.find { |s| s[:id] == id }
    stack && stack[:data]["name"]
  end

  # -------------------------------------------------------------
  # CRAFT BUTTON
  # -------------------------------------------------------------
  def mouse_over_craft_button?(mx, my)
    mx.between?(CRAFT_BTN[:x], CRAFT_BTN[:x] + CRAFT_BTN[:w]) &&
      my.between?(CRAFT_BTN[:y], CRAFT_BTN[:y] + CRAFT_BTN[:h])
  end

  def draw_craft_button
    mx, my = Input.mouse_pos(@window)

    color =
      if mouse_over_craft_button?(mx, my)
        Gosu::Color.argb(0xcc00ff00)
      else
        Gosu::Color.argb(0xaa00aa00)
      end

    Gosu.draw_rect(CRAFT_BTN[:x], CRAFT_BTN[:y], CRAFT_BTN[:w], CRAFT_BTN[:h], color, 60)
    @font.draw_text("CRAFT", CRAFT_BTN[:x] + 20, CRAFT_BTN[:y] + 8, 61)
  end

  # -------------------------------------------------------------
  # HUD
  # -------------------------------------------------------------
  def draw_hud
    return unless @font

    draw_hotbar
    draw_equipment

    draw_inventory if @player.inventory_open?

    draw_bar(20, 20, 200, 12, @player.hp / @player.max_hp.to_f, Gosu::Color::RED)
    draw_bar(20, 40, 200, 12, @player.stamina / @player.max_stamina.to_f, Gosu::Color::GREEN)

    @font.draw_text("HP: #{@player.hp.to_i}", 230, 16, 100)
    @font.draw_text("ST: #{@player.stamina.to_i}", 230, 36, 100)

    xp_ratio = @player.xp.to_f / @player.xp_to_next.to_f

    draw_bar(20, 60, 200, 12, xp_ratio, Gosu::Color::BLUE)

    @font.draw_text("LV: #{@player.level}", 230, 52, 100)
    @font.draw_text("XP: #{@player.xp}/#{@player.xp_to_next}", 230, 68, 100)

    buff_timer = @player.stamina_buff_timer.to_i

    if buff_timer > 0
      @font.draw_text("Stamina Boost Active", 20, 80, 100, 1.0, 1.0, Gosu::Color::CYAN)
    end

    @damage_numbers_screen.each do |n|
      n.draw(@font, 0, 0)
    end
  end

  # -------------------------------------------------------------
  # BARS
  # -------------------------------------------------------------
  def draw_bar(x, y, w, h, ratio, color)
    ratio = [[ratio, 0.0].max, 1.0].min

    Gosu.draw_rect(x, y, w, h, Gosu::Color.argb(0xaa666666), 90)
    Gosu.draw_rect(x, y, w * ratio, h, color, 91)
  end

  # -------------------------------------------------------------
  # ROGUE FLOOR
  # -------------------------------------------------------------
  def draw_rogue_floor(floor)
    return unless @font

    # Sits below the equipment panel
    @font.draw_text("Floor #{floor}", 20, 200, 100, 1.2, 1.2, Gosu::Color::WHITE)
  end
end