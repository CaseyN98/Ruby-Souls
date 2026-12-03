require "json"

class CraftingSystem
  attr_reader :recipes

  UPGRADEABLE_TYPES = %w[
    black_sword

    iron_sword
    fire_sword
    water_sword
    slime_sword
    bone_blade

    spiked_club
    flame_club

    iron_axe

    wooden_bow
    flame_bow
    water_bow
    bone_bow

    wooden_staff
    water_staff
    bone_wand
    slime_wand
    lightning_wand

    key_blade
  ].freeze

  POTION_TYPES = %w[
    health_potion
    stamina_potion
  ].freeze

  def initialize
    path = File.join(
      __dir__,
      "../../src/entities/crafting_recipes.json"
    )

    @recipes = JSON.parse(
      File.read(path),
      symbolize_names: true
    )
  end

  # -------------------------------------------------------------
  # Crafting Entry Point
  # -------------------------------------------------------------

  def craft(items_or_ids)
    item_ids = items_or_ids.map do |it|
      it.respond_to?(:id) ? it.id : it
    end

    if (infused = element_infuse(item_ids))
      return infused if item_data(infused)
    end

    if (potion = potion_upgrade(item_ids))
      return potion if item_data(potion)
    end

    if (upgraded = auto_upgrade(item_ids))
      return upgraded if item_data(upgraded)
    end

    @recipes.each do |_name, recipe|
      next unless match_inputs?(
        recipe[:inputs],
        item_ids
      )

      return recipe[:output]
    end

    nil
  end

  # -------------------------------------------------------------
  # Elemental Infusion
  # -------------------------------------------------------------

  def element_infuse(item_ids)
    if item_ids.include?("fire_orb")
      other = item_ids.find { |id| id != "fire_orb" }

      return nil unless other

      if other.start_with?("iron_sword")
        tier = extract_tier(other)
        return tier.zero? ? "fire_sword" : "fire_sword_#{tier}"
      end

      if other.start_with?("wooden_bow")
        tier = extract_tier(other)
        return tier.zero? ? "flame_bow" : "flame_bow_#{tier}"
      end

      if other.start_with?("spiked_club")
        tier = extract_tier(other)
        return tier.zero? ? "flame_club" : "flame_club_#{tier}"
      end
    end

    if item_ids.include?("water_orb")
      other = item_ids.find { |id| id != "water_orb" }

      return nil unless other

      if other.start_with?("iron_sword")
        tier = extract_tier(other)
        return tier.zero? ? "water_sword" : "water_sword_#{tier}"
      end

      if other.start_with?("wooden_bow")
        tier = extract_tier(other)
        return tier.zero? ? "water_bow" : "water_bow_#{tier}"
      end

      if other.start_with?("spiked_club")
        tier = extract_tier(other)
        return tier.zero? ? "water_staff" : "water_staff_#{tier}"
      end
    end

    nil
  end

  # -------------------------------------------------------------
  # Tier Helpers
  # -------------------------------------------------------------

  def extract_tier(id)
    id =~ /_(\d+)$/ ? Regexp.last_match(1).to_i : 0
  end

  def base_item(id)
    id.sub(/_\d+$/, "")
  end

  def upgrade_amount(id)
    return 1 if id == "upgrade_stone"

    if id =~ /^upgrade_stone_(\d+)$/
      Regexp.last_match(1).to_i
    else
      0
    end
  end

  def tier_up(id, amount)
    base = base_item(id)
    tier = extract_tier(id)

    new_tier = tier + amount

    "#{base}_#{new_tier}"
  end

  def next_tier(id)
    if id =~ /(.*)_(\d+)$/
      base = Regexp.last_match(1)
      tier = Regexp.last_match(2).to_i
      "#{base}_#{tier + 1}"
    else
      "#{id}_1"
    end
  end

  # -------------------------------------------------------------
  # Potion Upgrading
  # -------------------------------------------------------------

  def potion_upgrade(item_ids)
    return nil unless item_ids.size == 2

    a, b = item_ids

    return nil unless a == b

    base = base_item(a)

    return nil unless POTION_TYPES.include?(base)

    next_tier(a)
  end

  # -------------------------------------------------------------
  # Weapon Upgrading
  # -------------------------------------------------------------

  def auto_upgrade(item_ids)
    return nil unless item_ids.size == 2

    a, b = item_ids

    # Upgrade Stone + Upgrade Stone

    if a.start_with?("upgrade_stone") &&
       b.start_with?("upgrade_stone")

      return next_tier(a) if a == b

      return nil
    end

    if a.start_with?("upgrade_stone")
      stone = a
      weapon = b
    elsif b.start_with?("upgrade_stone")
      stone = b
      weapon = a
    else
      return nil
    end

    return nil unless UPGRADEABLE_TYPES.include?(
      base_item(weapon)
    )

    amount = upgrade_amount(stone)

    result = tier_up(
      weapon,
      amount
    )

    return result if item_data(result)

    nil
  end

  # -------------------------------------------------------------
  # Recipe Matching
  # -------------------------------------------------------------

  def match_inputs?(recipe_inputs, player_inputs)
    return false unless recipe_inputs.size ==
                        player_inputs.size

    needed = recipe_inputs.map(&:dup)
    have = player_inputs.map(&:dup)

    needed.each do |req|
      if req.start_with?("any_")
        type = req.sub("any_", "")

        match = have.find do |id|
          id.include?(type)
        end

        return false unless match

        have.delete(match)
      else
        return false unless have.include?(req)

        have.delete_at(
          have.index(req)
        )
      end
    end

    true
  end
end