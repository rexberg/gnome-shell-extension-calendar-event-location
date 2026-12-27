UUID := calendar-event-location@rexberg
ZIP  := $(UUID).shell-extension.zip
DEST := $(HOME)/.local/share/gnome-shell/extensions/$(UUID)

.PHONY: pack install link uninstall clean test

# Build the zip to upload to https://extensions.gnome.org/upload/
pack: $(ZIP)

$(ZIP): metadata.json extension.js eds.js stylesheet.css LICENSE
	gnome-extensions pack --force --extra-source=eds.js --extra-source=LICENSE .

# Install the packed zip (like a user installing from extensions.gnome.org)
install: pack
	rm -rf $(DEST)
	gnome-extensions install --force $(ZIP)

# Development: symlink this checkout as the installed extension
link:
	rm -rf $(DEST)
	ln -s $(CURDIR) $(DEST)

uninstall:
	rm -rf $(DEST)

clean:
	rm -f $(ZIP)

# Run the extension in headless GNOME Shell 45-51 (Podman, Fedora images)
test:
	test/run-tests.sh
