# frozen_string_literal: true

# Baobab - disk usage analyzer
#
# Copyright (C) 2006, 2007, 2008  Igalia
# Copyright (C) 2013  Stefano Facchini <stefano.facchini@gmail.com>
# Ruby port Copyright (C) 2024
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.

module Baobab
  class ChartItem
    attr_accessor :depth, :rel_start, :rel_size, :results
    attr_accessor :visible, :has_visible_children, :rect, :parent
  end

  class Chart < Gtk::DrawingArea
    type_register

    MAX_DEPTH = 5
    MIN_DEPTH = 1
    NUM_COLORS = 6

    signal_new('item-activated', GLib::Signal::RUN_LAST, nil, nil, Scanner::Results)

    attr_accessor :location, :max_depth, :tree_root, :highlighted_item
    attr_reader :model

    def initialize
      super()

      @model_changed = false
      @context_menu = nil
      @items = []
      @popover_item = nil
      @_location = nil
      @max_depth = MAX_DEPTH
      @_model = nil
      @_root = nil
      @_highlighted_item = nil

      @chart_colors = [
        parse_color('#e01b24'),
        parse_color('#ff7800'),
        parse_color('#f6d32d'),
        parse_color('#33d17a'),
        parse_color('#3584e4'),
        parse_color('#9141ac')
      ]

      setup_controllers
      setup_actions
      build_context_menu
      set_draw_func(method(:draw_func))
    end

    def location=(value)
      @_location = value
      self.model = @_location.scanner.root.create_tree_model
      # Bind max_depth property
    end

    def location
      @_location
    end

    def tree_root=(value)
      return if @_model.nil?
      return if @_root == value

      @_root = value
      @_highlighted_item = nil
      queue_draw
    end

    def tree_root
      return @_root if @_root

      @_location&.scanner&.root
    end

    def highlighted_item=(value)
      return if @_highlighted_item == value

      queue_draw if @_highlighted_item
      queue_draw if value
      @_highlighted_item = value
    end

    def highlighted_item
      @_highlighted_item
    end

    protected

    def model=(value)
      return if @_model == value

      @_model = value
      @model_changed = true
      @_root = nil
      queue_draw
    end

    def model
      @_model
    end

    def create_new_chartitem
      ChartItem.new
    end

    def draw_item(_cr, _item, _highlighted)
      raise NotImplementedError
    end

    def calculate_item_geometry(_item)
      raise NotImplementedError
    end

    def is_point_over_item(_item, _x, _y)
      raise NotImplementedError
    end

    def get_item_rectangle(_item)
      raise NotImplementedError
    end

    def can_zoom_in
      raise NotImplementedError
    end

    def can_zoom_out
      raise NotImplementedError
    end

    def post_draw(_cr)
      # Override in subclasses
    end

    def get_item_color(rel_position, depth, highlighted)
      intensity = 1.0 - ((depth - 1) * 0.3 / MAX_DEPTH)

      if depth == 0
        color = parse_color('#d3d6d1')
      else
        color_number = (rel_position / (100.0 / 3)).to_i
        next_color_number = (color_number + 1) % NUM_COLORS

        color_a = @chart_colors[color_number]
        color_b = @chart_colors[next_color_number]

        percentage = (rel_position - color_number * 100.0 / 3) / (100.0 / 3)
        color = interpolate_colors(color_a, color_b, percentage)

        color[:red] *= intensity
        color[:green] *= intensity
        color[:blue] *= intensity
      end

      if highlighted
        if depth == 0
          color = parse_color('#e0e2dd')
        else
          maximum = [color[:red], color[:green], color[:blue]].max
          color[:red] /= maximum
          color[:green] /= maximum
          color[:blue] /= maximum
        end
      end

      color
    end

    private

    def parse_color(hex)
      rgba = Gdk::RGBA.new
      rgba.parse(hex)
      { red: rgba.red, green: rgba.green, blue: rgba.blue, alpha: rgba.alpha }
    end

    def interpolate_colors(color_a, color_b, percentage)
      {
        red: color_a[:red] - (color_a[:red] - color_b[:red]) * percentage,
        green: color_a[:green] - (color_a[:green] - color_b[:green]) * percentage,
        blue: color_a[:blue] - (color_a[:blue] - color_b[:blue]) * percentage,
        alpha: 1.0
      }
    end

    def setup_controllers
      # Scroll controller
      scroll_controller = Gtk::EventControllerScroll.new(
        Gtk::EventControllerScrollFlags::BOTH_AXES
      )
      scroll_controller.signal_connect('scroll') { |_, dx, dy| on_scroll(dx, dy) }
      add_controller(scroll_controller)

      # Motion controller
      motion_controller = Gtk::EventControllerMotion.new
      motion_controller.signal_connect('motion') { |_, x, y| on_motion(x, y) }
      motion_controller.signal_connect('enter') { |_, x, y| on_enter(x, y) }
      add_controller(motion_controller)

      # Primary click gesture
      primary_click = Gtk::GestureClick.new
      primary_click.button = Gdk::BUTTON_PRIMARY
      primary_click.signal_connect('pressed') { |_, _, x, y| on_primary_click(x, y) }
      add_controller(primary_click)

      # Secondary click gesture
      secondary_click = Gtk::GestureClick.new
      secondary_click.button = Gdk::BUTTON_SECONDARY
      secondary_click.signal_connect('pressed') { |_, _, x, y| show_popover_at(x.to_i, y.to_i) }
      add_controller(secondary_click)

      # Middle click gesture
      middle_click = Gtk::GestureClick.new
      middle_click.button = Gdk::BUTTON_MIDDLE
      middle_click.signal_connect('pressed') { move_up_root }
      add_controller(middle_click)
    end

    def setup_actions
      @action_group = Gio::SimpleActionGroup.new

      open_action = Gio::SimpleAction.new('open-file', nil)
      open_action.signal_connect('activate') { open_file }
      @action_group.add_action(open_action)

      copy_action = Gio::SimpleAction.new('copy-path', nil)
      copy_action.signal_connect('activate') { copy_path }
      @action_group.add_action(copy_action)

      trash_action = Gio::SimpleAction.new('trash-file', nil)
      trash_action.signal_connect('activate') { trash_file }
      @action_group.add_action(trash_action)

      move_up_action = Gio::SimpleAction.new('move-up', nil)
      move_up_action.signal_connect('activate') { move_up_root }
      @action_group.add_action(move_up_action)

      zoom_in_action = Gio::SimpleAction.new('zoom-in', nil)
      zoom_in_action.signal_connect('activate') { zoom_in }
      @action_group.add_action(zoom_in_action)

      zoom_out_action = Gio::SimpleAction.new('zoom-out', nil)
      zoom_out_action.signal_connect('activate') { zoom_out }
      @action_group.add_action(zoom_out_action)

      insert_action_group('chart', @action_group)
    end

    def build_context_menu
      menu = Gio::Menu.new
      menu.append(_('Open'), 'chart.open-file')
      menu.append(_('Copy Path'), 'chart.copy-path')
      menu.append(_('Move to Trash'), 'chart.trash-file')

      section = Gio::Menu.new
      section.append(_('Move Up'), 'chart.move-up')
      section.append(_('Zoom In'), 'chart.zoom-in')
      section.append(_('Zoom Out'), 'chart.zoom-out')
      menu.append_section(nil, section)

      @context_menu = Gtk::PopoverMenu.new_from_model(menu)
      @context_menu.parent = self
      @context_menu.position = :bottom
    end

    def on_scroll(dx, dy)
      if dx > 0.0 || dy < 0.0
        zoom_out
        true
      elsif dx < 0.0 || dy > 0.0
        zoom_in
        true
      else
        false
      end
    end

    def on_motion(x, y)
      self.has_tooltip = highlight_item_at_point(x, y)
    end

    def on_enter(x, y)
      self.has_tooltip = highlight_item_at_point(x, y) unless @context_menu&.visible?
    end

    def on_primary_click(x, y)
      if highlight_item_at_point(x, y)
        if tree_root == @_highlighted_item.results
          move_up_root
        else
          signal_emit('item-activated', @_highlighted_item.results)
        end
      end
    end

    def highlight_item_at_point(x, y)
      @items.reverse_each do |item|
        if item.visible && is_point_over_item(item, x, y)
          self.highlighted_item = item
          return true
        end
      end

      self.highlighted_item = nil
      false
    end

    def add_item(depth, rel_start, rel_size, results)
      item = create_new_chartitem
      item.depth = depth
      item.rel_start = rel_start
      item.rel_size = rel_size
      item.visible = false
      item.has_visible_children = false
      item.results = results
      item.parent = nil

      @items.unshift(item)
      @items.first
    end

    def get_items(root_path)
      @items = []

      if root_path.nil?
        @model_changed = false
        return
      end

      node = add_item(0, 0, 100, root_path)
      index = 0

      while index < @items.length
        item = @items[index]

        calculate_item_geometry(item)

        unless item.visible
          index += 1
          next
        end

        if !item.results.empty? && item.depth < @max_depth + 1
          rel_start = 0
          children = item.results.children_list_store.to_a
          children.sort_by! { |c| -c.size }

          children.each do |child_iter|
            child = add_item(item.depth + 1, rel_start, child_iter.percent, child_iter)
            child.parent = item
            rel_start += child_iter.percent
          end
        end

        index += 1
      end

      @items.reverse!
      @model_changed = false
    end

    def draw_chart(cr)
      cr.save

      @items.each do |item|
        next unless item.visible && item.depth <= @max_depth

        highlighted = item == @_highlighted_item
        draw_item(cr, item, highlighted)
      end

      cr.restore
      post_draw(cr)
    end

    def draw_func(_da, cr, _width, _height)
      return unless @_model

      if @model_changed || @items.empty?
        get_items(tree_root)
      else
        current_path = @items.first&.results
        get_items(tree_root) if tree_root != current_path
      end

      draw_chart(cr)
    end

    def open_file
      root.open_item(@popover_item.results) if @popover_item
    end

    def copy_path
      root.copy_path(@popover_item.results) if @popover_item
    end

    def trash_file
      root.trash_file(@popover_item.results) if @popover_item
    end

    def can_move_up_root
      tree_root&.parent != nil
    end

    def move_up_root
      return unless tree_root&.parent

      self.tree_root = tree_root.parent
      signal_emit('item-activated', tree_root)
    end

    def zoom_in
      @max_depth -= 1 if can_zoom_in
      queue_draw
    end

    def zoom_out
      @max_depth += 1 if can_zoom_out
      queue_draw
    end

    def show_popover_at(x, y)
      enable = @_highlighted_item != nil
      @popover_item = @_highlighted_item

      @action_group.lookup_action('open-file')&.enabled = enable
      @action_group.lookup_action('copy-path')&.enabled = enable
      @action_group.lookup_action('trash-file')&.enabled = enable
      @action_group.lookup_action('move-up')&.enabled = can_move_up_root
      @action_group.lookup_action('zoom-in')&.enabled = can_zoom_in
      @action_group.lookup_action('zoom-out')&.enabled = can_zoom_out

      rect = Gdk::Rectangle.new(x, y, 0, 0)
      @context_menu.pointing_to = rect
      @context_menu.popup
    end
  end
end
