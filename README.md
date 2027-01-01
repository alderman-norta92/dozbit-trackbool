# Dozbit

A little trackball character who rolls, naps, and pretends to be asleep when
you're not looking.

## Linux / Arch Linux (QML)

The QML version runs as a regular Wayland window, including under niri. On a
Raspberry Pi 500, install Qt Quick and the Wayland platform plugin:

```sh
sudo pacman -S qt6-declarative qt6-wayland
./run-qml.sh
```

Drag Dozbit to roll, flick to coast, tap to hop, and use a two-finger twist to
spin him. Mischief can be toggled in the window. Niri treats him as an ordinary
window, so floating behavior can be configured in your niri window rules.

This version intentionally does not send scroll events to other applications:
Wayland does not allow an ordinary client to inject input into other windows.
The original macOS implementation and its system-scroll feature remain below.

## Original macOS app

<p>
  <img src="docs/nap.png" width="300" alt="Animation: Dozbit, a purple ball with zigzags resting on two coral rollers, falls asleep, then opens one eye to check on you">
</p>

He's made for touch screens, and works with a mouse or trackpad too.

| You do | Dozbit does |
|---|---|
| Swipe him | The surface sticks to your finger and the frontmost app scrolls with it |
| Flick him | He keeps rolling, the page coasts, and the clicks slow down like a roulette wheel |
| Touch him while he rolls | You catch him |
| Tap him | He hops, and winks |
| Twist with two fingers | He spins in place, just for fun |
| Rest a finger on him | He loves it. He'll deny it afterwards |
| Leave him alone | He gets up to things |
| Touch him mid-mischief | Caught! |
| Drag his rollers | Moves him |

His roller tips glow pink at rest, apricot at speed and lilac when he's petted.

**He never gets in your way.** Tricks are only ever looks: they stop the moment
you touch him, and they never scroll, move him or make a sound. If you'd rather
he behaved, turn off **Mischief** in the menu bar.

## Build and run (macOS)

You need Xcode 27 or later (he uses the macOS 27 SDK for direct touch). The
deployment target is macOS 14.

```sh
./build.sh run      # builds build/Dozbit.app and opens it
```

He lives in the menu bar, with settings for clicks, mischief, direction and speed.

### Before you allow him: the scary macOS warning

To scroll other apps, Dozbit needs a permission that macOS words very strongly.
Since macOS 27.3 it's called **System & App Protection Override**, and macOS warns
that your Mac "will not be able to keep your data private and secure" if you allow
it. Earlier versions call it Accessibility or something similar.

The warning is accurate about the permission: it would let an app control your Mac
and see what's on it. macOS has no smaller "just let it scroll" option that we know
of. Here is what Dozbit does with it:

- He sends scroll events to the frontmost app. That's all he uses it for.
- To know where to scroll, he looks up the position of that app's front window.
- He doesn't read your screen, your typing or your files, and he makes no network
  connections.

You don't have to take our word for it: the scrolling is all in
[`ScrollInjector.swift`](Sources/DozbitApp/ScrollInjector.swift), and it's short.
**Whether that's a fair trade is your decision.** Without the permission he still
rolls, naps and gets up to things; he just can't scroll your apps.

- **If macOS doesn't ask**, choose *Allow Scrolling…* in his menu,
  or open System Settings > Privacy & Security and add `Dozbit.app` yourself.
- **Choose Apps**, in the same warning, limits an app to the ones you pick. We
  haven't confirmed that his scrolling works that way.
- **An outline or icon at the notch or in the menu bar** while you scroll is macOS
  showing that an app is controlling another one. It stays for a minute or two. To
  turn it off for Dozbit, click the ⓘ next to him in the same settings list and
  turn off **Live Activity**. A small menu bar icon may remain.
- **If you rebuild him**, macOS may treat him as a new app and need permission again.
- **To take it back**, remove him from the same list.

A log of input on his own panel, for tuning latency, is off by default. To turn it
on: `defaults write studio.darkroom.dozbit eventLog -bool YES`, then relaunch.

## Make him yours

He's meant to be copied. There are no image files or 3D models in the app; he's
all drawn in code, so a new character is mostly new numbers.

<p>
  <img src="docs/sly.png" width="150" alt="Resting: one eye closed, one eye on you">
  <img src="docs/caught.png" width="150" alt="Caught: both eyes wide open">
  <img src="docs/petted.png" width="150" alt="Petted: eyes closed in happy arches">
  <img src="docs/back.png" width="150" alt="From behind: uneven zigzags">
</p>

| To change | Look at |
|---|---|
| Colours and pattern | the colours, `ZIGZAGS` and `skin` in `DozbitShader.swift` |
| Eyes and mouth | `eye` and `face` in `DozbitShader.swift` |
| Expressions | `DozbitFace.swift` |
| Tricks | `DozbitTricks.swift`: a trick is a short list of timed changes |
| What he sits on | `roller` and `base` in `DozbitShader.swift` |
| How he rolls | `DozbitModel.swift` |

See your changes without launching the app:

```sh
swift run Dozbit --snapshot out.png caught     # sly, other, awake, asleep, caught, petted
swift run Dozbit --film out.png nap            # nap, watch, lookout, wink, recoil
```

## How it works

- **Input** (`TouchSurfaceView`): on macOS 27, screen touches only reach gesture
  recognizers. `DirectTouchRecognizer` claims a touch the instant it lands;
  otherwise macOS turns fingers into mouse clicks and holds taps until the
  finger lifts.
- **Rendering** (`DozbitShader`): one Metal fragment shader, with an exact ball, a
  ray-marched base and a live painted face. A frame is drawn the moment a finger moves.
- **Prediction**: he measures touch-to-screen time and draws the ball that far
  ahead of a moving finger.
- **Scrolling** (`ScrollInjector`): sends pixel-precise scroll events, with
  trackpad-style gesture and momentum phases, to the middle of the frontmost
  app's front window.
- **Focus** (`TouchletPanel`): a non-activating panel, so the app you're working
  in stays frontmost.

`swift test` checks the physics, and that mischief never scrolls.

## License

[MIT](LICENSE), all of it: the code, the character and the name. Copy him, change
him, ship him.
