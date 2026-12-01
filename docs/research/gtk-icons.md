# GTK icons rendering on Android

## Problem
Phone app grid shows '?' icons although `adwaita-icon-theme` is installed. GTK cannot render SVG icons without `librsvg2-common` (gdk-pixbuf SVG loader). Also requires `hicolor-icon-theme` (icon theme cache) and `shared-mime-info` (MIME database) for full icon support.

## Packages needed
- `librsvg2-common` — gdk-pixbuf SVG loader
- `hicolor-icon-theme` — icon theme cache
- `shared-mime-info` — MIME database

## References
- T284: app icons show '?' in desktop grid: add SVG pixbuf loader to app desktop package sets
