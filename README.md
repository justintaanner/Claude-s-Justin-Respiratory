# Wheelhouse

An iPod for the browser. Settings > iPod switches between the 2001 original (one-colour screen) and the 2007 Classic in silver or black (colour screen, Cover Flow).
It plays your Spotify library once you sign in. Until then it plays invented sample songs, generated as they play.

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
- `src/spotify.js`: Spotify sign-in, library and playback
- `src/audio.js`: shared audio output and the click sound

## Spotify

`src/spotify.js` holds sign-in, library and playback. To use it:

1. In the Spotify developer dashboard, add the page's exact address (ending in `/`) as a Redirect URI, and tick Web API and Web Playback SDK.
2. Open the page there and choose Sign in to Spotify. Premium is required, and the dashboard's app limits who can sign in.

Music plays in the page by default. Settings > Play On sends it to another Spotify device instead.
It loads up to 500 saved albums and 1,000 liked songs. Spotify only shares the songs in playlists you own or collaborate on.

## Credits

`fonts/ChicagoFLF.woff2` is Robin Casady's ChicagoFLF, which its designer placed in the public domain.

iPod is a trademark of Apple. This is an unofficial personal project.
