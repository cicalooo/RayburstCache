# Transfer validation

Manual integration tests exercise the executable through its CLI and JSON-RPC.
They are separate from CTest and never enter the engine runtime. Python 3.11+
is required. Local servers and controlled faults provide reproducible coverage;
public media sources provide independent interoperability checks.

| Module | Native test tools | Distinct coverage |
| --- | --- | --- |
| HTTP | Caddy, WireMock, Toxiproxy | Ranges, response filenames, redirects, conflicts, credentials, overload, recovery |
| SFTP | OpenSSH or SFTPGo, Toxiproxy | Authentication, host keys, interruption, recovery |
| Metalink | WireMock | Mirrors, checksums, selection, failure handling |
| Media | FFmpeg, ffprobe, OpenSSL, Caddy, WireMock | HLS/DASH, origin-scoped headers, stable track IDs, encryption, clocks, recording, recovery |

Run local modules independently or sequentially:

```sh
python3 tools/transfer_validation/run.py media
python3 tools/transfer_validation/run.py all
```

Use `--engine PATH` to select a binary and `--keep-artifacts` to retain successful
local payloads. Failed runs always retain their state. Results, logs and payloads
live under `build/transfer-validation`. Shared helpers own process control,
hashing and native media inspection; protocol-specific scenarios remain separate.

The download cache (`--temp-files-dir`) needs only Python as well:
`python3 tools/transfer_validation/http/cache.py --engine PATH` checks that an
unfinished file is staged and then moved to its destination, that pause, resume
and an engine restart keep its bytes, that a download begun without a cache
resumes in place, and that cancelling frees the cache.

For a quick executable check requiring only Python, run
`python3 tools/transfer_validation/http/smoke.py --engine PATH`. It downloads a
loopback fixture through both CLI and RPC, verifies file checksums and checks
clean shutdown. Use the packaged executable to catch build configuration defects
that a version query or a differently configured unit-test build cannot expose.

The dependency lock pins Caddy and Toxiproxy for Windows x64 and macOS ARM64.
WireMock requires Java 17+; Java 21 LTS is suitable. Other modules require their
listed tools; encryption uses OpenSSL 3. Unpinned hosts fail
explicitly. Windows helpers run without opening console windows.

SFTP uses an isolated OpenSSH instance on POSIX and pinned SFTPGo portable mode
on Windows x64. Both bind to loopback and use fixture keys; SFTPGo creates only
an in-memory account rooted at the fixture directory. No system service or user
configuration is changed.

Public media validation is opt-in and is excluded from `run.py all`:

```sh
python3 tools/transfer_validation/media/public.py
python3 tools/transfer_validation/media/public.py --case dash-live
python3 tools/transfer_validation/media/public.py --suite all
```

The public runner requires curl, FFmpeg and ffprobe. It snapshots the executable,
selects modest representations, fully decodes outputs, checks source content,
and retains every artifact. See the [sources and acceptance plan](../../docs/media-e2e.md).
