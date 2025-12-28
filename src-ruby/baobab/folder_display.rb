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
  class FolderDisplay < Gtk::Box
    type_register

    attr_reader :columnview, :sorter
    attr_reader :folder_size_group, :size_size_group
    attr_reader :contents_size_group, :time_modified_size_group
    attr_accessor :on_activated

    def initialize
      super(:vertical, 0)

      @location_progress_handler = nil
      @_location = nil
      @_path = nil

      @folder_size_group = Gtk::SizeGroup.new(:horizontal)
      @size_size_group = Gtk::SizeGroup.new(:horizontal)
      @contents_size_group = Gtk::SizeGroup.new(:horizontal)
      @time_modified_size_group = Gtk::SizeGroup.new(:horizontal)

      build_ui
    end

    def location=(value)
      @location_progress_handler&.disconnect
      @location_progress_handler = nil

      @_location = value

      results = Scanner::Results.new
      results.display_name = @_location.name

      list_store = Gio::ListStore.new(Scanner::Results)
      list_store.append(results)
      @columnview_sort_model.model = list_store

      @_location.on_progress = lambda {
        results.size = @_location.scanner.total_size
        results.elements = @_location.scanner.total_elements
      }
    end

    def location
      @_location
    end

    def path=(value)
      @_path = value

      list_store = Gio::ListStore.new(Scanner::Results)
      list_store.append(@_path)
      @columnview_sort_model.model = list_store
    end

    def path
      @_path
    end

    private

    def build_ui
      scroll = Gtk::ScrolledWindow.new
      scroll.vexpand = true
      scroll.hexpand = true

      # Create column view
      @columnview = Gtk::ColumnView.new
      @columnview.show_row_separators = true
      @columnview.show_column_separators = false

      # Create sort model
      @columnview_sort_model = Gtk::SortListModel.new(nil, nil)

      # Create selection model
      selection = Gtk::SingleSelection.new(@columnview_sort_model)
      @columnview.model = selection

      # Folder/Name column
      folder_factory = Gtk::SignalListItemFactory.new
      folder_factory.signal_connect('setup') { |_, item| folder_cell_setup(item) }
      folder_factory.signal_connect('bind') { |_, item| folder_cell_bind(item) }
      folder_factory.signal_connect('unbind') { |_, item| folder_cell_unbind(item) }
      folder_factory.signal_connect('teardown') { |_, item| folder_cell_teardown(item) }

      @folder_column = Gtk::ColumnViewColumn.new(_('Folder'), folder_factory)
      @folder_column.expand = true
      @columnview.append_column(@folder_column)

      # Size column
      size_factory = Gtk::SignalListItemFactory.new
      size_factory.signal_connect('setup') { |_, item| size_cell_setup(item) }
      size_factory.signal_connect('bind') { |_, item| size_cell_bind(item) }
      size_factory.signal_connect('unbind') { |_, item| size_cell_unbind(item) }
      size_factory.signal_connect('teardown') { |_, item| size_cell_teardown(item) }

      @size_column = Gtk::ColumnViewColumn.new(_('Size'), size_factory)
      @columnview.append_column(@size_column)

      # Contents column
      contents_factory = Gtk::SignalListItemFactory.new
      contents_factory.signal_connect('setup') { |_, item| contents_cell_setup(item) }
      contents_factory.signal_connect('bind') { |_, item| contents_cell_bind(item) }
      contents_factory.signal_connect('unbind') { |_, item| contents_cell_unbind(item) }
      contents_factory.signal_connect('teardown') { |_, item| contents_cell_teardown(item) }

      @contents_column = Gtk::ColumnViewColumn.new(_('Contents'), contents_factory)
      @columnview.append_column(@contents_column)

      # Time modified column
      time_factory = Gtk::SignalListItemFactory.new
      time_factory.signal_connect('setup') { |_, item| time_modified_cell_setup(item) }
      time_factory.signal_connect('bind') { |_, item| time_modified_cell_bind(item) }
      time_factory.signal_connect('unbind') { |_, item| time_modified_cell_unbind(item) }
      time_factory.signal_connect('teardown') { |_, item| time_modified_cell_teardown(item) }

      @time_modified_column = Gtk::ColumnViewColumn.new(_('Modified'), time_factory)
      @columnview.append_column(@time_modified_column)

      @columnview.signal_connect('activate') { @on_activated&.call }

      scroll.child = @columnview
      append(scroll)
    end

    def folder_cell_setup(item)
      child = FolderCell.new
      item.child = child
      @folder_size_group.add_widget(child)
    end

    def folder_cell_bind(item)
      results = item.item
      child = item.child
      child.item = results if child.respond_to?(:item=)
    end

    def folder_cell_unbind(item)
      child = item.child
      child.item = nil if child.respond_to?(:item=)
    end

    def folder_cell_teardown(item)
      child = item.child
      @folder_size_group.remove_widget(child)
    end

    def size_cell_setup(item)
      child = SizeCell.new
      item.child = child
      @size_size_group.add_widget(child)
    end

    def size_cell_bind(item)
      results = item.item
      child = item.child
      child.item = results if child.respond_to?(:item=)
    end

    def size_cell_unbind(item)
      child = item.child
      child.item = nil if child.respond_to?(:item=)
    end

    def size_cell_teardown(item)
      child = item.child
      @size_size_group.remove_widget(child)
    end

    def contents_cell_setup(item)
      child = ContentsCell.new
      item.child = child
      @contents_size_group.add_widget(child)
    end

    def contents_cell_bind(item)
      results = item.item
      child = item.child
      child.item = results if child.respond_to?(:item=)
    end

    def contents_cell_unbind(item)
      child = item.child
      child.item = nil if child.respond_to?(:item=)
    end

    def contents_cell_teardown(item)
      child = item.child
      @contents_size_group.remove_widget(child)
    end

    def time_modified_cell_setup(item)
      child = TimeModifiedCell.new
      item.child = child
      @time_modified_size_group.add_widget(child)
    end

    def time_modified_cell_bind(item)
      results = item.item
      child = item.child
      child.item = results if child.respond_to?(:item=)
    end

    def time_modified_cell_unbind(item)
      child = item.child
      child.item = nil if child.respond_to?(:item=)
    end

    def time_modified_cell_teardown(item)
      child = item.child
      @time_modified_size_group.remove_widget(child)
    end
  end
end
