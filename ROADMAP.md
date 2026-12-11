# RayburstCache roadmap

The first goals are done: the app is built from source with the engine vendored in `engine/`, and the cache was tested end to end on Arch Linux. Tested: HTTP and HLS downloads staged and moved into place, a save folder on another filesystem, pause and resume, an engine restart, Retry, and cancel. What is left:

## From the original goals

- [ ] Set the preferred save folder (previously `/data/downloads`) in Preferences → Downloads on each machine. It is a setting, not code.
- [ ] A `PKGBUILD` that builds from this repository, to replace `packaging/install.sh` on Arch.
- [ ] aarch64: `scripts/build-engine.sh` builds for the host, but no aarch64 build has been made or tested.
- [ ] Other distributions (Fedora, Debian/Ubuntu): the build and install scripts name Arch packages only. Document the runtime libraries for each distribution.
- [ ] Release builds of this fork. The engine links the system FFmpeg, so it is built on each machine. A portable bundle would need FFmpeg linked statically.
- [ ] Optional: let `packaging/install.sh --cache DIR` also set the app's default cache. Today it only creates the directory; the default stays `/mnt/FAST/rayburst/inprogress`.

## BitTorrent and ED2K leftovers

Every way to create or set up a BitTorrent or ED2K task was removed, but the code that only displays them stays, dormant:

- [ ] Frontend: the peers and trackers views in task details, the BitTorrent helpers in `src/shared/utils` and `src/composables`, the `addTorrent` API and store action, and GeoIP peer flags (`src/shared/utils/geoip.ts`).
- [ ] Backend: `services/tasks/bittorrent.rs`, `commands/geoip.rs`, the `addTorrent`/`getPeers` wrappers and BitTorrent types in `aria2/`, torrent handling in deep links and association cleanup, and the `.torrent` and magnet branches in `services/downloads`.
- [ ] Settings and text: the `extensionTorrentAction` key, BitTorrent options in `src/shared/aria2Options.json`, and about 87 BitTorrent strings in each of the 27 locales. Use batch scripts, as `AGENTS.md` asks.

## Engine

- [ ] FTP: aria2-next does not implement it (its README lists FTP as not provided). Adding it would be engine work.
- [ ] Transfer validation on Linux: the `http`, `sftp` and `media` modules need Caddy, Toxiproxy and SFTPGo, which `tools/transfer_validation/dependencies.lock` pins only for darwin-arm64 and windows-amd64. On Linux, only `metalink`, `http/smoke.py` and `http/cache.py` run.
- [ ] The engine's own dependency superbuild is untested. `scripts/build-engine.sh` uses system libraries plus a static GPAC.
- [ ] The record of a removed download is kept only while its partial file can be found, either beside its destination or in the current cache. If a download was removed while it was still staged in an earlier cache, its record is forgotten.

## App

- [ ] Windows and macOS: the names in the installer hooks and menus were changed, but nothing was built or tested.
- [ ] CI: `.github/workflows` are upstream's. They run on `main` and release with upstream's signing setup. Adapt them for the `cache` branch, building the engine from `engine/`.
- [ ] Updates: the in-app updater is off. Turning it back on needs this fork's own signing key, which means a new `plugins.updater.pubkey`, plus published releases.
- [ ] Running next to Rayburst: the extension API port (29110) does not fall back to a free port. The native-messaging host name is shared, because Rayburst Connect looks for it. A separate host name would need a modified extension.
- [ ] HLS/DASH from the extension waits for track selection, because "select before download" is on by default (upstream behaviour). Consider picking tracks automatically when the extension runs in background mode.
- [ ] Cache housekeeping: show how much space the cache uses and how much is free, and offer to remove partial files that no task owns (after a crash, for example).
