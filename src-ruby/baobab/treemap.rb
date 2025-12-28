# frozen_string_literal: true

# Baobab - disk usage analyzer
#
# Copyright (C) 2008  Igalia
# Copyright (C) 2013  Stefano Facchini <stefano.facchini@gmail.com>
# Ruby port Copyright (C) 2024
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.

module Baobab
  class TreemapItem < ChartItem
    attr_accessor :cr_rect
  end

  class Treemap < Chart
    type_register

    ITEM_BORDER_WIDTH = 1
    ITEM_PADDING = 6
    ITEM_TEXT_PADDING = 3
    ITEM_MIN_WIDTH = 3
    ITEM_MIN_HEIGHT = 3

    def initialize
      super
      @max_visible_depth = 0
      @more_visible_children = false
    end

    protected

    def create_new_chartitem
      item = TreemapItem.new
      item.cr_rect = { x: 0, y: 0, width: 0, height: 0 }
      item
    end

    def draw_item(cr, item, highlighted)
      rect = item.cr_rect
      allocation = allocation
      alloc_width = allocation.width
      alloc_height = allocation.height

      if item.depth.odd?
        fill_color = get_item_color(rect[:x].to_f / alloc_width * 200, item.depth, highlighted)
        width = rect[:width] - ITEM_PADDING
        height = rect[:height]
      else
        fill_color = get_item_color(rect[:y].to_f / alloc_height * 200, item.depth, highlighted)
        width = rect[:width]
        height = rect[:height] - ITEM_PADDING
      end

      draw_rectangle(cr, rect[:x], rect[:y], width, height,
                     fill_color, item.results.display_name, !item.has_visible_children)
    end

    def calculate_item_geometry(item)
      treemapitem = item

      if item.depth == 0
        @max_visible_depth = 0
        @more_visible_children = false
      end

      item.visible = false

      if item.parent.nil?
        allocation = allocation
        p_area = {
          x: -ITEM_PADDING / 2,
          y: -ITEM_PADDING / 2,
          width: allocation.width + ITEM_PADDING * 2,
          height: allocation.height + ITEM_PADDING * 2
        }
      else
        p_area = item.parent.cr_rect
      end

      if item.depth.odd?
        width = p_area[:width] - ITEM_PADDING
        treemapitem.cr_rect = {
          x: p_area[:x] + (item.rel_start * width / 100) + ITEM_PADDING,
          y: p_area[:y] + ITEM_PADDING,
          width: width * item.rel_size / 100,
          height: p_area[:height] - ITEM_PADDING * 3
        }
      else
        height = p_area[:height] - ITEM_PADDING
        treemapitem.cr_rect = {
          x: p_area[:x] + ITEM_PADDING,
          y: p_area[:y] + (item.rel_start * height / 100) + ITEM_PADDING,
          width: p_area[:width] - ITEM_PADDING * 3,
          height: height * item.rel_size / 100
        }
      end

      return if treemapitem.cr_rect[:width] - ITEM_PADDING < ITEM_MIN_WIDTH
      return if treemapitem.cr_rect[:height] - ITEM_PADDING < ITEM_MIN_HEIGHT

      # Round to avoid blurry lines
      treemapitem.cr_rect[:x] = treemapitem.cr_rect[:x].floor + 0.5
      treemapitem.cr_rect[:y] = treemapitem.cr_rect[:y].floor + 0.5
      treemapitem.cr_rect[:width] = treemapitem.cr_rect[:width].floor
      treemapitem.cr_rect[:height] = treemapitem.cr_rect[:height].floor

      item.visible = true
      item.parent.has_visible_children = true if item.parent

      get_item_rectangle(item)

      if item.depth == @max_depth + 1
        @more_visible_children = true
      else
        @max_visible_depth = [@max_visible_depth, item.depth].max
      end
    end

    def get_item_rectangle(item)
      crect = item.cr_rect

      x = crect[:x].to_i
      y = crect[:y].to_i

      if item.depth.odd?
        width = crect[:width].to_i - ITEM_PADDING
        height = crect[:height].to_i
      else
        width = crect[:width].to_i
        height = crect[:height].to_i - ITEM_PADDING
      end

      item.rect = Gdk::Rectangle.new(x, y, width, height)
    end

    def is_point_over_item(item, x, y)
      rect = item.rect
      x >= rect.x && x <= rect.x + rect.width &&
        y >= rect.y && y <= rect.y + rect.height
    end

    def can_zoom_out
      @max_depth < MAX_DEPTH && @more_visible_children
    end

    def can_zoom_in
      @max_visible_depth > 1
    end

    private

    def draw_rectangle(cr, x, y, width, height, fill_color, text, show_text)
      border = ITEM_BORDER_WIDTH

      cr.set_line_width(border)
      cr.rectangle(x + border, y + border, width - border * 2, height - border * 2)
      cr.set_source_rgb(fill_color[:red], fill_color[:green], fill_color[:blue])
      cr.fill

      # Draw border
      cr.rectangle(x + 0.5, y + 0.5, width - 1, height - 1)
      cr.set_source_rgb(0.3, 0.3, 0.3)
      cr.stroke

      return unless show_text

      layout = create_pango_layout(text)
      rect_width, rect_height = layout.pixel_size

      if rect_width + ITEM_TEXT_PADDING * 2 <= width &&
         rect_height + ITEM_TEXT_PADDING * 2 <= height
        cr.move_to(x + width / 2 - rect_width / 2, y + height / 2 - rect_height / 2)
        cr.set_source_rgb(0, 0, 0)
        cr.show_pango_layout(layout)
      end
    end
  end
end
