# Baobab - Ruby Edition

This is a Ruby port of GNOME's Disk Usage Analyzer (Baobab), originally written in Vala.

## Requirements

- Ruby 3.0+
- GTK4 4.10+
- libadwaita 1.4+
- ruby-gnome bindings

### Installing Dependencies

On Fedora/RHEL:
```bash
sudo dnf install gtk4-devel libadwaita-devel ruby-devel
```

On Ubuntu/Debian:
```bash
sudo apt install libgtk-4-dev libadwaita-1-dev ruby-dev
```

On Arch Linux:
```bash
sudo pacman -S gtk4 libadwaita ruby
```

## Installation

1. Install Ruby dependencies:
```bash
bundle install
```

2. Run the application:
```bash
ruby src-ruby/main.rb
```

Or make it executable:
```bash
chmod +x src-ruby/main.rb
./src-ruby/main.rb
```

## Structure

```
src-ruby/
├── main.rb                    # Entry point
├── baobab.rb                  # Main module loader
└── baobab/
    ├── application.rb         # Gtk::Application subclass
    ├── window.rb              # Main application window
    ├── scanner.rb             # File system scanner
    ├── location.rb            # Location/mount representation
    ├── location_list.rb       # Location list widget
    ├── folder_display.rb      # Folder contents display
    ├── chart.rb               # Base chart class
    ├── ringschart.rb          # Rings chart visualization
    ├── treemap.rb             # Treemap visualization
    ├── pathbar.rb             # Breadcrumb navigation
    ├── cells.rb               # Cell renderers
    └── preferences_dialog.rb  # Preferences dialog
```

## Features

- Scan local folders and mounted volumes
- Visual disk usage with rings chart and treemap
- Navigate directory hierarchy
- Exclude locations from scans
- Track scanning progress
- Move files to trash

## License

This program is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License as published by the Free Software
Foundation; either version 2 of the License, or (at your option) any later
version.

## Original Authors

- Ryan Lortie <desrt@desrt.ca>
- Paolo Borelli <pborelli@gnome.org>
- Stefano Facchini <stefano.facchini@gmail.com>
- Fabio Marzocca <thesaltydog@gmail.com>
- Igalia (rings-chart and treemap widget)
