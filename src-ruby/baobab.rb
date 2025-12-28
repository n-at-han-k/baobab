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

require 'gtk4'
require 'adwaita'
require 'gio2'

module Baobab
  module Config
    VERSION = '49.1'
    GETTEXT_PACKAGE = 'baobab'
    GNOMELOCALEDIR = '/usr/share/locale'
    DATADIR = File.expand_path('../data', __dir__)
  end

  # Load GResource bundle
  RESOURCE_PATH = '/org/gnome/baobab'

  def self.load_resources
    resource_file = File.join(Config::DATADIR, 'baobab.gresource')
    if File.exist?(resource_file)
      resource = Gio::Resource.load(resource_file)
      Gio::Resources.register(resource)
    end
  end

  # Load CSS styling
  def self.load_css
    css_file = File.join(Config::DATADIR, 'style.css')
    if File.exist?(css_file)
      provider = Gtk::CssProvider.new
      provider.load_from_path(css_file)
      Gtk::StyleContext.add_provider_for_display(
        Gdk::Display.default,
        provider,
        Gtk::STYLE_PROVIDER_PRIORITY_APPLICATION
      )
    end
  end
end

# Load all Baobab components
require_relative 'baobab/scanner'
require_relative 'baobab/location'
require_relative 'baobab/location_list'
require_relative 'baobab/folder_display'
require_relative 'baobab/chart'
require_relative 'baobab/ringschart'
require_relative 'baobab/treemap'
require_relative 'baobab/pathbar'
require_relative 'baobab/cells'
require_relative 'baobab/preferences_dialog'
require_relative 'baobab/window'
require_relative 'baobab/application'
