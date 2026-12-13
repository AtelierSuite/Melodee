---
name: playlist-and-queue
description: "Build, update, and play Melodee playlists and queues from local, iCloud, or external library files. Use when the user asks to save the current queue as a playlist, create a playlist and start playing it, add tracks to a playlist, or manage queued tracks. Not for changing equalizer, speed, or audio mode settings."
---

# Playlists and Queue Workflows in Melodee

1. **Check iCloud download status before playing:** Each media file entity exposes whether it is downloaded locally. If a requested file is not downloaded locally, tell the user it is stored in iCloud and needs to be downloaded in Melodee before playback.
2. **Saving the current queue as a playlist:** First call the Get Melodee Now Playing tool to confirm the queue is not empty, then call the Create Playlist in Melodee tool with the requested name and leave Tracks empty so Melodee saves the active queue.
3. **Creating a playlist and playing it:** Call the Create Playlist in Melodee tool first, then pass the returned playlist to the Play Playlist in Melodee tool if the user also asked to start listening.
4. **Clearing queued tracks:** Only clear played or upcoming tracks with the Manage Melodee Queue tool when the user explicitly asks to clear them.
