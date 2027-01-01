#!/bin/sh
set -eu
cd "$(dirname "$0")"

if ! command -v qml >/dev/null 2>&1; then
    printf '%s\n' "Qt Quick runtime 'qml' not found. On Arch Linux install: sudo pacman -S qt6-declarative qt6-wayland qt6-shadertools" >&2
    exit 1
fi

if command -v qsb >/dev/null 2>&1; then
    QSB=$(command -v qsb)
elif [ -x /usr/lib/qt6/bin/qsb ]; then
    QSB=/usr/lib/qt6/bin/qsb
else
    printf '%s\n' "Qt shader baker 'qsb' not found. Install qt6-shadertools." >&2
    exit 1
fi

SHADER_SOURCE=qml/shaders/ball.frag
SHADER_BINARY=qml/shaders/ball.frag.qsb
if [ ! -f "$SHADER_BINARY" ] || [ "$SHADER_SOURCE" -nt "$SHADER_BINARY" ]; then
    "$QSB" --glsl "100 es,120,150" --hlsl 50 --msl 12 -o "$SHADER_BINARY" "$SHADER_SOURCE"
fi

exec qml qml/main.qml
