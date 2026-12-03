require "json"
require "rexml/document"

class Map
  attr_reader :width,
              :height,
              :tile_w,
              :tile_h,
              :collision,
              :objects,
              :doors,
              :door_instances

  def initialize(json_path)
    data = JSON.parse(File.read(json_path))

    @width  = data["width"]
    @height = data["height"]

    @tile_w = data["tilewidth"] || 16
    @tile_h = data["tileheight"] || 16

    @layers = data["layers"]

    @collision = Array.new(@height) do
      Array.new(@width, false)
    end

    @objects = []
    @doors = []
    @door_instances = []

    @tilesets = []

    load_tilesets(json_path, data)
    preprocess_tile_layers
    parse_object_layers
    instantiate_doors
  end

  # ----------------------------------------------------
  # Load tilesets (supports TSX)
  # ----------------------------------------------------

  def load_tilesets(json_path, data)
    data["tilesets"].each do |ts|
      first_gid = ts["firstgid"]

      img_path =
        if ts["source"]
          tsx_path = File.join(
            File.dirname(json_path),
            ts["source"]
          )

          raise "TSX file not found: #{tsx_path}" unless File.exist?(tsx_path)

          xml = REXML::Document.new(
            File.read(tsx_path)
          )

          image_node = xml.elements["tileset/image"]

          raise "No <image> tag found in TSX: #{tsx_path}" unless image_node

          image_node.attributes["source"]
        else
          ts["image"]
        end

      full_path =
        if File.exist?("assets/tilesets/#{img_path}")
          "assets/tilesets/#{img_path}"
        elsif File.exist?("assets/tiles/#{img_path}")
          "assets/tiles/#{img_path}"
        else
          raise "Tileset image not found: #{img_path}"
        end

      tiles = Gosu::Image.load_tiles(
        full_path,
        @tile_w,
        @tile_h,
        retro: true,
        tileable: true
      )

      @tilesets << {
        first_gid: first_gid,
        last_gid: first_gid + tiles.length - 1,
        tiles: tiles
      }
    end
  end

  # ----------------------------------------------------
  # Build render layers
  # ----------------------------------------------------

  def preprocess_tile_layers
    @render_layers = []
    @above_layers  = []

    @layers.each do |layer|
      next unless layer["type"] == "tilelayer"

      if layer["name"].downcase.include?("collision")
        layer["data"].each_with_index do |raw_gid, i|
          gid = raw_gid & 0x0FFFFFFF

          if gid != 0
            @collision[i / @width][i % @width] = true
          end
        end

        next
      end

      tiles = []

      layer["data"].each_with_index do |raw_gid, i|
        next if raw_gid == 0

        gid = raw_gid & 0x0FFFFFFF

        ts = resolve_tileset(gid)
        next unless ts

        tile_x = (i % @width) * @tile_w
        tile_y = (i / @width) * @tile_h

        tiles << {
          gid: gid,
          tileset: ts,
          x: tile_x,
          y: tile_y
        }
      end

      layer_data = {
        tiles: tiles,
        opacity: layer["opacity"] || 1.0
      }

      if layer["name"].downcase.include?("above")
        @above_layers << layer_data
      else
        @render_layers << layer_data
      end
    end
  end

  # ----------------------------------------------------
  # Parse object layers
  # ----------------------------------------------------

  def parse_object_layers
    @layers.each do |layer|
      next unless layer["type"] == "objectgroup"

      layer["objects"].each do |obj|
        props = {}

        obj["properties"]&.each do |p|
          props[p["name"]] = p["value"]
        end

        raw_type =
          if obj["type"] && obj["type"] != ""
            obj["type"]
          elsif obj["class"] && obj["class"] != ""
            obj["class"]
          elsif obj["name"] && obj["name"] != ""
            obj["name"]
          elsif props["type"]
            props["type"]
          else
            ""
          end

        ox = obj["x"] + (obj["width"] || 0) / 2
        oy = obj["y"] + (obj["height"] || 0) / 2

        @objects << {
          name: (obj["name"] || "").downcase,
          type: raw_type.downcase,
          x: ox,
          y: oy,
          props: props
        }
      end
    end

    @doors = @objects.select do |o|
      o[:type] == "door"
    end
  end

  # ----------------------------------------------------
  # Spawn door objects
  # ----------------------------------------------------

  def instantiate_doors
    @door_instances = @doors.map do |d|
      Door.new(
        d[:x],
        d[:y],
        d[:props]["key_id"]
      )
    end
  end

  # ----------------------------------------------------
  # Tileset lookup
  # ----------------------------------------------------

  def resolve_tileset(gid)
    @tilesets.find do |ts|
      gid >= ts[:first_gid] &&
        gid <= ts[:last_gid]
    end
  end

  # ----------------------------------------------------
  # Collision
  # ----------------------------------------------------

  def solid?(px, py)
    tx = (px / @tile_w).floor
    ty = (py / @tile_h).floor

    return true unless tx.between?(0, @width - 1)
    return true unless ty.between?(0, @height - 1)

    @collision[ty][tx]
  end

  # ----------------------------------------------------
  # Shared renderer
  # ----------------------------------------------------

  def draw_layer_group(
    layers,
    cam_x,
    cam_y,
    screen_w,
    screen_h
  )
    cam_x = cam_x.to_i
    cam_y = cam_y.to_i

    layers.each do |layer|
      alpha = (layer[:opacity] * 255).to_i

      color = Gosu::Color.rgba(
        255,
        255,
        255,
        alpha
      )

      layer[:tiles].each do |t|
        sx = (t[:x] - cam_x).to_i
        sy = (t[:y] - cam_y).to_i

        next if sx < -@tile_w
        next if sx > screen_w

        next if sy < -@tile_h
        next if sy > screen_h

        index = t[:gid] - t[:tileset][:first_gid]

        tile = t[:tileset][:tiles][index]

        next unless tile

        tile.draw(
          sx,
          sy,
          0,
          1,
          1,
          color
        )
      end
    end
  end

  # ----------------------------------------------------
  # Draw ground/decorations
  # ----------------------------------------------------

  def draw(
    cam_x,
    cam_y,
    screen_w,
    screen_h
  )
    draw_layer_group(
      @render_layers,
      cam_x,
      cam_y,
      screen_w,
      screen_h
    )
  end

  # ----------------------------------------------------
  # Draw AbovePlayer layers
  # ----------------------------------------------------

  def draw_above(
    cam_x,
    cam_y,
    screen_w,
    screen_h
  )
    draw_layer_group(
      @above_layers,
      cam_x,
      cam_y,
      screen_w,
      screen_h
    )
  end

  # ----------------------------------------------------
  # Get objects of a specific type
  # ----------------------------------------------------

  def objects_of(type)
    type = type.downcase

    @objects.select do |o|
      o[:type] == type
    end
  end
end