# Melodee

A basic audio file player built for iOS.

### LRCLIB

Set `LRCLIB_APP_ID` in the Xcode Cloud workflow environment to Melodee’s public client application ID. The post-clone script embeds it in both the iOS and macOS apps. For local builds, supply the same user-defined build setting to Xcode. Never use a server API key. Without the ID, iOS lyrics remain local and Mac uses anonymous access.

Lookup is manual and sends the song title, artist and available album and duration to [LRCLIB](https://lrclib.net/privacy). Responses are cached on device, independently of the audio file.
