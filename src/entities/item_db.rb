require "json"
require_relative "item"

ITEM_DB = {}

raw = JSON.parse(File.read("src/entities/items.json"))

raw.each do |id, data|
  ITEM_DB[id] = data
end

# -------------------------------------------------------------
# Fetch item data
# Generates tiered items automatically if needed
# -------------------------------------------------------------

def item_data(id)
  return ITEM_DB[id] if ITEM_DB[id]

  if id =~ /(.*)_(\d+)$/
    base = Regexp.last_match(1)
    tier = Regexp.last_match(2).to_i

    base_item = ITEM_DB[base]
    return nil unless base_item

    new_item = Marshal.load(Marshal.dump(base_item))

    new_item["name"] =
      "#{base_item['name']} +#{tier}"

    new_item["atk"] =
      base_item["atk"] + (tier * 8) if base_item["atk"]

    new_item["def"] =
      base_item["def"] + (tier * 4) if base_item["def"]

    new_item["durability"] =
      base_item["durability"] + (tier * 20) if base_item["durability"]

    new_item["heal"] =
      base_item["heal"] + (tier * 20) if base_item["heal"]

    new_item["value"] =
      base_item["value"] + (tier * 10) if base_item["value"]

    ITEM_DB[id] = new_item
  end

  ITEM_DB[id]
end