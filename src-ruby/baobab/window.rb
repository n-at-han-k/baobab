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
  class Window < Gtk::ApplicationWindow
    type_register

    ACTIONS_WHILE_SCANNING = [
      { name: 'scan-folder', enable: false }
    ].freeze

    def initialize(app)
      super(application: app)

      @active_location = nil
      @is_busy = false
      @scan_completed_handler = nil
      @scanning_progress_id = nil
      @busy_cursor = Gdk::Cursor.new_from_name('wait', nil)
      @clicked_item = nil

      @ui_settings = Gio::Settings.new('org.gnome.baobab.ui')
      @ui_settings.delay

      build_ui
      setup_actions
      setup_signals

      restore_window_state
      set_ui_state(:home, false)

      present
    end

    def scan_directory(directory, flags = ScanFlags::NONE)
      begin
        info = directory.query_info(Gio::FILE_ATTRIBUTE_STANDARD_TYPE,
                                    Gio::FileQueryInfoFlags::NONE, nil)
      rescue
        info = nil
      end

      if info.nil? || info.file_type != Gio::FileType::DIRECTORY
        toast(_('"%s" is not a valid folder') % directory.parse_name)
        return
      end

      location = Location.for_file(directory, flags)
      scan_location(location)
    end

    def open_item(results)
      file = @active_location.scanner.get_file(results)
      begin
        Gio::AppInfo.launch_default_for_uri(file.uri, nil)
      rescue => e
        warn "Failed to open file: #{e.message}"
        toast(_('Failed to open file'))
      end
    end

    def copy_path(results)
      parse_name = @active_location.scanner.get_file(results).parse_name
      clipboard = display.clipboard
      clipboard.set(parse_name)
    end

    def trash_file(results)
      file = @active_location.scanner.get_file(results)
      begin
        file.trash(nil)
      rescue => e
        warn "Failed to move file to trash: #{e.message}"
        toast(_('Failed to trash file'))
        return
      end

      parent = results.parent
      return unless parent

      # Remove from parent's children
      store = parent.children_list_store
      store.n_items.times do |i|
        if store.get_item(i) == results
          store.remove(i)
          break
        end
      end
    end

    private

    def build_ui
      self.title = _('Disk Usage Analyzer')
      self.default_width = 960
      self.default_height = 600

      # Main layout
      @main_box = Gtk::Box.new(:vertical, 0)
      set_child(@main_box)

      # Header bar
      @header = Gtk::HeaderBar.new
      self.titlebar = @header

      # Menu button
      menu_button = Gtk::MenuButton.new
      menu_button.icon_name = 'open-menu-symbolic'
      menu_button.menu_model = create_menu
      @header.pack_end(menu_button)

      # Scan folder button
      @scan_button = Gtk::Button.new
      @scan_button.icon_name = 'folder-open-symbolic'
      @scan_button.tooltip_text = _('Scan Folder')
      @scan_button.signal_connect('clicked') { on_scan_folder_activate }
      @header.pack_start(@scan_button)

      # Navigation stack
      @nav_stack = Gtk::Stack.new
      @nav_stack.transition_type = :slide_left_right
      @main_box.append(@nav_stack)

      # Home page
      @home_page = build_home_page
      @nav_stack.add_titled(@home_page, 'home', _('Home'))

      # Results page
      @results_page = build_results_page
      @nav_stack.add_titled(@results_page, 'results', _('Results'))
    end

    def build_home_page
      @location_list = LocationList.new
      @location_list.on_location_activated = ->(location) { location_activated(location) }
      @location_list
    end

    def build_results_page
      paned = Gtk::Paned.new(:horizontal)

      # Left side - folder display
      left_box = Gtk::Box.new(:vertical, 0)

      @pathbar = Pathbar.new
      @pathbar.on_item_activated = ->(path) { on_pathbar_item_activated(path) }
      left_box.append(@pathbar)

      @folder_display = FolderDisplay.new
      @folder_display.on_activated = -> { go_up_treeview }
      @folder_display.vexpand = true
      left_box.append(@folder_display)

      paned.start_child = left_box
      paned.resize_start_child = true
      paned.shrink_start_child = false

      # Right side - charts
      right_box = Gtk::Box.new(:vertical, 0)

      @chart_stack = Gtk::Stack.new
      @chart_stack.transition_type = :crossfade

      @rings_chart = Ringschart.new
      @rings_chart.signal_connect('item-activated') { |_, item| on_chart_item_activated(item) }
      @chart_stack.add_titled(@rings_chart, 'rings', _('Rings'))

      @treemap_chart = Treemap.new
      @treemap_chart.signal_connect('item-activated') { |_, item| on_chart_item_activated(item) }
      @chart_stack.add_titled(@treemap_chart, 'treemap', _('Treemap'))

      # Chart switcher
      switcher = Gtk::StackSwitcher.new
      switcher.stack = @chart_stack
      switcher.halign = :center
      switcher.margin_top = 6
      switcher.margin_bottom = 6

      right_box.append(switcher)
      right_box.append(@chart_stack)

      paned.end_child = right_box
      paned.resize_end_child = true
      paned.shrink_end_child = false

      paned.position = 400

      # Spinner overlay
      overlay = Gtk::Overlay.new
      overlay.child = paned

      @spinner = Gtk::Spinner.new
      @spinner.halign = :center
      @spinner.valign = :center
      @spinner.width_request = 64
      @spinner.height_request = 64
      overlay.add_overlay(@spinner)

      overlay
    end

    def create_menu
      menu = Gio::Menu.new
      menu.append(_('Scan Folder...'), 'win.scan-folder')
      menu.append(_('Reload'), 'win.reload')

      section = Gio::Menu.new
      section.append(_('Preferences'), 'win.show-preferences')
      section.append(_('Keyboard Shortcuts'), 'win.shortcuts')
      section.append(_('Help'), 'win.help')
      section.append(_('About Disk Usage Analyzer'), 'win.about')
      menu.append_section(nil, section)

      menu
    end

    def setup_actions
      scan_action = Gio::SimpleAction.new('scan-folder', nil)
      scan_action.signal_connect('activate') { on_scan_folder_activate }
      add_action(scan_action)

      reload_action = Gio::SimpleAction.new('reload', nil)
      reload_action.signal_connect('activate') { on_reload_activate }
      reload_action.enabled = false
      add_action(reload_action)

      prefs_action = Gio::SimpleAction.new('show-preferences', nil)
      prefs_action.signal_connect('activate') { on_show_preferences }
      add_action(prefs_action)

      help_action = Gio::SimpleAction.new('help', nil)
      help_action.signal_connect('activate') { on_help_activate }
      add_action(help_action)

      about_action = Gio::SimpleAction.new('about', nil)
      about_action.signal_connect('activate') { on_about_activate }
      add_action(about_action)

      clear_action = Gio::SimpleAction.new('clear-recent', nil)
      clear_action.signal_connect('activate') { on_clear_recent }
      add_action(clear_action)
    end

    def setup_signals
      signal_connect('close-request') do
        save_window_state
        false
      end
    end

    def restore_window_state
      maximize if @ui_settings.get_boolean('is-maximized')

      width, height = @ui_settings.get_value('window-size').to_a
      set_default_size(width, height)
    end

    def save_window_state
      unless maximized?
        @ui_settings.set_value('window-size',
                               GLib::Variant.new('(ii)', [default_size[0], default_size[1]]))
      end
      @ui_settings.set_boolean('is-maximized', maximized?)
      @ui_settings.apply
    end

    def location_activated(location)
      set_busy(true)
      begin
        location.mount_volume
        scan_location(location)
      rescue => e
        set_busy(false)
        warn "Could not analyze volume: #{e.message}"
        toast(_('Could not analyze volume'))
      end
    end

    def on_scan_folder_activate
      file_chooser = Gtk::FileChooserNative.new(
        _('Select Folder'),
        self,
        :select_folder,
        nil,
        nil
      )

      file_chooser.modal = true

      file_chooser.signal_connect('response') do |dialog, response|
        if response == Gtk::ResponseType::ACCEPT
          scan_directory(dialog.file, ScanFlags::EXCLUDE_MOUNTS)
        end
        dialog.destroy
      end

      file_chooser.show
    end

    def on_reload_activate
      scan_location(@active_location, true) if @active_location
    end

    def cancel_scan
      return unless @active_location&.scanner

      @active_location.scanner.cancel

      if @scan_completed_handler
        @active_location.scanner.signal_handler_disconnect(@scan_completed_handler)
        @scan_completed_handler = nil
      end

      @active_location = nil
    end

    def on_clear_recent
      @location_list.clear_recent
    end

    def on_show_preferences
      dialog = PreferencesDialog.new
      dialog.transient_for = self
      dialog.present
    end

    def on_help_activate
      Gtk.show_uri(self, 'help:baobab', Gdk::CURRENT_TIME)
    end

    def on_about_activate
      developers = [
        'Ryan Lortie <desrt@desrt.ca>',
        'Fabio Marzocca <thesaltydog@gmail.com>',
        'Paolo Borelli <pborelli@gnome.com>',
        'Stefano Facchini <stefano.facchini@gmail.com>',
        "Benoît Dejean <benoit@placenet.org>",
        'Igalia (rings-chart and treemap widget) <www.igalia.com>'
      ]

      copyright = "Copyright © 2005-2011 Fabio Marzocca, Paolo Borelli, Benoît Dejean, Igalia\n" \
                  'Copyright © 2011-2012 Ryan Lortie, Paolo Borelli, Stefano Facchini'

      about = Gtk::AboutDialog.new
      about.transient_for = self
      about.modal = true
      about.program_name = _('Disk Usage Analyzer')
      about.logo_icon_name = 'org.gnome.baobab'
      about.version = Config::VERSION
      about.website = 'https://apps.gnome.org/Baobab/'
      about.copyright = copyright
      about.license_type = :gpl_2_0
      about.authors = developers
      about.translator_credits = _('translator-credits')

      about.present
    end

    def on_chart_item_activated(item)
      reroot_treeview(item)
    end

    def on_pathbar_item_activated(path)
      reroot_treeview(path)
    end

    def go_up_treeview
      path = @folder_display.path
      reroot_treeview(path.parent) if path && path.depth > 1
    end

    def reroot_treeview(path, select_first = false)
      return if path.nil? || path.empty?

      @folder_display.path = path
      @rings_chart.tree_root = path
      @treemap_chart.tree_root = path
      @pathbar.path = path
    end

    def toast(title)
      # Simple toast implementation
      label = Gtk::Label.new(title)
      # In a full implementation, we'd use AdwToast or similar
      puts "Toast: #{title}"
    end

    def set_busy(busy)
      @is_busy = busy
      cursor = busy ? @busy_cursor : nil

      if busy
        @spinner.start
        @spinner.visible = true
        @pathbar.sensitive = false
      else
        @spinner.stop
        @spinner.visible = false
        @pathbar.sensitive = true
      end

      self.cursor = cursor

      ACTIONS_WHILE_SCANNING.each do |action_state|
        action = lookup_action(action_state[:name])
        action&.enabled = busy == action_state[:enable]
      end
    end

    def set_ui_state(page, busy)
      set_busy(busy)

      if page == :home
        reload_action = lookup_action('reload')
        reload_action.enabled = false if reload_action
        self.title = _('Devices & Locations')
        @nav_stack.visible_child_name = 'home'
      else
        reload_action = lookup_action('reload')
        reload_action.enabled = true if reload_action
        self.title = @active_location&.name || _('Disk Usage Analyzer')
        @nav_stack.visible_child_name = 'results'
      end
    end

    def set_chart_location(location)
      @rings_chart.location = location
      @treemap_chart.location = location
    end

    def scanner_completed
      scanner = @active_location.scanner

      if @scan_completed_handler
        scanner.signal_handler_disconnect(@scan_completed_handler)
        @scan_completed_handler = nil
      end

      if @scanning_progress_id
        GLib::Source.remove(@scanning_progress_id)
        @scanning_progress_id = nil
      end

      begin
        scanner.finish
      rescue => e
        if e.message.include?('cancelled')
          return
        end

        warn "Could not scan folder #{scanner.directory.parse_name}: #{e.message}"
        toast(_('Could not scan folder'))
        set_ui_state(:home, false)
        return
      end

      reroot_treeview(scanner.root)
      set_chart_location(@active_location)
      set_ui_state(:results, false)

      @folder_display.path = scanner.root

      # Send notification if window not active
      unless active?
        notification = Gio::Notification.new(_('Scan completed'))
        notification.body = _('Completed scan of "%s"') % scanner.directory.parse_name
        application.send_notification('scan-completed', notification)
      end
    end

    def scan_location(location, force = false)
      cancel_scan

      @active_location = location

      @pathbar.location = location
      @folder_display.location = location

      @location_list.add_location(location)

      scanner = location.scanner
      @scan_completed_handler = scanner.signal_connect('completed') { scanner_completed }

      @scanning_progress_id = GLib::Timeout.add(500) do
        location.progress
        true
      end

      set_ui_state(:results, true)
      scanner.scan(force)
    end
  end
end
