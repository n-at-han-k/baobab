#!/usr/bin/env ruby
# frozen_string_literal: true

# Baobab - disk usage analyzer
#
# Copyright (C) 2012  Ryan Lortie <desrt@desrt.ca>
# Ruby port Copyright (C) 2024
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.

require_relative 'baobab'

GLib::Intl.bindtextdomain(Baobab::Config::GETTEXT_PACKAGE, Baobab::Config::GNOMELOCALEDIR)
GLib::Intl.bind_textdomain_codeset(Baobab::Config::GETTEXT_PACKAGE, 'UTF-8')
GLib::Intl.textdomain(Baobab::Config::GETTEXT_PACKAGE)

app = Baobab::Application.new
exit(app.run(ARGV))
