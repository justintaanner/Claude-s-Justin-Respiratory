# Wheelhouse

A 2000s-style pocket music player for the browser: scroll wheel, menus and Cover Flow.
It currently plays a sample library of invented artists, with music generated as it plays.

## Run it

No build step or dependencies. Serve the folder and open it:

    python3 -m http.server 8000

Then visit http://localhost:8000. Opening `index.html` directly won't work, because browsers block modules from `file://`.

## Controls

| Wheel | Keyboard | Does |
|---|---|---|
| Spin | Up / Down | Scroll; volume on Now Playing |
| Centre | Enter | Select; on Now Playing, switch between volume and scrubbing |
| Menu (hold for home) | Escape | Back |
| Skip (hold to seek) | Left / Right | Previous / next track |
| Play | Space | Play or pause |

You can also tap rows and sleeves on the screen.

## Code

- `src/app.js`: screens, navigation and settings
- `src/wheel.js`: turns touch and mouse drags into steps and button presses
- `src/player.js`: queue, shuffle and repeat (`Player`), plus sample playback (`SamplePlayer`)
- `src/library.js`: sample albums and sleeves
- `src/audio.js`: shared audio output and the click sound

## Adding Spotify

Not built yet. It needs two pieces, swapped in at the top of `src/app.js`:

1. A library with the same async methods as `sampleLibrary` (the shapes are documented in `src/library.js`).
2. A `Player` subclass that sends the output methods to Spotify and reports its position.

It also needs a Spotify developer app and sign-in.
