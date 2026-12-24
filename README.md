# Melodee

A basic audio file player built for iOS.

### MCP server

Melodee for Mac includes an MCP server, so AI agents on the same Mac can browse the folders in the sidebar, control playback, and edit files and tags. It is off by default: turn it on in **Melodee > Settings > MCP**, which also copies the configuration for clients such as Claude Code. Read-Only Mode stops agents changing files. It is in `MelodeeMac/MCP` and uses the [MCP Swift SDK](https://github.com/modelcontextprotocol/swift-sdk).

### LRCLIB

Set `LRCLIB_APP_ID` in the Xcode Cloud workflow environment to Melodee’s public client application ID. The post-clone script embeds it in both the iOS and macOS apps. For local builds, supply the same user-defined build setting to Xcode. Never use a server API key. Without the ID, iOS lyrics remain local and Mac uses anonymous access.

Lookup is manual and sends the song title, artist and available album and duration to [LRCLIB](https://lrclib.net/privacy). Responses are cached on device, independently of the audio file.
