# deckOS privacy policy

Last updated: 12 December 2026

deckOS is a remote control for your Mac: the deckOS app on your iPad or iPhone (DeckRemote) talks
to the deckOS app on your Mac (DeckHost). It is open source; everything below can be checked in
this repository.

## The short version

- deckOS has no accounts, no servers of its own, no ads, no analytics and no tracking.
- The developer collects no data from the apps. Nothing about you or your use of deckOS is sent to
  the developer.
- Your iPad or iPhone talks only to your own Mac, over your local network or your own VPN.

## What stays on your devices

- **Pairing.** When you pair, the Mac and the iPad or iPhone exchange keys. Each device keeps its
  key in its own Keychain. The Mac keeps a list of paired devices and your key layout
  (`devices.json`, `config.json`) in its Application Support folder.
- **Camera.** The iPad or iPhone uses the camera only to scan the pairing QR code shown on your Mac.
  No picture is stored or sent anywhere.
- **Local network.** The iPad or iPhone uses the local network only to find your Mac (Bonjour,
  `_deckos._tcp`) and connect to it. The connection is encrypted and only paired devices are
  accepted. If you connect from outside your home through your own VPN, the traffic goes through
  that VPN to your Mac; deckOS does not run a relay.
- **Dashboard tiles.** Tiles such as Mac stats, Calendar, Now Playing, Claude Code and Codex
  usage are read on your Mac and shown only on your paired devices. The default layout includes a
  calendar tile, so the Mac app asks for Calendar access at first launch (it only reads events);
  you can say no or remove the tile.
- **Claude Code and Codex.** deckOS reads files and runs commands of your own Claude Code and
  Codex installs on your Mac, and receives their status on `127.0.0.1` only. deckOS sends none of
  this to the developer or to any other server. Those tools talk to their own services under
  your own account, as they always do.
- **OBS, MIDI and OSC.** If you set them up, deckOS talks to OBS on `127.0.0.1`, sends MIDI only
  to apps on the same Mac, and sends OSC only to addresses on your local network.

## When the Mac app goes online

The Mac app makes these internet requests, and only these:

- **Weather tile** (on the default Home page; remove the tile to stop it): the city name, set in
  the Mac app's settings (Istanbul until you change it), goes to the Open-Meteo geocoding
  service (`geocoding-api.open-meteo.com`) to find its coordinates, then those coordinates go to
  the Open-Meteo forecast service (`api.open-meteo.com`) for the forecast. Open-Meteo needs no
  account or key. See [open-meteo.com/en/terms](https://open-meteo.com/en/terms).
- **Now Playing cover art** (on the default layout; remove the tile to stop it): the album cover
  that Spotify reports is downloaded from Spotify's image server (`i.scdn.co`), without cookies.
- **Update checks:** the Mac app checks for new versions once a day, and when you click Check for
  Updates, by downloading the update feed from GitHub
  (`github.com/efegunay/deckOS/releases`). If you choose to install an update, it is downloaded
  from the same place. No system profile is sent.

Like any internet request, these services can see your Mac's IP address. The iPad and iPhone apps
make no internet requests of their own.

## TestFlight

If you test deckOS through Apple's TestFlight, Apple may share with the developer the information
TestFlight collects, such as your name or email as a tester, crash reports, and feedback you choose
to send. Apple's handling of that data is described in Apple's privacy policy and in the TestFlight
app.

## Children

deckOS is not directed at children and collects no data from anyone.

## Changes

If this policy changes, the new version will be published here, with its date at the top. The
history of this file is in the repository.

## Contact

Questions: open an issue at
[github.com/efegunay/deckOS/issues](https://github.com/efegunay/deckOS/issues).
