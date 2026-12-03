require "gosu"
require_relative "rogue_map_generator"

class RogueMap
  attr_reader :width,
              :height,
              :tile_w,
              :tile_h,
              :tiles,
              :collision,
              :spawn_point

  TILE_SIZE = 16

  def initialize(width, height)
    @tile_w = TILE_SIZE
    @tile_h = TILE_SIZE

    generator = RogueMapGenerator.new(
      width,
      height
    )

    @width = width
    @height = height

    @tiles = generator.tiles
    @spawn_point = generator.spawn_point

    @tile_grid = {}
    @ground_tiles = []
    @above_tiles = []

    index_tiles

    build_collision

    load_tile_images
  end

  # -------------------------------------------------------------
  # Tile indexing
  # -------------------------------------------------------------

  def index_tiles
    @tiles.each do |tile|
      tx = tile.x / TILE_SIZE
      ty = tile.y / TILE_SIZE

      @tile_grid[[tx, ty]] = tile

      if tile.respond_to?(:above) && tile.above
        @above_tiles << tile
      else
        @ground_tiles << tile
      end
    end
  end

  # -------------------------------------------------------------
  # Collision
  # -------------------------------------------------------------

  def build_collision
    @collision = Array.new(@height) do
      Array.new(@width, false)
    end

    @tiles.each do |tile|
      tx = tile.x / TILE_SIZE
      ty = tile.y / TILE_SIZE

      @collision[ty][tx] = tile.solid
    end
  end

  # -------------------------------------------------------------
  # Load graphics
  # -------------------------------------------------------------

  def load_tile_images
    @tile_images = {
      "floor2" =>
        Gosu::Image.new(
          "assets/tilesets/floor1.png",
          retro: true
        ),

      "corridor" =>
        Gosu::Image.new(
          "assets/tilesets/floor1.png",
          retro: true
        ),

      "wall_cave" =>
        Gosu::Image.new(
          "assets/tilesets/wall_cave.png",
          retro: true
        )
    }
  end

  # -------------------------------------------------------------
  # Collision lookup
  # -------------------------------------------------------------

  def solid?(px, py)
    tx = (px / TILE_SIZE).floor
    ty = (py / TILE_SIZE).floor

    return true unless tx.between?(0, @width - 1)
    return true unless ty.between?(0, @height - 1)

    @collision[ty][tx]
  end

  # -------------------------------------------------------------
  # Fast tile lookup
  # -------------------------------------------------------------

  def tile_at_pixel(px, py)
    tx = (px / TILE_SIZE).floor
    ty = (py / TILE_SIZE).floor

    return nil unless tx.between?(0, @width - 1)
    return nil unless ty.between?(0, @height - 1)

    @tile_grid[[tx, ty]]
  end

  # -------------------------------------------------------------
  # Shared draw helper
  # -------------------------------------------------------------

  def draw_tile_group(
    tile_group,
    cam_x,
    cam_y,
    screen_w,
    screen_h
  )
    start_tx =
      [0, (cam_x / TILE_SIZE).floor - 1].max

    end_tx =
      [
        @width - 1,
        ((cam_x + screen_w) / TILE_SIZE).floor + 1
      ].min

    start_ty =
      [0, (cam_y / TILE_SIZE).floor - 1].max

    end_ty =
      [
        @height - 1,
        ((cam_y + screen_h) / TILE_SIZE).floor + 1
      ].min

    visible = {}

    tile_group.each do |tile|
      tx = tile.x / TILE_SIZE
      ty = tile.y / TILE_SIZE

      next unless tx.between?(start_tx, end_tx)
      next unless ty.between?(start_ty, end_ty)

      visible[[tx, ty]] = tile
    end

    visible.each_value do |tile|
      img = @tile_images[tile.kind]

      next unless img

      sx = tile.x - cam_x
      sy = tile.y - cam_y

      img.draw(
        sx.floor,
        sy.floor,
        0
      )
    end
  end

  # -------------------------------------------------------------
  # Ground layer draw
  # -------------------------------------------------------------

  def draw(
    cam_x,
    cam_y,
    screen_w,
    screen_h
  )
    draw_tile_group(
      @ground_tiles,
      cam_x,
      cam_y,
      screen_w,
      screen_h
    )
  end

  # -------------------------------------------------------------
  # Overlay layer draw
  # -------------------------------------------------------------

  def draw_above(
    cam_x,
    cam_y,
    screen_w,
    screen_h
  )
    draw_tile_group(
      @above_tiles,
      cam_x,
      cam_y,
      screen_w,
      screen_h
    )
  end

  # -------------------------------------------------------------
  # Random walkable tile
  # -------------------------------------------------------------

  def random_floor_tile
    loop do
      tile = @tiles.sample

      return {
        x: tile.x,
        y: tile.y
      } unless tile.solid
    end
  end
end