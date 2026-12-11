#!/usr/bin/env python3
"""RayburstCache: unfinished downloads staged in --temp-files-dir.

Needs only the engine and Python: a loopback server that honours byte ranges.
Checks that a download is staged and then published, that pausing, resuming
and restarting the engine keep its bytes, that cancelling frees the cache,
that downloads stay in the cache they began in when the cache is changed,
that a task begun without a cache resumes in place, and that the record of a
deleted download is forgotten.
"""

from __future__ import annotations

import os
import re
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from core.engine import EngineProcess
from core.report import run_validation
from core.runtime import RunDirectory, create_payload, sha256

PAYLOAD_SIZE = 8 * 1024 * 1024
# Slow enough to pause or cancel halfway, fast enough to finish in seconds.
LIMIT = {"max-download-limit": "2M"}


class RangeHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    root = Path()

    def log_message(self, format: str, *args: object) -> None:
        pass

    def do_HEAD(self) -> None:
        self.serve(body=False)

    def do_GET(self) -> None:
        self.serve(body=True)

    def serve(self, body: bool) -> None:
        path = self.root / self.path.split("?", 1)[0].lstrip("/")
        if not path.is_file():
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        size = path.stat().st_size
        start, end = 0, size - 1
        match = re.fullmatch(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        if match:
            start = int(match.group(1))
            end = int(match.group(2)) if match.group(2) else size - 1
        self.send_response(206 if match else 200)
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(end - start + 1))
        if match:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.end_headers()
        if not body:
            return
        with path.open("rb") as source:
            source.seek(start)
            remaining = end - start + 1
            try:
                while remaining:
                    chunk = source.read(min(remaining, 64 * 1024))
                    self.wfile.write(chunk)
                    remaining -= len(chunk)
            except (BrokenPipeError, ConnectionResetError):
                pass


class QuietServer(ThreadingHTTPServer):
    def handle_error(self, request: object, client_address: object) -> None:
        pass  # the engine drops connections when it pauses or cancels


def files_below(directory: Path) -> list[Path]:
    return sorted(path for path in directory.rglob("*") if path.is_file())


def wait_progress(engine: EngineProcess, gid: str) -> None:
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        status = engine.rpc.call("aria2.tellStatus", [gid])
        if status["status"] == "active" and int(status["completedLength"]) > 0:
            return
        time.sleep(0.05)
    raise TimeoutError(f"Task {gid} made no progress")


def pause_halfway(engine: EngineProcess, gid: str) -> int:
    wait_progress(engine, gid)
    engine.rpc.call("aria2.pause", [gid])
    paused = engine.rpc.wait_status(gid, "paused")
    completed = int(paused["completedLength"])
    if not 0 < completed < PAYLOAD_SIZE:
        raise RuntimeError(f"Pause kept {completed} of {PAYLOAD_SIZE} bytes")
    return completed


def resume_keeping(engine: EngineProcess, gid: str, kept: int) -> None:
    """Unpauses and checks that the download continues from its kept bytes."""
    engine.rpc.call("aria2.changeOption", [gid, {"max-download-limit": "0"}])
    engine.rpc.call("aria2.unpause", [gid])
    status = engine.rpc.call("aria2.tellStatus", [gid])
    if int(status["completedLength"]) < kept:
        raise RuntimeError(f"Resume started over: {kept} -> {status['completedLength']} bytes")
    engine.rpc.wait_complete(gid, 30)


def validate(run: RunDirectory, engine_path: Path | None) -> dict[str, object]:
    expected = create_payload(run.fixtures / "payload.bin", PAYLOAD_SIZE)
    handler = type("Handler", (RangeHandler,), {"root": run.fixtures})
    server = QuietServer(("127.0.0.1", 0), handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    uri = f"http://127.0.0.1:{server.server_port}/payload.bin"
    cache = run.root / "temp-files"
    cached = ["--temp-files-dir=" + str(cache)]
    session = run.state / "cache.session"
    with_session = [f"--save-session={session}", f"--input-file={session}"]
    session.touch()
    engine = EngineProcess(run, "cache", engine_path)
    results: dict[str, object] = {}

    def check_published(name: str) -> None:
        if sha256(engine.download_dir / name) != expected:
            raise RuntimeError(f"{name}: published file digest mismatch")
        if files_below(cache):
            raise RuntimeError(f"{name}: cache not freed: {files_below(cache)}")
        if any(cache.iterdir()):
            raise RuntimeError(f"{name}: empty staging directories left in the cache")

    try:
        engine.start(cached + with_session)

        # Staged while unfinished, then moved to its destination.
        gid = engine.add_uri(uri, {**LIMIT, "out": "staged.bin"})
        wait_progress(engine, gid)
        staged = files_below(cache)
        if [path.name for path in staged] != ["staged.bin"]:
            raise RuntimeError(f"Unfinished file not staged in the cache: {staged}")
        if (engine.download_dir / "staged.bin").exists():
            raise RuntimeError("Unfinished file written to its destination")
        engine.rpc.call("aria2.changeOption", [gid, {"max-download-limit": "0"}])
        engine.rpc.wait_complete(gid, 30)
        check_published("staged.bin")
        results["publish"] = "staged then moved"

        # Pause and resume keep the staged bytes.
        gid = engine.add_uri(uri, {**LIMIT, "out": "paused.bin"})
        kept = pause_halfway(engine, gid)
        resume_keeping(engine, gid, kept)
        check_published("paused.bin")
        results["pauseResume"] = {"keptBytes": kept}

        # A restart restores the paused task from its staged file.
        gid = engine.add_uri(uri, {**LIMIT, "out": "restarted.bin"})
        kept = pause_halfway(engine, gid)
        engine.rpc.call("aria2.saveSession")
        engine.stop()
        engine.start(cached + with_session)
        restored = engine.rpc.wait_status(gid, "paused")
        if int(restored["completedLength"]) != kept:
            raise RuntimeError(f"Restart lost progress: {kept} -> {restored['completedLength']}")
        resume_keeping(engine, gid, kept)
        check_published("restarted.bin")
        results["restart"] = {"keptBytes": kept}

        # Cancelling removes the partial file and its staging directory.
        gid = engine.add_uri(uri, {**LIMIT, "out": "cancelled.bin"})
        wait_progress(engine, gid)
        engine.rpc.call("aria2.forceRemove", [gid])
        engine.rpc.wait_status(gid, "removed")
        deadline = time.monotonic() + 5
        while (files_below(cache) or any(cache.iterdir())) and time.monotonic() < deadline:
            time.sleep(0.05)
        if files_below(cache) or any(cache.iterdir()):
            raise RuntimeError(f"Cancel left files in the cache: {files_below(cache)}")
        if (engine.download_dir / "cancelled.bin").exists():
            raise RuntimeError("Cancel published its partial file")
        results["cancel"] = "cache freed"

        # A new cache leaves started downloads where they are staged, across a
        # restart too: the saved queue holds two, and the second one is added
        # after the first has opened the resume records.
        newer = run.root / "temp-files-new"
        newer.mkdir()  # as the desktop app does before starting the engine
        queued = engine.add_uri(uri, {**LIMIT, "out": "queued.bin"})
        queued_kept = pause_halfway(engine, queued)
        gid = engine.add_uri(uri, {**LIMIT, "out": "pinned.bin"})
        kept = pause_halfway(engine, gid)
        engine.rpc.call("aria2.saveSession")
        engine.stop()
        engine.start(["--temp-files-dir=" + str(newer)] + with_session)
        for task, size in ((queued, queued_kept), (gid, kept)):
            restored = engine.rpc.wait_status(task, "paused")
            if int(restored["completedLength"]) != size:
                raise RuntimeError(
                    f"Changing the cache lost progress: {size} -> {restored['completedLength']}"
                )
        resume_keeping(engine, queued, queued_kept)
        resume_keeping(engine, gid, kept)
        check_published("queued.bin")
        check_published("pinned.bin")
        if newer.exists() and files_below(newer):
            raise RuntimeError(f"Downloads moved to the new cache: {files_below(newer)}")
        results["changedCache"] = {"keptBytes": [queued_kept, kept]}

        # A download begun without a cache resumes in place once one is set.
        engine.stop()
        engine.start(with_session)
        gid = engine.add_uri(uri, {**LIMIT, "out": "in-place.bin"})
        kept = pause_halfway(engine, gid)
        engine.rpc.call("aria2.saveSession")
        engine.stop()
        engine.start(cached + with_session)
        engine.rpc.wait_status(gid, "paused")
        resume_keeping(engine, gid, kept)
        check_published("in-place.bin")
        results["inPlace"] = {"keptBytes": kept}

        # A removed download keeps its record while its file remains; once the
        # file is deleted, the next engine forgets the record.
        engine.stop()
        engine.start(with_session)
        gid = engine.add_uri(uri, {**LIMIT, "out": "deleted.bin"})
        pause_halfway(engine, gid)
        engine.rpc.call("aria2.remove", [gid])
        engine.rpc.wait_status(gid, "removed")
        engine.stop()
        for leftover in engine.download_dir.glob("deleted.bin*"):
            leftover.unlink()
        forgotten = "Forgot resume data of 1 deleted file(s)"
        before = engine.engine_log.read_text(encoding="utf-8", errors="replace").count(forgotten)
        engine.start(cached + with_session)
        gid = engine.add_uri(uri, {**LIMIT, "out": "after.bin"})  # opens the records
        wait_progress(engine, gid)
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            log = engine.engine_log.read_text(encoding="utf-8", errors="replace")
            if log.count(forgotten) > before:
                break
            time.sleep(0.05)
        else:
            raise RuntimeError("The record of a deleted download was kept")
        engine.rpc.call("aria2.changeOption", [gid, {"max-download-limit": "0"}])
        engine.rpc.wait_complete(gid, 30)
        check_published("after.bin")
        results["forgetDeleted"] = "record dropped"

        log = engine.engine_log.read_text(encoding="utf-8", errors="replace")
        if "shorter than its record" in log:
            raise RuntimeError("A kept partial file was downloaded again")
        return results
    finally:
        engine.stop()
        server.shutdown()
        server.server_close()
        thread.join()


if __name__ == "__main__":
    os.umask(0o022)
    raise SystemExit(run_validation("http-cache", validate))
