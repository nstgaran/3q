#!/usr/bin/env python3
"""Materialize the pinned Android 1.1.10 resources with parallel download and build-cache support."""
import concurrent.futures
import contextlib
import hashlib
import json
import os
import pathlib
import subprocess
import sys
import threading
import time
import urllib.request
import zipfile

CHUNK = 1024 * 1024
RANGE_CHUNK = 8 * 1024 * 1024
DOWNLOAD_WORKERS = 16
APK_ROOTS = {"assets"}
SUPPLEMENT_ROOTS = {"data", "scenes"}


def digest_file(file):
    digest = hashlib.sha256()
    with file.open("rb") as stream:
        for chunk in iter(lambda: stream.read(CHUNK), b""):
            digest.update(chunk)
    return digest.hexdigest()


def log(message):
    print(message, flush=True)


def safe_target(content, relative, content_root=None):
    if (
        relative.is_absolute()
        or ".." in relative.parts
        or any(token in part for part in relative.parts for token in ("\\", ":"))
    ):
        raise ValueError(f"Unsafe resource path: {relative}")
    target = content.joinpath(*relative.parts)
    root_resolved = content_root if content_root is not None else content.resolve()
    if root_resolved not in target.resolve().parents:
        raise ValueError(f"Resource escaped bundle: {relative}")
    return target


def _download_single_stream(url, total_size, temporary):
    started = time.monotonic()
    with urllib.request.urlopen(url, timeout=120) as response, temporary.open("wb") as output:
        total = 0
        next_log = 32 * CHUNK
        while True:
            chunk = response.read(CHUNK)
            if not chunk:
                break
            total += len(chunk)
            if total > total_size:
                raise ValueError("Download exceeds pinned size")
            output.write(chunk)
            if total >= next_log or total == total_size:
                elapsed = max(0.001, time.monotonic() - started)
                speed = (total / (1024 * 1024)) / elapsed
                log(f"[resources] Downloaded {total / (1024 * 1024):.1f}/{total_size / (1024 * 1024):.1f} MB ({total * 100 / total_size:.1f}%, {speed:.1f} MB/s)")
                next_log += 32 * CHUNK


def _supports_ranges(url, total_size):
    req = urllib.request.Request(url, headers={"Range": "bytes=0-0"})
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return resp.status == 206 and total_size > RANGE_CHUNK
    except Exception:
        return False


def _download_parallel_ranges(url, total_size, temporary):
    started = time.monotonic()
    ranges = []
    offset = 0
    while offset < total_size:
        end = min(offset + RANGE_CHUNK - 1, total_size - 1)
        ranges.append((offset, end))
        offset = end + 1

    has_pwrite = hasattr(os, "pwrite")
    write_lock = threading.Lock()
    progress_lock = threading.Lock()
    downloaded = [0]
    next_log = [32 * CHUNK]

    fd = os.open(str(temporary), os.O_CREAT | os.O_TRUNC | os.O_RDWR | getattr(os, "O_BINARY", 0), 0o644)
    try:
        os.ftruncate(fd, total_size)

        def fetch_range(bounds):
            start, end = bounds
            expected = end - start + 1
            last_error = None
            for attempt in range(1, 5):
                try:
                    req = urllib.request.Request(url, headers={"Range": f"bytes={start}-{end}"})
                    with urllib.request.urlopen(req, timeout=90) as resp:
                        if resp.status != 206:
                            raise ValueError(f"Expected HTTP 206 Partial Content, got {resp.status}")
                        pos = start
                        remaining = expected
                        while remaining > 0:
                            buf = resp.read(min(CHUNK, remaining))
                            if not buf:
                                raise IOError(f"Unexpected EOF in range {start}-{end}")
                            if has_pwrite:
                                view = memoryview(buf)
                                offset_pos = pos
                                while view:
                                    written = os.pwrite(fd, view, offset_pos)
                                    if written <= 0:
                                        raise IOError("Short pwrite")
                                    view = view[written:]
                                    offset_pos += written
                            else:
                                with write_lock:
                                    os.lseek(fd, pos, os.SEEK_SET)
                                    os.write(fd, buf)
                            pos += len(buf)
                            remaining -= len(buf)
                            with progress_lock:
                                downloaded[0] += len(buf)
                                cur = downloaded[0]
                                if cur >= next_log[0] or cur == total_size:
                                    while next_log[0] <= cur:
                                        next_log[0] += 32 * CHUNK
                                    elapsed = max(0.001, time.monotonic() - started)
                                    speed = (cur / (1024 * 1024)) / elapsed
                                    log(
                                        f"[resources] Downloaded {cur / (1024 * 1024):.1f}/{total_size / (1024 * 1024):.1f} MB "
                                        f"({cur * 100 / total_size:.1f}%, {speed:.1f} MB/s)"
                                    )
                    return
                except Exception as err:
                    last_error = err
                    time.sleep(min(2 * attempt, 6))
            raise RuntimeError(f"Failed downloading range {start}-{end}: {last_error}")

        log(f"[resources] Downloading ({total_size / (1024 * 1024):.1f} MB) with {DOWNLOAD_WORKERS} parallel connections...")
        with concurrent.futures.ThreadPoolExecutor(max_workers=DOWNLOAD_WORKERS) as pool:
            futures = [pool.submit(fetch_range, item) for item in ranges]
            for future in concurrent.futures.as_completed(futures):
                future.result()
    finally:
        os.close(fd)


def _is_github_cdn(url):
    return "github.com/" in url or "githubusercontent.com/" in url


def _download_from_url(url, total_size, temporary, label="APK"):
    if not url.startswith("https://"):
        raise ValueError("HTTPS required")
    temporary.unlink(missing_ok=True)
    if not _is_github_cdn(url) and _supports_ranges(url, total_size):
        try:
            _download_parallel_ranges(url, total_size, temporary)
            return
        except Exception as err:
            log(f"[resources] Parallel range download failed ({err}); falling back to single stream...")
            temporary.unlink(missing_ok=True)
    log(f"[resources] Streaming {label} ({total_size / (1024 * 1024):.2f} MB) from {url} ...")
    _download_single_stream(url, total_size, temporary)


def download_pinned(target_file, urls, total_size, expected_sha, label="APK"):
    if target_file.exists():
        if target_file.stat().st_size == total_size and digest_file(target_file) == expected_sha:
            log(f"[resources] Using verified cached {label}: {target_file} ({total_size} bytes)")
            return
        log(f"[resources] Removing incomplete or outdated cached {label}")
        target_file.unlink(missing_ok=True)

    target_file.parent.mkdir(parents=True, exist_ok=True)
    temporary = target_file.with_suffix(".part")

    last_error = None
    for index, url in enumerate(urls, 1):
        try:
            _download_from_url(url, total_size, temporary, label=label)
            log(f"[resources] Verifying downloaded {label} SHA-256...")
            if temporary.stat().st_size != total_size or digest_file(temporary) != expected_sha:
                temporary.unlink(missing_ok=True)
                raise ValueError(f"{label} hash mismatch from {url}")
            temporary.replace(target_file)
            log(f"[resources] {label} download and SHA-256 verification complete")
            return
        except Exception as err:
            last_error = err
            temporary.unlink(missing_ok=True)
            if index < len(urls):
                log(f"[resources] Source {url} unavailable ({err}); trying fallback mirror...")

    raise RuntimeError(f"All {label} download sources failed; last error: {last_error}")


def verify_cached(content, manifest, marker, manifest_sha=None):
    if not marker.exists():
        return False
    try:
        state = json.loads(marker.read_text("utf-8"))
    except (OSError, ValueError):
        return False
    expected_manifest_sha = manifest_sha or digest_file(content / "manifest.json")
    if state.get("manifestSHA256") != expected_manifest_sha:
        return False
    content_root = content.resolve()
    for entry in manifest["files"]:
        target = safe_target(content, pathlib.PurePosixPath(entry["path"]), content_root)
        try:
            st = target.stat()
        except OSError:
            return False
        if st.st_size != entry["bytes"]:
            return False
    return True


def _extract_zip_member(archive, path_str, expected_bytes, expected_sha, target, source_label):
    try:
        info = archive.getinfo(path_str)
    except KeyError as error:
        raise ValueError(f"{source_label} resource is missing: {path_str}") from error
    if info.file_size != expected_bytes:
        raise ValueError(f"{source_label} asset size mismatch: {path_str}")
    digest = hashlib.sha256()
    written = 0
    with archive.open(info) as source, target.open("wb") as output:
        for chunk in iter(lambda: source.read(CHUNK), b""):
            digest.update(chunk)
            output.write(chunk)
            written += len(chunk)
    if written != expected_bytes or digest.hexdigest() != expected_sha:
        target.unlink(missing_ok=True)
        raise ValueError(f"{source_label} resource hash mismatch: {path_str}")


def extract_resources(apk, supplement_zip, content, manifest, marker, manifest_sha):
    started = time.monotonic()
    marker.unlink(missing_ok=True)
    content_root = content.resolve()

    total = 0
    seen = set()
    apk_count = 0
    supplement_count = 0
    parent_dirs = set()
    prepared_entries = []

    for entry in manifest["files"]:
        path_str = entry["path"]
        key = path_str.lower()
        if key in seen:
            raise ValueError(f"Duplicate resource path: {path_str}")
        seen.add(key)
        if entry["bytes"] > 128 * 1024 * 1024:
            raise ValueError(f"Resource exceeds size limit: {path_str}")
        relative = pathlib.PurePosixPath(path_str)
        target = safe_target(content, relative, content_root)
        top = relative.parts[0]
        if top in APK_ROOTS:
            kind = "apk"
            apk_count += 1
            parent_dirs.add(target.parent)
        elif top in SUPPLEMENT_ROOTS:
            kind = "supplement"
            supplement_count += 1
            parent_dirs.add(target.parent)
        else:
            kind = "committed"
        prepared_entries.append((entry, target, kind))

    for directory in parent_dirs:
        directory.mkdir(parents=True, exist_ok=True)

    log(f"[resources] Extracting and verifying {apk_count} APK assets + {supplement_count} data/scene files...")
    total_entries = len(prepared_entries)
    with contextlib.ExitStack() as stack:
        apk_archive = stack.enter_context(zipfile.ZipFile(apk))
        supp_archive = stack.enter_context(zipfile.ZipFile(supplement_zip)) if supplement_zip is not None else None

        for index, (entry, target, kind) in enumerate(prepared_entries, 1):
            path_str = entry["path"]
            expected_bytes = entry["bytes"]
            expected_sha = entry["sha256"]

            if kind == "apk":
                _extract_zip_member(apk_archive, path_str, expected_bytes, expected_sha, target, "APK")
            elif kind == "supplement":
                if target.is_file() and target.stat().st_size == expected_bytes and digest_file(target) == expected_sha:
                    pass
                elif supp_archive is not None:
                    _extract_zip_member(supp_archive, path_str, expected_bytes, expected_sha, target, "Supplement")
                else:
                    raise ValueError(f"Supplement resource is missing: {path_str}")
            else:
                if not target.is_file() or target.stat().st_size != expected_bytes or digest_file(target) != expected_sha:
                    raise ValueError(f"Committed resource hash mismatch: {path_str}")

            total += expected_bytes
            if index == total_entries or index % 2000 == 0:
                elapsed = time.monotonic() - started
                log(f"[resources] Verified {index}/{total_entries} manifest entries ({elapsed:.1f}s)")

    if total != manifest["totalBytes"]:
        raise ValueError("Bundle size mismatch")
    marker.write_text(json.dumps({"manifestSHA256": manifest_sha, "files": len(seen)}), "utf-8")
    log(f"[resources] Extraction complete: {total} bytes in {time.monotonic() - started:.1f}s")


def _needs_supplement(content, manifest):
    content_root = content.resolve()
    for entry in manifest["files"]:
        relative = pathlib.PurePosixPath(entry["path"])
        if relative.parts[0] in SUPPLEMENT_ROOTS:
            target = safe_target(content, relative, content_root)
            if not target.is_file() or target.stat().st_size != entry["bytes"]:
                return True
    return False


def main():
    root = pathlib.Path(__file__).resolve().parent
    lock = json.loads((root / "resource-lock.json").read_text("utf-8"))
    content = root / "Resources/GameContent"
    manifest_file = content / "manifest.json"
    manifest_sha = digest_file(manifest_file)
    if manifest_sha != lock["manifestSHA256"]:
        raise ValueError("Content manifest hash mismatch")
    manifest = json.loads(manifest_file.read_text("utf-8"))
    if manifest["contentVersion"] != "1.1.10" or manifest["sourceAPK"] != lock["originalAPK"]:
        raise ValueError("Wrong content version")

    cache = root / ".cache"
    cache.mkdir(exist_ok=True)
    marker = cache / "materialized-1.1.10.json"

    explicit_apk = pathlib.Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else None
    if explicit_apk is None and verify_cached(content, manifest, marker, manifest_sha):
        log("[resources] Cached resources are complete; skipping APK download and extraction")
    else:
        apk = explicit_apk if explicit_apk is not None else cache / "android110.apk"
        apk_urls = [lock["downloadURL"]] + list(lock.get("fallbackURLs", []))
        download_pinned(apk, apk_urls, lock["downloadBytes"], lock["downloadSHA256"], label="APK")

        supplement_zip = None
        if _needs_supplement(content, manifest):
            if "supplementURL" not in lock:
                raise ValueError("Missing supplementURL in resource-lock.json for data/ and scenes/")
            supplement_zip = cache / "supplement110.zip"
            supp_urls = [lock["supplementURL"]] + list(lock.get("supplementFallbackURLs", []))
            download_pinned(supplement_zip, supp_urls, lock["supplementBytes"], lock["supplementSHA256"], label="supplement bundle")

        extract_resources(apk, supplement_zip, content, manifest, marker, manifest_sha)
        if os.environ.get("CI"):
            if explicit_apk is None:
                apk.unlink(missing_ok=True)
            if supplement_zip is not None:
                supplement_zip.unlink(missing_ok=True)
            log("[resources] Removed temporary archives on CI after extraction to keep build cache compact")

    log("[resources] Converting PVR textures (parallel across CPU cores, cached outputs reused)...")
    subprocess.run([sys.executable, "-u", str(root / "convert-textures.py"), str(content)], check=True)
    log(json.dumps({"contentVersion": "1.1.10", "filesVerified": len(manifest["files"]), "bytes": manifest["totalBytes"], "apkCodeIncluded": False}))


if __name__ == "__main__":
    main()
