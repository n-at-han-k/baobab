# frozen_string_literal: true

# Baobab - disk usage analyzer
#
# Copyright (C) 2012  Paolo Borelli <pborelli@gnome.org>
# Ruby port Copyright (C) 2024
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.

module Baobab
  class LocationRow < Gtk::ListBoxRow
    type_register

    def initialize(location)
      super()
      @location = location

      build_ui
      update_fs_usage_info

      @location.on_changed = -> { update_fs_usage_info }
    end

    attr_reader :location

    private

    def build_ui
      box = Gtk::Box.new(:horizontal, 12)
      box.margin_top = 12
      box.margin_bottom = 12
      box.margin_start = 12
      box.margin_end = 12

      @image = Gtk::Image.new
      @image.icon_size = :large
      @image.gicon = @location.symbolic_icon if @location.symbolic_icon
      box.append(@image)

      info_box = Gtk::Box.new(:vertical, 4)
      info_box.hexpand = true

      @name_label = Gtk::Label.new
      @name_label.use_markup = true
      escaped = GLib.markup_escape_text(@location.name || '')
      @name_label.label = "<b>#{escaped}</b>"
      @name_label.xalign = 0
      info_box.append(@name_label)

      @path_label = Gtk::Label.new
      @path_label.xalign = 0
      @path_label.add_css_class('dim-label')
      if @location.file
        @path_label.label = GLib.markup_escape_text(@location.file.parse_name)
        @path_label.ellipsize = @location.is_remote ? :end : :start
      else
        @path_label.visible = false
      end
      info_box.append(@path_label)

      box.append(info_box)

      usage_box = Gtk::Box.new(:vertical, 4)
      usage_box.valign = :center

      @available_label = Gtk::Label.new
      @available_label.xalign = 1
      usage_box.append(@available_label)

      @total_size_label = Gtk::Label.new
      @total_size_label.xalign = 1
      @total_size_label.add_css_class('dim-label')
      usage_box.append(@total_size_label)

      @usage_bar = Gtk::LevelBar.new
      @usage_bar.width_request = 100
      @usage_bar.visible = false
      usage_box.append(@usage_bar)

      box.append(usage_box)

      set_child(box)
    end

    def update_fs_usage_info
      @total_size_label.visible = false

      if @location.volume || @location.mount || @location.is_main_volume
        if @location.size
          @total_size_label.label = _('%s Total') % GLib.format_size(@location.size)
          @total_size_label.visible = true

          if @location.used
            actually_used = @location.used + (@location.reserved || 0)
            @available_label.label = _('%s Available') % GLib.format_size(@location.size - actually_used)

            @usage_bar.max_value = @location.size
            @usage_bar.add_offset_value(Gtk::LEVEL_BAR_OFFSET_LOW, 0.9 * @location.size)
            @usage_bar.value = actually_used
            @usage_bar.visible = true
          else
            @available_label.label = _('Unknown')
          end
        elsif @location.used
          @available_label.label = _('%s Used') % GLib.format_size(@location.used)
        elsif @location.volume && @location.mount.nil? && @location.volume.can_mount?
          @available_label.label = _('Unmounted')
        end
      end
    end
  end

  class LocationList < Gtk::Box
    type_register

    MAX_RECENT_LOCATIONS = 5

    attr_accessor :on_location_activated

    def initialize
      super(:vertical, 0)

      @locations = []
      @monitor = Gio::VolumeMonitor.get

      build_ui
      connect_signals
      populate
      queue_query_fs_usage

      GLib::Timeout.add_seconds(2) do
        queue_query_fs_usage
        true
      end
    end

    def add_location(location)
      return if location.file.nil?

      # Add to recent files
      recent_manager = Gtk::RecentManager.default
      data = Gtk::RecentData.new
      data.mime_type = 'inode/directory'
      data.app_name = GLib.application_name
      data.app_exec = "#{GLib.prgname} %u"
      data.groups = ['baobab']

      recent_manager.add_full(location.file.uri, data)

      clear_recent(false)
      populate_recent
      update
    end

    def clear_recent(remove_from_recent_manager = true)
      @locations.reject! do |loc|
        if loc.is_recent
          if remove_from_recent_manager
            begin
              Gtk::RecentManager.default.remove_item(loc.file.uri)
            rescue
              # Ignore errors
            end
          end
          true
        else
          false
        end
      end
      update
    end

    private

    def build_ui
      scroll = Gtk::ScrolledWindow.new
      scroll.vexpand = true
      scroll.hscrollbar_policy = :never

      content_box = Gtk::Box.new(:vertical, 24)
      content_box.margin_top = 24
      content_box.margin_bottom = 24
      content_box.margin_start = 24
      content_box.margin_end = 24

      # Local devices group
      local_group = Gtk::Box.new(:vertical, 12)
      local_label = Gtk::Label.new
      local_label.use_markup = true
      local_label.label = "<b>#{_('Devices & Locations')}</b>"
      local_label.xalign = 0
      local_group.append(local_label)

      @local_list_box = Gtk::ListBox.new
      @local_list_box.selection_mode = :none
      @local_list_box.add_css_class('boxed-list')
      local_group.append(@local_list_box)

      content_box.append(local_group)

      # Remote group
      @remote_group = Gtk::Box.new(:vertical, 12)
      @remote_group.visible = false
      remote_label = Gtk::Label.new
      remote_label.use_markup = true
      remote_label.label = "<b>#{_('Network Locations')}</b>"
      remote_label.xalign = 0
      @remote_group.append(remote_label)

      @remote_list_box = Gtk::ListBox.new
      @remote_list_box.selection_mode = :none
      @remote_list_box.add_css_class('boxed-list')
      @remote_group.append(@remote_list_box)

      content_box.append(@remote_group)

      scroll.child = content_box
      append(scroll)
    end

    def connect_signals
      @monitor.signal_connect('mount-changed') { |_, mount| mount_changed(mount) }
      @monitor.signal_connect('mount-removed') { |_, mount| mount_removed(mount) }
      @monitor.signal_connect('mount-added') { |_, mount| mount_added(mount) }
      @monitor.signal_connect('volume-changed') { |_, volume| volume_changed(volume) }
      @monitor.signal_connect('volume-removed') { |_, volume| volume_removed(volume) }
      @monitor.signal_connect('volume-added') { |_, volume| volume_added(volume) }

      @local_list_box.signal_connect('row-activated') { |_, row| row_activated(row) }
      @remote_list_box.signal_connect('row-activated') { |_, row| row_activated(row) }
    end

    def queue_query_fs_usage
      @locations.each(&:queue_query_fs_usage)
    end

    def already_present?(file)
      @locations.any? { |l| l.file && l.file.equal?(file) }
    end

    def volume_changed(volume)
      @locations.each do |location|
        location.update_volume_info if location.volume == volume
      end

      mount = volume.get_mount
      return unless mount

      @locations.reject! do |location|
        same_mount = location.mount && location.mount.root.equal?(mount.root)
        same_mount && location.volume != volume
      end

      update
    end

    def volume_removed(volume)
      @locations.reject! { |l| l.volume == volume }
      update
    end

    def volume_added(volume)
      @locations << Location.from_volume(volume)
      volume.signal_connect('changed') { volume_changed(volume) }
      update
    end

    def mount_changed(_mount)
      # No action needed
    end

    def mount_removed(mount)
      volume = mount.get_volume
      volume_changed(volume) if volume

      @locations.reject! { |l| l.mount == mount && l.volume.nil? }
      update
    end

    def mount_added(mount)
      volume = mount.get_volume
      if volume.nil?
        @locations << Location.from_mount(mount) unless already_present?(mount.root)
      else
        volume_changed(volume)
      end
      update
    end

    def populate
      @locations << Location.for_home_folder
      @locations << Location.for_main_volume

      @monitor.volumes.each { |v| volume_added(v) }
      @monitor.mounts.each { |m| mount_added(m) }

      populate_recent
      update
    end

    def populate_recent
      recent_manager = Gtk::RecentManager.default
      recent_items = recent_manager.items.select do |info|
        info.has_group?('baobab') && info.exists? && !already_present?(Gio::File.new_for_uri(info.uri))
      end

      recent_items.sort_by! { |a| -a.modified.to_i }
      recent_items = recent_items.first(MAX_RECENT_LOCATIONS)

      recent_items.each do |info|
        @locations << Location.for_recent_info(info)
      end
    end

    def row_activated(row)
      location_widget = row
      @on_location_activated&.call(location_widget.location) if location_widget.respond_to?(:location)
    end

    def update
      # Clear existing rows
      while (child = @local_list_box.first_child)
        @local_list_box.remove(child)
      end

      while (child = @remote_list_box.first_child)
        @remote_list_box.remove(child)
      end

      @remote_group.visible = false

      @locations.each do |location|
        row = LocationRow.new(location)
        if location.is_remote
          @remote_list_box.append(row)
          @remote_group.visible = true
        else
          @local_list_box.append(row)
        end
      end
    end
  end
end
