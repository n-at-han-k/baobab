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
  module ScanFlags
    NONE = 0
    EXCLUDE_MOUNTS = 1
  end

  class Scanner < GLib::Object
    type_register

    module State
      SCANNING = 0
      ERROR = 1
      CHILD_ERROR = 2
      DONE = 3
    end

    ATTRIBUTES = [
      Gio::FILE_ATTRIBUTE_STANDARD_NAME,
      Gio::FILE_ATTRIBUTE_STANDARD_DISPLAY_NAME,
      Gio::FILE_ATTRIBUTE_STANDARD_TYPE,
      Gio::FILE_ATTRIBUTE_STANDARD_SIZE,
      Gio::FILE_ATTRIBUTE_STANDARD_ALLOCATED_SIZE,
      Gio::FILE_ATTRIBUTE_TIME_MODIFIED,
      Gio::FILE_ATTRIBUTE_UNIX_NLINK,
      Gio::FILE_ATTRIBUTE_UNIX_INODE,
      Gio::FILE_ATTRIBUTE_UNIX_DEVICE
    ].join(',')

    attr_reader :directory, :scan_flags, :show_allocated_size
    attr_reader :total_size, :total_elements, :max_depth
    attr_accessor :root

    signal_new('completed', GLib::Signal::RUN_LAST, nil, nil)

    def initialize(directory, flags)
      super()
      @directory = directory
      @scan_flags = flags
      @cancellable = Gio::Cancellable.new
      @scan_error = nil
      @results_queue = Queue.new
      @hardlinks = Set.new
      @excluded_locations = Set.new
      @unix_device = 0
      @successful = false
      @total_size = 0
      @total_elements = 0
      @max_depth = 0
      @thread = nil
      @process_result_idle = nil
      @show_allocated_size = false
    end

    def get_file(results)
      names = []
      child = results
      while child
        names.unshift(child.name)
        child = child.parent
      end

      file = @directory
      names[1..].each do |name|
        file = file.get_child(name)
      end
      file
    end

    def scan(force)
      @successful = false if force

      unless @successful
        cancel_and_reset

        @self_ref = self # Keep reference during scan

        @thread = Thread.new { scan_in_thread }

        @process_result_idle = GLib::Timeout.add(100) do
          result = process_results
          @process_result_idle = nil unless result
          result
        end
      else
        signal_emit('completed')
      end
    end

    def cancel
      unless @successful
        cancel_and_reset
        @scan_error = IOError.new('Scan was cancelled')
      end
      signal_emit('completed')
    end

    def finish
      raise @scan_error if @scan_error
    end

    private

    def cancel_and_reset
      @cancellable.cancel

      @thread&.join
      @thread = nil

      if @process_result_idle
        GLib::Source.remove(@process_result_idle)
        @process_result_idle = nil
      end

      # Drain the async queue
      @results_queue.clear

      @hardlinks = Set.new
      @cancellable.reset
      @scan_error = nil
      @total_size = 0
      @total_elements = 0

      @excluded_locations = Application.instance&.excluded_locations || Set.new
    end

    def scan_in_thread
      begin
        info = @directory.query_info(ATTRIBUTES, 0, @cancellable)

        @show_allocated_size = info.get_attribute_uint64(Gio::FILE_ATTRIBUTE_STANDARD_ALLOCATED_SIZE) > 0
        @unix_device = info.get_attribute_uint32(Gio::FILE_ATTRIBUTE_UNIX_DEVICE)

        results = add_directory(@directory, info)
        results.percent = 100.0 if results

        @results_queue << { results: [results] } if results
      rescue => e
        # Handle error silently
      end

      @self_ref = nil
    end

    def add_directory(directory, info, parent = nil)
      current_unix_device = info.get_attribute_uint32(Gio::FILE_ATTRIBUTE_UNIX_DEVICE)
      if (@scan_flags & ScanFlags::EXCLUDE_MOUNTS) != 0 && current_unix_device != @unix_device
        return nil
      end

      results = Results.new(info, parent)

      if @excluded_locations.include?(directory.uri)
        results.error = IOError.new('Location is excluded')
        return results
      end

      @total_size += results.size
      @total_elements += 1

      results_array = []

      begin
        add_children(directory, results, results_array)
      rescue => e
        results.error = e
      end

      results_array.each do |child_results|
        if results.size > 0
          child_results.percent = 100.0 * child_results.size.to_f / results.size.to_f
        else
          child_results.percent = 0
        end
      end

      @results_queue << { results: results_array }

      results
    end

    def add_children(directory, results, results_array)
      children = directory.enumerate_children(ATTRIBUTES, Gio::FileQueryInfoFlags::NOFOLLOW_SYMLINKS, @cancellable)

      while (child_info = children.next_file(@cancellable))
        case child_info.file_type
        when Gio::FileType::DIRECTORY
          child = directory.get_child(child_info.name)
          child_results = add_directory(child, child_info, results)

          if child_results
            results.update_with_child(child_results)
            results_array << child_results
          end

        when Gio::FileType::REGULAR
          if child_info.has_attribute(Gio::FILE_ATTRIBUTE_UNIX_NLINK)
            nlink = child_info.get_attribute_uint32(Gio::FILE_ATTRIBUTE_UNIX_NLINK)
            if nlink > 1
              inode = child_info.get_attribute_uint64(Gio::FILE_ATTRIBUTE_UNIX_INODE)
              device = child_info.get_attribute_uint32(Gio::FILE_ATTRIBUTE_UNIX_DEVICE)
              hardlink_key = [inode, device]

              next if @hardlinks.include?(hardlink_key)

              @hardlinks << hardlink_key
            end
          end

          child_results = Results.new(child_info, results)
          @total_size += child_results.size
          @total_elements += 1
          results.update_with_child(child_results)
          results_array << child_results
        end
      end
    end

    def process_results
      while !@results_queue.empty?
        results_data = @results_queue.pop(true) rescue nil
        break unless results_data

        results_data[:results].each do |results|
          next unless results

          if results.parent
            results.parent.children_list_store.insert(0, results)
          end

          if results.child_error
            results.state = State::CHILD_ERROR
          elsif results.error
            results.state = State::ERROR
          else
            results.state = State::DONE
          end

          @max_depth = [@max_depth, results.max_depth].max

          if results.parent.nil?
            @root = results
            @scan_error = results.error
            @successful = true
            signal_emit('completed')
            return false
          end
        end
      end

      !@self_ref.nil?
    end

    # Results class - represents a scanned file/directory
    class Results < GLib::Object
      type_register

      attr_accessor :parent, :name, :display_name, :file_type
      attr_accessor :size, :time_modified, :elements, :max_depth
      attr_accessor :error, :child_error, :state, :percent

      def initialize(info = nil, parent_results = nil)
        super()
        @children_list_store = Gio::ListStore.new(Results)
        @parent = parent_results
        @elements = 1
        @max_depth = 0
        @error = nil
        @child_error = false
        @state = State::SCANNING
        @percent = 0.0

        if info
          @name = info.name
          @display_name = info.display_name || GLib::Filename.display_name(@name) || ''
          @file_type = info.file_type
          @size = info.get_attribute_uint64(Gio::FILE_ATTRIBUTE_STANDARD_ALLOCATED_SIZE)
          @size = info.size if @size == 0
          @time_modified = info.get_attribute_uint64(Gio::FILE_ATTRIBUTE_TIME_MODIFIED)
        else
          @name = ''
          @display_name = ''
          @file_type = Gio::FileType::UNKNOWN
          @size = 0
          @time_modified = 0
        end
      end

      def children_list_store
        @children_list_store
      end

      def empty?
        @children_list_store.n_items == 0
      end

      def fraction
        @percent / 100.0
      end

      def update_with_child(child)
        @size += child.size
        @elements += child.elements
        @max_depth = [@max_depth, child.max_depth + 1].max
        @child_error ||= child.child_error || !child.error.nil?
        @time_modified = [@time_modified, child.time_modified].max
      end

      def depth
        d = 1
        ancestor = @parent
        while ancestor
          d += 1
          ancestor = ancestor.parent
        end
        d
      end

      def ancestor?(descendant)
        while descendant
          return true if descendant == self

          descendant = descendant.parent
        end
        false
      end

      def create_tree_model
        Gtk::TreeListModel.new(@children_list_store, false, false) do |item|
          results = item
          results&.children_list_store
        end
      end
    end
  end
end
