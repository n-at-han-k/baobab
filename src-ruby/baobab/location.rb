# frozen_string_literal: true

# Baobab - disk usage analyzer
#
# Copyright (C) 2012  Paolo Borelli <pborelli@gnome.org>
# Copyright (C) 2012  Stefano Facchini <stefano.facchini@gmail.com>
# Ruby port Copyright (C) 2024
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.

module Baobab
  class Location
    FS_ATTRIBUTES = [
      Gio::FILE_ATTRIBUTE_FILESYSTEM_SIZE,
      Gio::FILE_ATTRIBUTE_FILESYSTEM_USED,
      Gio::FILE_ATTRIBUTE_FILESYSTEM_FREE
    ].join(',')

    REMOTE_SCHEMES = %w[ftp sftp ssh smb google-drive afp].freeze

    attr_reader :name, :file, :size, :used, :reserved
    attr_reader :icon, :symbolic_icon, :volume, :mount
    attr_reader :is_main_volume, :is_remote, :is_recent, :scanner

    # Callbacks for signals
    attr_accessor :on_changed, :on_progress

    def initialize
      @querying_fs = false
      @is_main_volume = false
      @is_remote = false
      @is_recent = false
    end

    def self.for_home_folder
      location = new
      location.instance_eval do
        @file = Gio::File.new_for_path(GLib.home_dir)
        make_this_home_location
        @scanner = Scanner.new(@file, ScanFlags::EXCLUDE_MOUNTS)
      end
      location
    end

    def self.for_main_volume
      location = new
      location.instance_eval do
        @name = get_hostname rescue nil
        @name ||= _('Computer')
        @file = Gio::File.new_for_path('/')
        @icon = Gio::ThemedIcon.new_with_default_fallbacks('drive-harddisk-system')
        @symbolic_icon = Gio::ThemedIcon.new_with_default_fallbacks('drive-harddisk-system-symbolic')
        @is_main_volume = true
        @scanner = Scanner.new(@file, ScanFlags::EXCLUDE_MOUNTS)
      end
      location
    end

    def self.from_volume(volume)
      location = new
      location.instance_eval do
        @volume = volume
        update_volume_info
      end
      location
    end

    def self.from_mount(mount)
      location = new
      location.instance_eval do
        @mount = mount
        fill_from_mount
        uri_scheme = URI(@file.uri).scheme rescue nil
        @is_remote = REMOTE_SCHEMES.include?(uri_scheme)
      end
      location
    end

    def self.for_recent_info(recent_info)
      location = new
      location.instance_eval do
        @is_recent = true
        @file = Gio::File.new_for_uri(recent_info.uri)
        @name = recent_info.display_name
        @icon = recent_info.gicon
        @symbolic_icon = Gio::ThemedIcon.new('folder-symbolic')
        @scanner = Scanner.new(@file, ScanFlags::EXCLUDE_MOUNTS)
      end
      location
    end

    def self.for_file(file, flags)
      location = new
      location.instance_eval do
        @file = file
        begin
          info = file.query_info(Gio::FILE_ATTRIBUTE_STANDARD_DISPLAY_NAME, Gio::FileQueryInfoFlags::NONE, nil)
          @name = info.display_name
        rescue
          @name = GLib::Filename.display_name(file.parse_name)
        end
        @scanner = Scanner.new(@file, flags)
      end
      location
    end

    def update_volume_info
      @is_remote = @volume.get_identifier(Gio::VOLUME_IDENTIFIER_KIND_CLASS) == 'network'

      new_mount = @volume.get_mount
      if new_mount
        if new_mount != @mount
          @mount = new_mount
          fill_from_mount
        end
      else
        @name = @volume.name
        @icon = @volume.icon
        @symbolic_icon = @volume.symbolic_icon
        @mount = nil
        @file = nil
        @size = nil
        @used = nil
        @scanner = nil
      end

      @on_changed&.call
    end

    def queue_query_fs_usage
      return if @querying_fs || @file.nil?

      @querying_fs = true

      Thread.new do
        begin
          info = @file.query_filesystem_info(FS_ATTRIBUTES)

          @size = nil
          @used = nil
          @reserved = nil

          if info.has_attribute(Gio::FILE_ATTRIBUTE_FILESYSTEM_SIZE)
            @size = info.get_attribute_uint64(Gio::FILE_ATTRIBUTE_FILESYSTEM_SIZE)
          end

          if info.has_attribute(Gio::FILE_ATTRIBUTE_FILESYSTEM_USED)
            @used = info.get_attribute_uint64(Gio::FILE_ATTRIBUTE_FILESYSTEM_USED)
          end

          if @size && @used && info.has_attribute(Gio::FILE_ATTRIBUTE_FILESYSTEM_FREE)
            free = info.get_attribute_uint64(Gio::FILE_ATTRIBUTE_FILESYSTEM_FREE)
            @reserved = @size - free - @used
          end

          # Handle uint64 underflow case
          @size = nil if @size && @used && @used > @size

          GLib::Idle.add do
            @on_changed&.call
            false
          end
        rescue
          # Ignore errors
        ensure
          @querying_fs = false
        end
      end
    end

    def mount_volume
      return if @mount || @volume.nil?

      # In Ruby GTK, async mounting is more complex
      # This is a simplified synchronous version
      begin
        mount_op = Gtk::MountOperation.new(nil)
        @volume.mount(Gio::MountMountFlags::NONE, mount_op, nil)
        update_volume_info
      rescue => e
        raise e
      end
    end

    def progress
      @on_progress&.call
    end

    private

    def make_this_home_location
      @name = _('Home Folder')
      @icon = Gio::ThemedIcon.new('user-home')
      @symbolic_icon = Gio::ThemedIcon.new('user-home-symbolic')
    end

    def fill_from_mount
      @name = @mount.name
      @icon = @mount.icon
      @symbolic_icon = @mount.symbolic_icon
      @file = @mount.root

      home_dir = Gio::File.new_for_path(GLib.home_dir)
      make_this_home_location if @file && @file.equal?(home_dir)

      @scanner = Scanner.new(@file, ScanFlags::EXCLUDE_MOUNTS) if @file
    end

    def get_hostname
      # Try to get hostname from D-Bus
      bus = Gio::DBus::Connection.get_sync(Gio::BusType::SYSTEM, nil)
      result = bus.call_sync(
        'org.freedesktop.hostname1',
        '/org/freedesktop/hostname1',
        'org.freedesktop.DBus.Properties',
        'Get',
        GLib::Variant.new('(ss)', ['org.freedesktop.hostname1', 'PrettyHostname']),
        nil,
        Gio::DBusCallFlags::NONE,
        -1,
        nil
      )

      pretty_name = result.get_child_value(0).get_variant.get_string
      return pretty_name unless pretty_name.empty?

      result = bus.call_sync(
        'org.freedesktop.hostname1',
        '/org/freedesktop/hostname1',
        'org.freedesktop.DBus.Properties',
        'Get',
        GLib::Variant.new('(ss)', ['org.freedesktop.hostname1', 'Hostname']),
        nil,
        Gio::DBusCallFlags::NONE,
        -1,
        nil
      )

      result.get_child_value(0).get_variant.get_string
    end
  end
end
