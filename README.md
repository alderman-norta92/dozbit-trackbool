# Dozbit

A little trackball for your Mac that scrolls whatever you're working in, and
pretends to be asleep when you're not looking.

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

## Build and run

You need Xcode 27 or later (he uses the macOS 27 SDK for direct touch). The
deployment target is macOS 14.

```sh
./build.sh run      # builds build/Dozbit.app and opens it
```

He lives in the menu bar, with settings for clicks, mischief, direction and speed.

**Accessibility permission.** macOS asks for this on first launch. Dozbit needs it
to send scroll events to other apps. The app is signed locally, so macOS may ask
again after you rebuild.

**Privacy.** Dozbit makes no network connections. He looks up the frontmost app's
window position so he knows where to scroll. A log of input on his own panel, for
tuning latency, is off by default:
`defaults write studio.darkroom.dozbit eventLog -bool YES`, then relaunch.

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
