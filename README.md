# RayburstCache

RayburstCache is a Linux download manager built from [Rayburst](https://github.com/AnInsomniacy/rayburst) by AnInsomniacy. It adds an IDM-style download cache: unfinished downloads are written to a fast drive and moved to their save folder only once complete. It downloads HTTP, HTTPS and SFTP files and HLS/DASH streams, from the [Rayburst Connect](https://github.com/AnInsomniacy/rayburst-connect) browser extension or added in the app. BitTorrent and ED2K are removed.

> [!NOTE]
> This is a personal fork, not a Rayburst release. Report problems with it here, not upstream. It is built and tested on Arch Linux only.

## How it differs from Rayburst

- **Download cache:** unfinished files stay on a fast drive and are moved into place on completion. See [How the cache works](#how-the-cache-works).
- **No BitTorrent or ED2K:** the engine is built without libtorrent and ED2K. The app has no torrent tab, no magnet, ED2K or Thunder handlers and no BitTorrent settings. Magnet and ED2K links are refused with a message.
- **Engine in the repository:** [aria2-next](https://github.com/AnInsomniacy/aria2-next) is vendored in `engine/` (git subtree) and built from source by `scripts/build-engine.sh`. No engine binaries are committed.
- **Its own identity:** the product name is RayburstCache, the binary is `rayburstcache` and the app ID is `dev.cicalooo.rayburstcache`. It installs to `/usr/lib/RayburstCache` and keeps its settings in `~/.local/share/dev.cicalooo.rayburstcache`, apart from an installed Rayburst.
- **No self-update:** the in-app updater is turned off. To update, pull this branch and rebuild.

Everything else is Rayburst's: HLS/DASH track selection and MP4/MKV output, browser-extension hand-off, speed limits and schedules, history, tray and lightweight mode, 27 languages.

## How the cache works

1. **Setting.** Preferences → Advanced → Temporary Files Directory sets the cache. The Linux default is `/mnt/FAST/rayburst/inprogress`. The app passes it to the engine as `--temp-files-dir`. Before every engine start it creates the directory and checks that it can write there. If it can't, downloads are written straight to their save folder and the app reports the error. Preferences refuses to save a directory that can't be used. Leave the field empty to turn the cache off.
2. **While downloading.** An HTTP, HTTPS or SFTP file is written to `<cache>/<hash of its save folder>/<name>`, with one directory per save folder so that equal names don't collide. HLS/DASH segments and remuxing use `<cache>/.rayburst-media/`. The task list shows the final path throughout.
3. **On completion.** The engine moves the file to its save folder:
   - If the cache and the save folder are on the same filesystem, the file is renamed.
   - Otherwise it is copied to a hidden `.name.aria2-moving` beside its destination, then renamed. Programs watching the save folder never see a half-copied file under its real name.

   The empty staging directory is removed afterwards. The download counts as complete only once the file is in place.

4. **Pause, resume, restart and Retry** continue from the cached partial file.
   - Each download stays in the cache it started in, so changing the setting does not strand downloads already under way.
   - A download that began before a cache was set finishes in place.
5. **Cancelling or deleting** an unfinished download removes its partial file and its staging directory.

## Build

On Arch Linux, install the toolchain and libraries:

```bash
sudo pacman -S --needed base-devel cmake ninja pkgconf rustup nodejs pnpm \
  curl openssl sqlite ffmpeg expat zlib webkit2gtk-4.1 gtk3 libayatana-appindicator
rustup default stable
```

Then build the engine and the app:

```bash
git clone -b cache https://github.com/cicalooo/RayburstCache.git
cd RayburstCache
pnpm install
scripts/build-engine.sh        # engine/ → src-tauri/binaries/aria2-next-<target>
pnpm tauri build --bundles rpm
```

`scripts/build-engine.sh`:

- builds GPAC statically, once, and links the system curl, OpenSSL, SQLite, FFmpeg, Expat and zlib;
- builds the engine in Release mode and strips it;
- names the Arch packages for anything missing;
- with `--test`, also runs the engine's unit tests; `--clean` rebuilds from scratch.

The engine links the system FFmpeg, so rebuild it after an FFmpeg soname bump.

## Install

```bash
packaging/install.sh                          # newest RPM from src-tauri/target/release/bundle/rpm
packaging/install.sh --bundle FILE.rpm --cache /path/to/cache
```

The install script:

- checks that the runtime libraries are present (`webkit2gtk-4.1 gtk3 libayatana-appindicator ffmpeg`) and stops with the `pacman` command if they are not;
- unpacks the bundle into `/usr/lib/RayburstCache`;
- links `/usr/bin/rayburstcache` and installs the desktop entry and icons;
- creates the cache directory.

It asks for `sudo`. An installed Rayburst in `/usr/lib/Rayburst` is left alone. `packaging/check-runtime.sh` runs the library check on its own.

To remove the app, run `packaging/uninstall.sh`. It refuses while RayburstCache is running, and it keeps your settings and the cache.

### Alongside Rayburst

RayburstCache and Rayburst can both be installed, but they share some things:

- **Engine RPC port 29100:** whichever app starts second moves to a free port on its own.
- **Extension API port 29110:** this port does not move. If Rayburst holds it, set another port in Preferences → Advanced → Extension API Port.
- **Browser connection:** both apps register the same native-messaging host (`dev.aninsomniacy.rayburst.browser`), because Rayburst Connect looks for that name. The app started last receives the extension's downloads.

Run one of them at a time.

## Develop and test

```bash
scripts/build-engine.sh        # the dev app needs the engine sidecar too
pnpm tauri dev

pnpm test                      # frontend unit tests (Vitest)
pnpm lint && npx vue-tsc --noEmit
(cd src-tauri && cargo clippy --all-targets && cargo test)
scripts/build-engine.sh --test # engine unit tests
(cd engine && python3 tools/transfer_validation/http/cache.py \
   --engine ../src-tauri/binaries/aria2-next-x86_64-unknown-linux-gnu)
```

`http/cache.py` checks the cache end to end against a loopback server: staging and publishing, pause and resume, engine restart, cancel, a changed cache, a download begun without a cache, and resume-record cleanup.

## Syncing with upstream

The `cache` branch started at Rayburst `v4.1.3`. The engine is aria2-next `v3.1.4`, squashed into `engine/`. The remotes are set up as follows; never push to either upstream:

```bash
git remote add upstream https://github.com/AnInsomniacy/rayburst.git
git remote add engine-upstream https://github.com/AnInsomniacy/aria2-next.git
git config remote.engine-upstream.tagOpt --no-tags   # engine tags collide with the app's v3.x tags
```

To take a new Rayburst release:

```bash
git fetch upstream --tags
git merge v4.1.4               # the release tag
```

Conflicts are most likely in the files that this fork changed for BitTorrent/ED2K removal, branding and the cache setting. Keep those changes. Run the tests and rebuild.

To take a new aria2-next release:

```bash
git subtree pull --prefix=engine engine-upstream v3.1.5 --squash
scripts/build-engine.sh --test
(cd engine && python3 tools/transfer_validation/http/cache.py --engine ../src-tauri/binaries/aria2-next-x86_64-unknown-linux-gnu)
```

Keep the cache code (`engine/src/http/HttpTask.*`, `engine/src/disk/File.*`, `engine/src/state/StateStore.*`, `engine/src/media/`) and the BitTorrent/ED2K removal when resolving conflicts. If the option list changed, regenerate the docs as `engine/AGENTS.md` describes:

```bash
python3 engine/docs/make_options_doc.py engine/build/rayburstcache/bin/aria2-next > engine/docs/options.md
python3 engine/docs/completion/make_bash_completion.py engine/build/rayburstcache/bin/aria2-next > engine/docs/completion/aria2-next
```

## Project layout

```
src/            Frontend (Vue 3, TypeScript, Pinia, Naive UI)
src-tauri/      Backend (Rust, Tauri 2); src/temp_cache.rs checks the cache
engine/         aria2-next, vendored by git subtree (C++20, CMake)
scripts/        build-engine.sh and upstream's release helpers
packaging/      install.sh, uninstall.sh, check-runtime.sh (Arch Linux)
docs/           Upstream documentation (media downloads, Linux display problems)
```

Planned work is in [ROADMAP.md](ROADMAP.md).

## Credits and license

RayburstCache is a fork of [Rayburst](https://github.com/AnInsomniacy/rayburst) by AnInsomniacy, used under the [MIT License](LICENSE). The download engine is [aria2-next](https://github.com/AnInsomniacy/aria2-next), also by AnInsomniacy, a fork of [aria2](https://github.com/aria2/aria2) licensed under the GNU GPL version 2 ([engine/COPYING](engine/COPYING)). It runs as a separate program next to the app. The browser extension is [Rayburst Connect](https://github.com/AnInsomniacy/rayburst-connect).

Changes in this fork are © cicalooo, under the same licenses as the code they change.
