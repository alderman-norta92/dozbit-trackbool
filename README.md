# Dozbit

A little animated trackball character who rolls, naps, and gets up to mischief.

<p>
  <img src="docs/nap.png" width="300" alt="Dozbit, a purple ball resting on two coral rollers">
</p>

## Arch Linux, niri, and Raspberry Pi 500

Install Qt Quick, the Wayland platform plugin, and Qt's shader baker:

```sh
sudo pacman -S qt6-declarative qt6-wayland qt6-shadertools
./run-qml.sh
```

Drag Dozbit to roll, flick to coast, tap to hop, and use a two-finger twist to
spin him. Mischief can be toggled in the window. Under niri he is a regular
Wayland window; configure floating behavior with your niri window rules.

The sphere is rendered by a Qt Quick `ShaderEffect`; its fragment shader is
`qml/shaders/ball.frag`. The launcher compiles it with `qsb` before starting
the QML app.

This version does not send scroll events to other applications. A normal
Wayland client cannot inject input into other windows.

## License

[MIT](LICENSE), including the code, character, and name.
