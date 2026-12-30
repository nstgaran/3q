#!/usr/bin/env python3
"""Decode original CCZ/PVR v2 base mipmaps to PNG in parallel across CPU cores; no artwork or text is changed."""
import array
import concurrent.futures
import hashlib
import json
import os
import pathlib
import struct
import sys
import time
import zlib

try:
    import numpy as _np
except ImportError:
    _np = None

_LUT_BYTES = {}
_LUT_NP = {}


def _get_lut(kind):
    if kind not in _LUT_BYTES:
        if kind == 0x10:
            table = [
                bytes((((v >> 12) & 15) * 17, ((v >> 8) & 15) * 17, ((v >> 4) & 15) * 17, (v & 15) * 17))
                for v in range(65536)
            ]
        else:
            table = [
                bytes((((v >> 11) * 255 + 15) // 31, (((v >> 5) & 63) * 255 + 31) // 63, ((v & 31) * 255 + 15) // 31, 255))
                for v in range(65536)
            ]
        _LUT_BYTES[kind] = table
        if _np is not None:
            _LUT_NP[kind] = _np.frombuffer(b"".join(table), dtype=_np.uint32)
    return _LUT_BYTES[kind], _LUT_NP.get(kind)


def decode(data):
    if data[:4] == b'CCZ!':
        compression, version, reserved, size = struct.unpack_from('>HHII', data, 4)
        if compression != 0 or version > 2 or reserved != 0 or size > 128 * 1024 * 1024:
            raise ValueError('Unsupported CCZ header')
        decoder = zlib.decompressobj()
        data = decoder.decompress(data[16:], size + 1)
        if len(data) != size or not decoder.eof or decoder.unused_data or decoder.unconsumed_tail:
            raise ValueError('CCZ length mismatch')
    if len(data) < 52:
        raise ValueError('Truncated PVR')
    header, height, width, mipmaps, flags, length, bits, red, green, blue, alpha, magic, surfaces = struct.unpack_from('<13I', data)
    kind = flags & 255
    if header != 52 or magic != 0x21525650 or surfaces != 1 or not 0 < width <= 8192 or not 0 < height <= 8192 or width * height > 16777216:
        raise ValueError('Unsupported PVR v2 header')
    expected_bits = {0x10: 16, 0x12: 32, 0x13: 16}
    if kind not in expected_bits or bits != expected_bits[kind] or length != len(data) - header:
        raise ValueError('Unsupported PVR pixel format/length')
    count = width * height
    byte_len = count * bits // 8
    raw = data[header:header + byte_len]
    if len(raw) != byte_len:
        raise ValueError('Truncated PVR pixels')
    if kind == 0x12:
        rgba = raw
    else:
        lut_bytes, lut_np = _get_lut(kind)
        if lut_np is not None:
            words_np = _np.frombuffer(raw, dtype='<u2')
            rgba = lut_np[words_np].tobytes()
        else:
            words = array.array('H', raw)
            if sys.byteorder != 'little':
                words.byteswap()
            rgba = b''.join(lut_bytes[v] for v in words)

    stride = width * 4
    row_indices = range(height - 1, -1, -1) if (flags & (1 << 16)) else range(height)
    scanlines = b'\x00' + b'\x00'.join(rgba[i * stride:(i + 1) * stride] for i in row_indices)

    def chunk(name, payload):
        return struct.pack('>I', len(payload)) + name + payload + struct.pack('>I', zlib.crc32(name + payload) & 0xFFFFFFFF)

    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 6, 0, 0, 0))
    png += chunk(b'IDAT', zlib.compress(scanlines, 1)) + chunk(b'IEND', b'')
    return png, width, height, kind


def _convert_one(task):
    root_str, output_str, name, expected_sha, relative = task
    root = pathlib.Path(root_str)
    output = pathlib.Path(output_str)
    source = root / name
    data = source.read_bytes()
    if hashlib.sha256(data).hexdigest() != expected_sha:
        raise ValueError('Source texture hash mismatch: ' + name)
    png, width, height, kind = decode(data)
    target = output / relative
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(png)
    return {
        'source': name,
        'sourceSHA256': expected_sha,
        'png': relative,
        'sha256': hashlib.sha256(png).hexdigest(),
        'pngBytes': len(png),
        'width': width,
        'height': height,
        'format': kind,
    }


def main(root=None):
    started = time.monotonic()
    root = pathlib.Path(root) if root else pathlib.Path(__file__).resolve().parent / 'Resources/GameContent'
    manifest = json.loads((root / 'manifest.json').read_text('utf-8'))
    output = root / 'textures'
    output.mkdir(parents=True, exist_ok=True)
    output_resolved = output.resolve()

    cached = {}
    index_file = output / 'index.json'
    if index_file.exists():
        try:
            cached = {e['source']: e for e in json.loads(index_file.read_text('utf-8'))['textures']}
        except (OSError, ValueError, KeyError):
            cached = {}

    pvr_entries = [
        entry for entry in manifest['files']
        if entry['path'].startswith('assets/') and entry['path'].endswith('.pvr.ccz')
    ]

    results_by_source = {}
    todo = []
    root_str = str(root)
    output_str = str(output)

    for entry in pvr_entries:
        name = entry['path']
        relative = name[len('assets/'):] + '.png'
        target = output / relative
        if output_resolved not in target.resolve().parents:
            raise ValueError('Unsafe texture path')

        old = cached.get(name)
        if old and old.get('sourceSHA256') == entry['sha256'] and old.get('png') == relative:
            source = root / name
            if source.is_file() and source.stat().st_size == entry['bytes'] and target.is_file():
                png_bytes = old.get('pngBytes')
                if png_bytes is not None:
                    if target.stat().st_size == png_bytes:
                        results_by_source[name] = old
                        continue
                elif hashlib.sha256(target.read_bytes()).hexdigest() == old.get('sha256'):
                    old['pngBytes'] = target.stat().st_size
                    results_by_source[name] = old
                    continue

        todo.append((root_str, output_str, name, entry['sha256'], relative))

    reused = len(results_by_source)
    total = len(pvr_entries)

    if not todo:
        print(f'[textures] Reused all {total} cached PNG textures ({time.monotonic() - started:.2f}s)', flush=True)
    else:
        workers = max(1, min(os.cpu_count() or 4, 8, len(todo)))
        accel = 'numpy+LUT' if _np is not None else 'LUT'
        print(f'[textures] Converting {len(todo)}/{total} PVR textures ({reused} cached) across {workers} workers [{accel}]...', flush=True)
        done = 0
        if workers > 1 and __name__ == '__main__':
            with concurrent.futures.ProcessPoolExecutor(max_workers=workers) as pool:
                futures = [pool.submit(_convert_one, item) for item in todo]
                for future in concurrent.futures.as_completed(futures):
                    res = future.result()
                    results_by_source[res['source']] = res
                    done += 1
                    if done == len(todo) or done % 50 == 0:
                        print(f'[textures] Converted {done}/{len(todo)} textures ({time.monotonic() - started:.1f}s)', flush=True)
        else:
            for item in todo:
                res = _convert_one(item)
                results_by_source[res['source']] = res
                done += 1
                if done == len(todo) or done % 50 == 0:
                    print(f'[textures] Converted {done}/{len(todo)} textures ({time.monotonic() - started:.1f}s)', flush=True)

    ordered = [results_by_source[entry['path']] for entry in pvr_entries]
    index_file.write_text(json.dumps({'format': 1, 'textures': ordered}, separators=(',', ':')), 'utf-8')
    print(json.dumps({'convertedTextures': len(ordered), 'reusedCached': reused, 'artworkModified': False}), flush=True)


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else None)
