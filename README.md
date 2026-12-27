# Calendar Event Location

[![Test](https://github.com/rexberg/gnome-shell-extension-calendar-event-location/actions/workflows/test.yml/badge.svg)](https://github.com/rexberg/gnome-shell-extension-calendar-event-location/actions/workflows/test.yml)

A GNOME Shell extension that shows the **location** of calendar events in the
date menu (click the clock in the top bar). GNOME shows each event's title and
time but not where it takes place; this adds the location underneath.

## How it works

GNOME's calendar service (`gnome-shell-calendar-server`) passes the Shell only
an event's id, title and times. The extension reads the full event from
Evolution Data Server over D-Bus (`CalendarFactory.OpenCalendar` and then
`Calendar.GetObject`) and takes its `LOCATION`. It works with every calendar
GNOME's calendar shows: GNOME Online Accounts (Google, Nextcloud, Microsoft),
Evolution and GNOME Calendar.

Lookups are asynchronous and cached; the cache is cleared whenever the calendar
reports changes. It needs no extra libraries.

## Compatibility

GNOME Shell 45–51, each tested with `make test` (below). The extension wraps
an internal method of the date menu (`EventsSection._reloadEvents`), so each new
GNOME version needs testing before it's added to `metadata.json`.

## Install

From [extensions.gnome.org](https://extensions.gnome.org/), or from source:

```sh
make install     # pack and install the zip
```

Then log out and back in (Wayland) or press Alt+F2, `r`, Enter (X11), and run:

```sh
gnome-extensions enable calendar-event-location@rexberg
```

## Development

```sh
make link        # symlink this checkout as the installed extension
make pack        # build calendar-event-location@rexberg.shell-extension.zip
journalctl --user -f -o cat /usr/bin/gnome-shell   # watch for errors
```

### Testing across GNOME versions

```sh
make test                  # all supported versions
test/run-tests.sh 48 51    # just some
```

Needs Podman. GitHub Actions runs the same tests (`.github/workflows/test.yml`) on every push and pull request, and weekly. For each GNOME version, `test/run-tests.sh` builds a Fedora
image with that GNOME Shell (about 1 GB each, cached as
`localhost/calendar-event-location-test:fNN`). It seeds a local calendar with
three events: one whose location has an escaped comma, a recurring one, and one
with no location. It then starts GNOME Shell headless with `--unsafe-mode`,
opens the date menu through `org.gnome.Shell.Eval` and checks the labels. It
also checks that disabling the extension removes them and re-enabling brings
them back. To add a version, map it to a Fedora release in `run-tests.sh`.

Styling: the location label has the classes `event-time event-location`; see
`stylesheet.css`.

## License

GPL-2.0-or-later. See [LICENSE](LICENSE).
