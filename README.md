# Melodee

A basic audio file player built for iOS.

### LRCLIB on iOS

Set `LRCLIB_APP_ID` in the Xcode Cloud workflow environment to Melodee’s public client application ID. The post-clone script embeds it in the iOS app only. For local builds, supply the same user-defined build setting to Xcode. Never use a server API key. Without the ID, lyrics remain local.

Lookup is manual and sends the song title, artist and available album and duration to [LRCLIB](https://lrclib.net/privacy). Responses are cached on device, independently of the audio file.
