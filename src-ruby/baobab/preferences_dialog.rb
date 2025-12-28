# frozen_string_literal: true

# Baobab - disk usage analyzer
#
# Copyright (C) 2020  Stefano Facchini <stefano.facchini@gmail.com>
# Ruby port Copyright (C) 2024
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.

module Baobab
  class ExcludedRow < Gtk::ListBoxRow
    type_register

    attr_accessor :on_removed

    def initialize(file)
      super()

      @file = file
      @on_removed = nil

      build_ui
    end

    private

    def build_ui
      box = Gtk::Box.new(:horizontal, 12)
      box.margin_top = 12
      box.margin_bottom = 12
      box.margin_start = 12
      box.margin_end = 12

      title = if @file.has_uri_scheme?('file')
                @file.path
              else
                @file.uri
              end

      label = Gtk::Label.new(title)
      label.xalign = 0
      label.hexpand = true
      label.ellipsize = :middle
      box.append(label)

      remove_button = Gtk::Button.new_from_icon_name('list-remove-symbolic')
      remove_button.add_css_class('flat')
      remove_button.signal_connect('clicked') { @on_removed&.call }
      box.append(remove_button)

      set_child(box)
    end
  end

  class PreferencesDialog < Gtk::Window
    type_register

    def initialize
      super()

      self.title = _('Preferences')
      self.default_width = 400
      self.default_height = 300
      self.modal = true

      @prefs_settings = Gio::Settings.new('org.gnome.baobab.preferences')

      build_ui
      populate
    end

    private

    def build_ui
      box = Gtk::Box.new(:vertical, 0)

      header = Gtk::HeaderBar.new
      self.titlebar = header

      scroll = Gtk::ScrolledWindow.new
      scroll.vexpand = true
      scroll.hscrollbar_policy = :never

      content = Gtk::Box.new(:vertical, 24)
      content.margin_top = 24
      content.margin_bottom = 24
      content.margin_start = 24
      content.margin_end = 24

      # Excluded locations section
      group = Gtk::Box.new(:vertical, 12)

      title = Gtk::Label.new
      title.use_markup = true
      title.label = "<b>#{_('Folders to Ignore')}</b>"
      title.xalign = 0
      group.append(title)

      description = Gtk::Label.new(_('Exclude certain directories from scanning'))
      description.xalign = 0
      description.add_css_class('dim-label')
      group.append(description)

      @excluded_list_box = Gtk::ListBox.new
      @excluded_list_box.selection_mode = :none
      @excluded_list_box.add_css_class('boxed-list')
      @excluded_list_box.signal_connect('row-activated') { on_row_activated }
      group.append(@excluded_list_box)

      content.append(group)
      scroll.child = content
      box.append(scroll)

      set_child(box)
    end

    def populate
      # Clear existing rows
      while (child = @excluded_list_box.first_child)
        @excluded_list_box.remove(child)
      end

      # Add excluded URIs
      @prefs_settings.get_strv('excluded-uris').each do |uri|
        file = Gio::File.new_for_uri(uri)
        row = ExcludedRow.new(file)
        row.on_removed = lambda {
          remove_uri(uri)
          populate
        }
        @excluded_list_box.append(row)
      end

      # Add "Add Location" button row
      add_row = Gtk::ListBoxRow.new
      add_box = Gtk::Box.new(:horizontal, 6)
      add_box.margin_top = 12
      add_box.margin_bottom = 12
      add_box.margin_start = 12
      add_box.margin_end = 12

      add_icon = Gtk::Image.new_from_icon_name('list-add-symbolic')
      add_box.append(add_icon)

      add_label = Gtk::Label.new(_('_Add Location'))
      add_label.use_underline = true
      add_box.append(add_label)

      add_row.child = add_box
      add_row.activatable = true
      @excluded_list_box.append(add_row)
    end

    def on_row_activated
      file_chooser = Gtk::FileChooserNative.new(
        _('Select Location to Ignore'),
        self,
        :select_folder,
        nil,
        nil
      )

      file_chooser.modal = true

      file_chooser.signal_connect('response') do |dialog, response|
        if response == Gtk::ResponseType::ACCEPT
          uri = dialog.file.uri
          add_uri(uri)
          populate
        end
        dialog.destroy
      end

      file_chooser.show
    end

    def add_uri(uri)
      uris = @prefs_settings.get_strv('excluded-uris')
      unless uris.include?(uri)
        uris << uri
        @prefs_settings.set_strv('excluded-uris', uris)
      end
    end

    def remove_uri(uri)
      uris = @prefs_settings.get_strv('excluded-uris').reject { |u| u == uri }
      @prefs_settings.set_strv('excluded-uris', uris)
    end
  end
end
