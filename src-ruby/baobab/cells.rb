# frozen_string_literal: true

# Baobab - disk usage analyzer
#
# Copyright (C) 2012  Ryan Lortie <desrt@desrt.ca>
# Copyright (C) 2024 Adrien Plazas <aplazas@gnome.org>
# Ruby port Copyright (C) 2024
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.

module Baobab
  # Helper methods for formatting
  module CellRenderers
    def self.format_items(items)
      return '' if items < 0

      if items == 1
        _('%d item') % items
      else
        _('%d items') % items
      end
    end

    def self.format_time_approximate(time)
      return _('Unknown') if time == 0

      dt = Time.at(time)
      now = Time.now
      ts = now - dt

      if ts < 86_400 # Less than a day
        _('Today')
      elsif ts < 31 * 86_400 # Less than a month
        days = (ts / 86_400).to_i
        days == 1 ? _('%lu day') % days : _('%lu days') % days
      elsif ts < 365 * 86_400 # Less than a year
        months = (ts / (31 * 86_400)).to_i
        months == 1 ? _('%lu month') % months : _('%lu months') % months
      else
        years = (ts / (365 * 86_400)).to_i
        years == 1 ? _('%lu year') % years : _('%lu years') % years
      end
    end
  end

  class FileCell < Gtk::Box
    type_register

    attr_accessor :item, :list_row

    def initialize
      super(:horizontal, 6)

      @item = nil
      @list_row = nil

      @expander = Gtk::TreeExpander.new
      @icon = Gtk::Image.new
      @icon.icon_name = 'folder-symbolic'
      @label = Gtk::Label.new
      @label.xalign = 0
      @label.ellipsize = :end

      name_box = Gtk::Box.new(:horizontal, 6)
      name_box.append(@icon)
      name_box.append(@label)

      @expander.child = name_box
      append(@expander)

      bind_properties
    end

    private

    def bind_properties
      # In a real implementation, we'd bind to @item properties
    end

    def item=(value)
      @item = value
      update_display
    end

    def update_display
      return unless @item

      @label.label = @item.display_name || ''

      if @item.file_type == Gio::FileType::DIRECTORY
        @icon.icon_name = 'folder-symbolic'
      else
        @icon.icon_name = 'text-x-generic-symbolic'
      end

      @expander.list_row = @list_row if @list_row
    end
  end

  class FolderCell < Gtk::Box
    type_register

    attr_accessor :item

    def initialize
      super(:horizontal, 6)

      @item = nil

      @icon = Gtk::Image.new
      @icon.icon_name = 'folder-symbolic'
      @label = Gtk::Label.new
      @label.xalign = 0
      @label.ellipsize = :end
      @label.hexpand = true

      append(@icon)
      append(@label)
    end

    def item=(value)
      @item = value
      update_display
    end

    private

    def update_display
      return unless @item

      @label.label = @item.display_name || ''
    end
  end

  class SizeCell < Gtk::Box
    type_register

    attr_accessor :item

    def initialize
      super(:horizontal, 0)

      @item = nil

      @progress = Gtk::LevelBar.new
      @progress.width_request = 70
      @progress.valign = :center
      @progress.max_value = 1.0

      @label = Gtk::Label.new
      @label.xalign = 1
      @label.width_chars = 8

      append(@progress)
      append(@label)
    end

    def item=(value)
      @item = value
      update_display
    end

    private

    def update_display
      return unless @item
      return if @item.state == Scanner::State::ERROR

      @label.label = GLib.format_size(@item.size)
      @progress.value = @item.fraction
    end
  end

  class ContentsCell < Gtk::Box
    type_register

    attr_accessor :item

    def initialize
      super(:horizontal, 0)

      @item = nil

      @label = Gtk::Label.new
      @label.xalign = 1

      append(@label)
    end

    def item=(value)
      @item = value
      update_display
    end

    private

    def update_display
      return unless @item
      return if @item.elements < 0 || @item.state == Scanner::State::ERROR

      @label.label = CellRenderers.format_items(@item.elements)
    end
  end

  class TimeModifiedCell < Gtk::Box
    type_register

    attr_accessor :item

    def initialize
      super(:horizontal, 0)

      @item = nil

      @label = Gtk::Label.new
      @label.xalign = 1
      @label.add_css_class('dim-label')

      append(@label)
    end

    def item=(value)
      @item = value
      update_display
    end

    private

    def update_display
      return unless @item

      @label.label = CellRenderers.format_time_approximate(@item.time_modified)
    end
  end

  class ProgressCell < Gtk::Box
    type_register

    attr_accessor :item

    def initialize
      super(:horizontal, 6)

      @item = nil

      @progress = Gtk::LevelBar.new
      @progress.hexpand = true
      @progress.valign = :center
      @progress.max_value = 1.0

      append(@progress)
    end

    def item=(value)
      @item = value
      update_display
    end

    private

    def update_display
      return unless @item

      @progress.value = @item.fraction
    end
  end

  class NameCell < Gtk::Box
    type_register

    attr_accessor :item

    def initialize
      super(:horizontal, 6)

      @item = nil

      @icon = Gtk::Image.new
      @icon.icon_name = 'folder-symbolic'
      @icon.add_css_class('dim-label')

      @label = Gtk::Label.new
      @label.xalign = 0
      @label.ellipsize = :middle
      @label.hexpand = true

      append(@icon)
      append(@label)
    end

    def item=(value)
      @item = value
      update_display
    end

    private

    def update_display
      return unless @item

      @label.label = @item.display_name || ''

      if @item.file_type == Gio::FileType::DIRECTORY
        @icon.icon_name = 'folder-symbolic'
      else
        @icon.icon_name = 'text-x-generic-symbolic'
      end
    end
  end
end
