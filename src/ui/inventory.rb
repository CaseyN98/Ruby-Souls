require_relative "hotbar"

class Inventory
  attr_reader :items, :stacks, :hotbar

  attr_accessor :equipped_weapon,
                :equipped_armor

  STACKABLE_KINDS = %w[
    material
    consumable
    key
  ].freeze

  # Stack kinds that may be placed on the hotbar
  HOTBAR_STACK_KINDS = %w[consumable].freeze

  def initialize
    @items  = []
    @stacks = Hash.new(0)

    @hotbar = Hotbar.new(3)

    @equipped_weapon = nil
    @equipped_armor  = nil
  end

  # -------------------------------------------------------------
  # Stackable?
  # -------------------------------------------------------------

  def stackable?(item)
    STACKABLE_KINDS.include?(item.kind)
  end

  # -------------------------------------------------------------
  # Add Item
  # -------------------------------------------------------------

  def add(item)
    if stackable?(item)
      @stacks[item.id] += 1
    else
      @items << item
    end
  end

  # -------------------------------------------------------------
  # Remove Item
  # -------------------------------------------------------------

  def remove(item)
    if stackable?(item)
      remove_by_id(item.id, 1)
    else
      @items.delete(item)
      clear_hotbar_item(item)
    end
  end

  # Remove units from a stack by id (no Item object needed).
  # Returns true if removed, false if not enough.
  def remove_by_id(id, amount = 1)
    return false unless @stacks.key?(id) && @stacks[id] >= amount

    @stacks[id] -= amount

    if @stacks[id] <= 0
      @stacks.delete(id)
      clear_hotbar_stack(id)
    end

    true
  end

  # -------------------------------------------------------------
  # Count
  # -------------------------------------------------------------

  def quantity(item_id)
    @stacks.fetch(item_id, 0)
  end

  # -------------------------------------------------------------
  # Has Item?
  # -------------------------------------------------------------

  def has_item?(item_id, amount = 1)
    quantity(item_id) >= amount
  end

  # -------------------------------------------------------------
  # Keys
  # -------------------------------------------------------------

  def keys
    @stacks.keys.select do |id|
      data = item_data(id)
      data && data["kind"] == "key"
    end.map do |id|
      item_data(id)["key_id"].to_s
    end
  end

  def has_key?(id)
    keys.include?(id.to_s)
  end

  # -------------------------------------------------------------
  # Equipment
  # -------------------------------------------------------------

  def equip_weapon(item)
    @items << @equipped_weapon if @equipped_weapon

    @equipped_weapon = item

    remove(item)
  end

  def unequip_weapon
    return unless @equipped_weapon

    @items << @equipped_weapon

    clear_hotbar_item(@equipped_weapon)

    @equipped_weapon = nil
  end

  # -------------------------------------------------------------
  # Hotbar
  # -------------------------------------------------------------

  def select_next
    @hotbar.next
  end

  def select_prev
    @hotbar.prev
  end

  def selected_item
    @hotbar.current
  end

  def selected_index
    @hotbar.selected_index
  end

  # Assign a unique Item (weapons, tools, etc.) to a slot.
  # Stackable kinds go through assign_stack_to_hotbar instead.
  def assign_to_hotbar(index, item)
    return if item && stackable?(item)

    # An item lives in one slot only
    clear_hotbar_item(item) if item

    @hotbar[index] = item
  end

  # Assign a consumable stack (potions) to a slot.
  def assign_stack_to_hotbar(index, id)
    data = item_data(id)

    return unless data && HOTBAR_STACK_KINDS.include?(data["kind"])
    return unless quantity(id) > 0

    clear_hotbar_stack(id)

    @hotbar[index] = HotbarStack.new(id)
  end

  # Id of the selected slot's stack, or nil if it isn't a stack
  def selected_stack_id
    slot = @hotbar.current
    slot.id if slot.is_a?(HotbarStack)
  end

  # -------------------------------------------------------------
  # Hotbar cleanup helpers
  # -------------------------------------------------------------

  def clear_hotbar_item(item)
    @hotbar.slots.map! { |slot| slot.equal?(item) ? nil : slot }
  end

  def clear_hotbar_stack(id)
    @hotbar.slots.map! do |slot|
      slot.is_a?(HotbarStack) && slot.id == id ? nil : slot
    end
  end

  # -------------------------------------------------------------
  # Material List For UI
  # -------------------------------------------------------------

  def stacked_items
    @stacks.map do |id, amount|
      {
        id: id,
        amount: amount,
        data: item_data(id)
      }
    end
  end

  # -------------------------------------------------------------
  # Combined View
  # -------------------------------------------------------------

  def all_items
    stack_items = @stacks.map do |id, amount|
      { id: id, count: amount }
    end

    @items + stack_items
  end

  # -------------------------------------------------------------
  # UI Helpers
  # -------------------------------------------------------------

  def hotbar_icons
    @hotbar.icons
  end

  def hotbar_slots
    {
      slots: @hotbar.slots,
      selected: @hotbar.selected_index
    }
  end
end