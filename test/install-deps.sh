#!/bin/sh
# Installs the test dependencies; falls back to the Fedora archive for
# releases that have reached end of life.
set -eu
PKGS="gnome-shell evolution-data-server dbus-daemon dconf mesa-dri-drivers python3 glib2"
install() { dnf -y install --setopt=install_weak_deps=False $PKGS; }
if ! install; then
    echo ">>> Falling back to archives.fedoraproject.org"
    rm -f /etc/yum.repos.d/*cisco* /etc/yum.repos.d/*testing*
    sed -i -e 's/^metalink=/#metalink=/' \
        -e 's|^#baseurl=http://download.example/pub/fedora/linux|baseurl=https://archives.fedoraproject.org/pub/archive/fedora/linux|' \
        /etc/yum.repos.d/*.repo
    dnf clean all
    install
fi
dnf clean all
