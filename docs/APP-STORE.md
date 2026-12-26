# The Mac App Store version

"Mooring: Remote Desktop" on the Mac App Store is built from this repository with `MOORING_STORE` set. The free download on GitHub stays the full version. The two are separate apps: they have their own bundle IDs, settings and pairings.

| | GitHub download | Mac App Store |
| --- | --- | --- |
| Bundle ID | `dev.maclink.launcher` | `dev.mooring.Mooring` |
| View and share between Macs, sound, clipboard | Yes | Yes |
| Linux desktops, SSH, command-line tool | Yes | No |
| Internet Links | Source builds only | No |
| Display matched to the viewing Mac | Yes | No, it needs a private macOS API |
| Trackpad gestures on the sharing Mac | Yes | No, they need private event fields |
| Updates | Sparkle | App Store |
| App Sandbox | No | Yes |

`app/MooringEdition.swift` names the differences. Code that only one version may contain is behind `#if MOORING_STORE`.

## Things to know

- Both versions listen on TCP 45900, so only one of them can share on a Mac at a time.
- The versions connect to each other only when both require post-quantum key exchange: preview 47 or later.
- In the sandbox, sending input needs only the permission that `CGRequestPostEventAccess` asks for. macOS lists it under Accessibility. The App Store version uses no other Accessibility function.
- Its files are in `~/Library/Containers/dev.mooring.Mooring`.

## Build and package

```sh
BUILD=53 scripts/appstore.sh build
scripts/appstore.sh package Mooring.provisionprofile
```

`build` makes a sandboxed app to try on this Mac and checks the finished program for parts that Apple refuses or that this version leaves out. Each upload needs a higher `BUILD`.

`package` signs for App Store Connect. It needs the Apple Distribution and Mac installer certificates and a logged-in session, because macOS may ask to use the keys. It uses only the script, `build/app-store` and `dist/app-store`, so it can run on another Mac.

## The App Store page

The words are in `build/app-store/listing/listing.json` and the pictures beside it.

```sh
scripts/appstore.sh pictures REMOTE.png       # draw the pictures again
python3 build/app-store/listing/listing.py    # what would change; --apply writes it
python3 build/app-store/listing/submit.py     # is it ready; --submit sends it to Apple
```

The pictures show real Mooring windows with made-up Macs. `REMOTE.png` is what the other Mac appears to show; use nothing private.

Apple lets only a person create the app, publish the App Privacy answers and answer the encryption and China questions. That is done on the App Store Connect website.

Mooring includes its own encryption, built from published standards. Apple asks for a French declaration form before such an app is sold in France, so `not_sold_in` leaves France out until there is one.
