#!/usr/bin/env python3
"""Decode original CCZ/PVR v2 base mipmaps to PNG; no artwork or text is changed."""
import array
import hashlib
import json
import pathlib
import struct
import sys
import zlib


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
    raw = data[header:header + count * bits // 8]
    if len(raw) != count * bits // 8:
        raise ValueError('Truncated PVR pixels')
    if kind == 0x12:
        rgba = raw
    else:
        words = array.array('H', raw)
        if sys.byteorder != 'little':
            words.byteswap()
        output = bytearray(count * 4)
        if kind == 0x10:
            output[0::4] = bytes(((v >> 12) & 15) * 17 for v in words)
            output[1::4] = bytes(((v >> 8) & 15) * 17 for v in words)
            output[2::4] = bytes(((v >> 4) & 15) * 17 for v in words)
            output[3::4] = bytes((v & 15) * 17 for v in words)
        else:
            output[0::4] = bytes(((v >> 11) * 255 + 15) // 31 for v in words)
            output[1::4] = bytes((((v >> 5) & 63) * 255 + 31) // 63 for v in words)
            output[2::4] = bytes(((v & 31) * 255 + 15) // 31 for v in words)
            output[3::4] = b'\xff' * count
        rgba = output
    stride = width * 4
    rows = [rgba[i * stride:(i + 1) * stride] for i in range(height)]
    if flags & (1 << 16):
        rows.reverse()
    def chunk(name, payload):
        return struct.pack('>I', len(payload)) + name + payload + struct.pack('>I', zlib.crc32(name + payload))
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 6, 0, 0, 0))
    png += chunk(b'IDAT', zlib.compress(b''.join(b'\x00' + row for row in rows), 6)) + chunk(b'IEND', b'')
    return png, width, height, kind


def main(root=None):
    root = pathlib.Path(root) if root else pathlib.Path(__file__).resolve().parent / 'Resources/GameContent'
    manifest = json.loads((root / 'manifest.json').read_text('utf-8'))
    output = root / 'textures'
    cached = {}
    if (output / 'index.json').exists():
        cached = {e['source']: e for e in json.loads((output / 'index.json').read_text('utf-8'))['textures']}
    entries = []
    for entry in manifest['files']:
        name = entry['path']
        if not name.startswith('assets/') or not name.endswith('.pvr.ccz'):
            continue
        source = root / name
        data = source.read_bytes()
        if hashlib.sha256(data).hexdigest() != entry['sha256']:
            raise ValueError('Source texture hash mismatch: ' + name)
        old = cached.get(name)
        if old and old['sourceSHA256'] == entry['sha256']:
            candidate = output / old['png']
            if output.resolve() in candidate.resolve().parents and candidate.exists() and hashlib.sha256(candidate.read_bytes()).hexdigest() == old['sha256']:
                entries.append(old)
                continue
        png, width, height, kind = decode(data)
        relative = name[len('assets/'):] + '.png'
        target = output / relative
        if output.resolve() not in target.resolve().parents:
            raise ValueError('Unsafe texture path')
        target.parent.mkdir(parents=True, exist_ok=True)
        if not target.exists() or target.read_bytes() != png:
            target.write_bytes(png)
        entries.append({'source': name, 'sourceSHA256': entry['sha256'], 'png': relative, 'sha256': hashlib.sha256(png).hexdigest(), 'width': width, 'height': height, 'format': kind})
    (output / 'index.json').write_text(json.dumps({'format': 1, 'textures': entries}, separators=(',', ':')), 'utf-8')
    print(json.dumps({'convertedTextures': len(entries), 'artworkModified': False}))


if __name__ == '__main__':
    main()
