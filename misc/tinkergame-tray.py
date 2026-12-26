#!/usr/bin/env python3
"""Native tray icon: tinkergame-tray.py ICON TITLE [LABEL FUNCTION]...
FUNCTION is an exported bash function. Without arguments it only checks its dependencies."""
import sys

import gi

gi.require_version("Gtk", "3.0")
try:
    gi.require_version("AyatanaAppIndicator3", "0.1")
    from gi.repository import AyatanaAppIndicator3 as Indicator
except ValueError:
    gi.require_version("AppIndicator3", "0.1")
    from gi.repository import AppIndicator3 as Indicator
from gi.repository import GLib, Gtk


def run(_item, function):
    GLib.spawn_async(["bash", "-c", function], flags=GLib.SpawnFlags.SEARCH_PATH)


def main(icon, title, *entries):
    menu = Gtk.Menu()
    for label, function in zip(entries[::2], entries[1::2]):
        item = Gtk.MenuItem(label=label)
        item.connect("activate", run, function)
        menu.append(item)
    menu.show_all()

    tray = Indicator.Indicator.new("tinkergame", icon, Indicator.IndicatorCategory.APPLICATION_STATUS)
    tray.set_title(title)
    tray.set_menu(menu)
    tray.set_status(Indicator.IndicatorStatus.ACTIVE)
    Gtk.main()


if len(sys.argv) > 1:
    main(*sys.argv[1:])
