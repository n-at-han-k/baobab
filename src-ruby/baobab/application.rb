# frozen_string_literal: true

# Baobab - disk usage analyzer
#
# Copyright (C) 2012  Ryan Lortie <desrt@desrt.ca>
# Copyright (C) 2012  Paolo Borelli <pborelli@gnome.org>
# Copyright (C) 2012  Stefano Facchini <stefano.facchini@gmail.com>
# Ruby port Copyright (C) 2024
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.

module Baobab
  class Application < Gtk::Application
    type_register

    @@instance = nil

    def self.instance
      @@instance
    end

    def initialize
      super(application_id: 'org.gnome.baobab',
            flags: Gio::ApplicationFlags::HANDLES_OPEN)

      @@instance = self

      @window = nil
      @all_file_systems = false

      set_resource_base_path('/org/gnome/baobab/')

      # Add command-line options
      add_main_option('all-file-systems', 'a'.ord, GLib::OptionFlags::NONE,
                      GLib::OptionArg::NONE,
                      _('Do not skip directories on different file systems'),
                      nil)
      add_main_option('version', 'v'.ord, GLib::OptionFlags::NONE,
                      GLib::OptionArg::NONE,
                      _('Print version information and exit'),
                      nil)

      set_option_context_parameter_string('[DIRECTORY]')
    end

    def excluded_locations
      locations = Set.new
      prefs_settings = Gio::Settings.new('org.gnome.baobab.preferences')
      prefs_settings.get_strv('excluded-uris').each do |uri|
        locations << uri
      end
      locations
    end

    protected

    def do_startup
      super

      # Load resources
      Baobab.load_resources
      Baobab.load_css

      # Set up keyboard shortcuts
      set_accels_for_action('win.show-preferences', ['<Primary>comma'])
      set_accels_for_action('win.show-primary-menu', ['F10'])
      set_accels_for_action('win.scan-folder', ['<Primary>o'])
      set_accels_for_action('win.reload', ['<Primary>r'])
      set_accels_for_action('win.help', ['F1'])
      set_accels_for_action('app.quit', ['<Primary>q'])

      # Add quit action
      quit_action = Gio::SimpleAction.new('quit', nil)
      quit_action.signal_connect('activate') { quit }
      add_action(quit_action)
    end

    def do_activate
      ensure_window
      @window.present
    end

    def do_open(files, _hint)
      ensure_window

      scan_flags = @all_file_systems ? ScanFlags::NONE : ScanFlags::EXCLUDE_MOUNTS
      @window.scan_directory(files.first, scan_flags)
    end

    def do_handle_local_options(options)
      if options.contains('version')
        puts "#{GLib.application_name} #{Config::VERSION}"
        return 0
      end

      if options.contains('all-file-systems')
        @all_file_systems = true
      end

      -1 # Continue processing
    end

    private

    def ensure_window
      @window ||= Window.new(self)
    end
  end
end
