# iPhone and iPad publisher content updates

The Xcode Runner target defaults to a full offline bundle. For separate delivery, set these build settings on a Release build or archive.

| Setting | Value |
| --- | --- |
| `STUDYBIBLE_CONTENT_MODE` | `bridge` seeds the persistent library from embedded files. `split` excludes the indexed files from the app. |
| `STUDYBIBLE_CONTENT_OBJECTS` | A persistent publisher staging directory on the build Mac. |
| `STUDYBIBLE_CONTENT_URL` | The HTTPS directory from which the app can download those objects by SHA-256. |

Run the bridge release first for existing users. Opening it prepares an offline store in Application Support, excluded from iCloud Backup. A user who skips the bridge or installs fresh needs the initial library download and sufficient device storage. A split build fetches missing or changed objects during library preparation. Once prepared, books and recordings remain available offline.

The build preserves Flutter asset keys, stages each distinct object once, and checks the Bible and publisher catalogs. The index ships inside the signed app. When publishing, sync new objects to the HTTPS directory before releasing the matching app. Serve the object bytes unchanged and allow HTTP range requests for interrupted downloads. Keep older published objects available to supported app versions. A catalog change currently travels in a small app update.

For an existing installation, test an update with networking disabled, then change one recording and verify only its digest is requested. Include Bible playback from the phone and Apple Watch, eLibrary reading and narration, and opening an existing Journal note. Compare the store download separately from the uncompressed signed app size.
