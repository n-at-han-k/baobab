# frozen_string_literal: true

# Baobab - disk usage analyzer
#
# Copyright (C) 2020 Stefano Facchini <stefano.facchini@gmail.com>
# Ruby port Copyright (C) 2024
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.

module Baobab
  class PathButton < Gtk::Button
    type_register

    def initialize(name, gicon, is_current_dir)
      super()

      min_chars = 7

      box = Gtk::Box.new(:horizontal, 6)

      @icon = Gtk::Image.new
      @icon.visible = false
      if gicon
        @icon.gicon = gicon
        @icon.visible = true
      end
      box.append(@icon)

      @label = Gtk::Label.new(name)
      @label.xalign = 0
      box.append(@label)

      set_child(box)
      tooltip_text = name

      unless is_current_dir
        @icon.add_css_class('dim-label')
        @label.add_css_class('dim-label')
      else
        min_chars = 4 * min_chars
        add_css_class('current-dir')
      end

      if name.length > min_chars * 1.5
        @label.width_chars = min_chars
        @label.ellipsize = :middle
      end
    end
  end

  class Pathbar < Gtk::Box
    type_register

    attr_accessor :on_item_activated
    attr_reader :location

    def initialize
      super(:horizontal, 0)

      @_location = nil
      @button_box = nil

      build_ui
    end

    def location=(value)
      @_location = value
      self.path = @_location.scanner.root
    end

    def location
      @_location
    end

    def path=(value)
      return if @_location.nil? || @_location.scanner.nil?

      clear

      path_tmp = value
      buttons = []
      is_current_dir = true

      loop do
        buttons.unshift(make_button(path_tmp, is_current_dir))
        path_tmp = path_tmp&.parent
        is_current_dir = false
        break if path_tmp.nil?
      end

      first_directory = true
      buttons.each do |button|
        box = Gtk::Box.new(:horizontal, 0)

        unless first_directory
          label = Gtk::Label.new(File::SEPARATOR)
          label.add_css_class('dim-label')
          box.append(label)
        end

        box.append(button)
        @button_box.append(box)
        first_directory = false
      end
    end

    private

    def build_ui
      scroll = Gtk::ScrolledWindow.new
      scroll.hexpand = true
      scroll.vscrollbar_policy = :never
      scroll.hscrollbar_policy = :automatic

      @button_box = Gtk::Box.new(:horizontal, 0)
      @button_box.valign = :center
      scroll.child = @button_box

      append(scroll)
    end

    def clear
      while (child = @button_box.first_child)
        @button_box.remove(child)
      end
    end

    def make_button(path, is_current_dir)
      if path.nil? || path.depth == 1
        label_text = @_location.name
        gicon = @_location.symbolic_icon
      else
        label_text = path.display_name
        gicon = nil
      end

      button = PathButton.new(label_text, gicon, is_current_dir)

      if path && !is_current_dir
        button.signal_connect('clicked') do
          @on_item_activated&.call(path)
        end
      end

      button
    end
  end
end
