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
  class RingschartItem < ChartItem
    attr_accessor :min_radius, :max_radius, :start_angle, :angle, :continued
  end

  class Ringschart < Chart
    type_register

    ITEM_BORDER_WIDTH = 1
    ITEM_MIN_ANGLE = 0.03
    EDGE_ANGLE = 0.004
    SUBTIP_TIMEOUT = 1000

    def initialize
      super
      @tips_timeout_id = nil
      @drawing_subtips = false
      @subtip_items = []
    end

    protected

    def create_new_chartitem
      RingschartItem.new
    end

    def post_draw(cr)
      return unless @drawing_subtips

      # Draw subtip items - simplified version
      @subtip_items.each do |item|
        # Subtip drawing logic would go here
      end
    end

    def draw_item(cr, item, highlighted)
      ringsitem = item

      if @drawing_subtips
        if @_highlighted_item && item.parent && item.parent == @_highlighted_item
          @subtip_items << item
        end
      end

      cr.set_line_width(ITEM_BORDER_WIDTH)

      allocation = allocation
      width = allocation.width
      height = allocation.height

      center_x = width / 2.0
      center_y = height / 2.0
      final_angle = ringsitem.start_angle + ringsitem.angle

      if item.depth == 0
        # Draw central disk with size label
        layout = create_pango_layout(GLib.format_size(item.results.size))

        if layout.pixel_size[0] < 2 * ringsitem.max_radius
          cr.move_to(center_x - layout.pixel_size[0] / 2, center_y - layout.pixel_size[1] / 2)
          # context.render_layout(cr, ...) - simplified
        end

        cr.arc(center_x, center_y, ringsitem.max_radius + 1, 0, 2 * Math::PI)
        cr.set_source_rgb(0.5, 0.5, 0.5) # Border color
        cr.stroke
      else
        fill_color = get_item_color(
          ringsitem.start_angle / Math::PI * 99,
          item.depth,
          highlighted
        )

        cr.arc(center_x, center_y, ringsitem.min_radius, ringsitem.start_angle, final_angle)
        cr.arc_negative(center_x, center_y, ringsitem.max_radius, final_angle, ringsitem.start_angle)
        cr.close_path

        cr.set_source_rgb(fill_color[:red], fill_color[:green], fill_color[:blue])
        cr.fill_preserve
        cr.set_source_rgb(0.95, 0.95, 0.95) # Background color
        cr.stroke

        if ringsitem.continued
          cr.set_source_rgb(0.5, 0.5, 0.5)
          cr.set_line_width(3)
          cr.arc(center_x, center_y, ringsitem.max_radius + 4,
                 ringsitem.start_angle + EDGE_ANGLE, final_angle - EDGE_ANGLE)
          cr.stroke
        end
      end
    end

    def calculate_item_geometry(item)
      ringsitem = item

      ringsitem.continued = false
      ringsitem.visible = false

      allocation = allocation
      width = allocation.width
      height = allocation.height

      # Padding calculation simplified
      padding = 10
      max_radius = [width / 2, height / 2].min - padding
      thickness = max_radius / (@max_depth + 1)

      if ringsitem.parent.nil?
        ringsitem.min_radius = 0
        ringsitem.max_radius = thickness
        ringsitem.start_angle = 0
        ringsitem.angle = 2 * Math::PI
      else
        parent = item.parent
        ringsitem.min_radius = ringsitem.depth * thickness

        return if ringsitem.depth > @max_depth

        ringsitem.max_radius = ringsitem.min_radius + thickness

        ringsitem.angle = parent.angle * ringsitem.rel_size / 100
        return if ringsitem.angle < ITEM_MIN_ANGLE

        ringsitem.start_angle = parent.start_angle + parent.angle * ringsitem.rel_start / 100
        ringsitem.continued = !ringsitem.results.empty? && ringsitem.depth == @max_depth
        parent.has_visible_children = true
      end

      ringsitem.visible = true
      get_item_rectangle(item)
    end

    def get_item_rectangle(item)
      ringsitem = item
      allocation = allocation
      width = allocation.width
      height = allocation.height

      cx = width / 2.0
      cy = height / 2.0

      r1 = ringsitem.min_radius
      r2 = ringsitem.max_radius
      a1 = ringsitem.start_angle
      a2 = ringsitem.start_angle + ringsitem.angle

      # Calculate bounding rectangle
      min_x = cx + [Math.cos(a1) * r1, Math.cos(a1) * r2,
                    Math.cos(a2) * r1, Math.cos(a2) * r2].min
      max_x = cx + [Math.cos(a1) * r1, Math.cos(a1) * r2,
                    Math.cos(a2) * r1, Math.cos(a2) * r2].max
      min_y = cy + [Math.sin(a1) * r1, Math.sin(a1) * r2,
                    Math.sin(a2) * r1, Math.sin(a2) * r2].min
      max_y = cy + [Math.sin(a1) * r1, Math.sin(a1) * r2,
                    Math.sin(a2) * r1, Math.sin(a2) * r2].max

      item.rect = Gdk::Rectangle.new(min_x.to_i, min_y.to_i,
                                     (max_x - min_x).to_i, (max_y - min_y).to_i)
    end

    def is_point_over_item(item, x, y)
      ringsitem = item

      allocation = allocation
      width = allocation.width
      height = allocation.height

      x -= width / 2.0
      y -= height / 2.0

      radius = Math.sqrt(x * x + y * y)
      angle = Math.atan2(y, x)
      angle += 2 * Math::PI if angle < 0

      radius >= ringsitem.min_radius &&
        radius <= ringsitem.max_radius &&
        angle >= ringsitem.start_angle &&
        angle <= ringsitem.start_angle + ringsitem.angle
    end

    def can_zoom_out
      @max_depth < MAX_DEPTH
    end

    def can_zoom_in
      @max_depth > MIN_DEPTH
    end
  end
end
