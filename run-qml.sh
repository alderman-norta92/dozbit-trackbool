#!/bin/sh
set -eu
cd "$(dirname "$0")"

if ! command -v qml >/dev/null 2>&1; then
    printf '%s\n' "Qt Quick runtime 'qml' not found. On Arch Linux install: sudo pacman -S qt6-declarative qt6-wayland" >&2
    exit 1
fi

exec qml qml/main.qml
