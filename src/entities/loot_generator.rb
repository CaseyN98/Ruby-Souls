# src/systems/loot_generator.rb

require "json"

class LootGenerator
  LOOT_POOLS = JSON.parse(
    File.read("src/entities/loot_pools.json")
  )

  def self.roll(pool_id)
    pool = LOOT_POOLS[pool_id]

    return [] unless pool

    drops = []

    pool.each do |entry|
      chance = entry["chance"].to_i

      if rand(100) < chance
        drops << entry["item"]
      end
    end

    drops
  end
end