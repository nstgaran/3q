#!/usr/bin/env python3
"""Materialize pinned Android 1.1.10 resources without bundling Android code."""
import hashlib
import json
import pathlib
import sys
import urllib.request
import zipfile


def digest_file(file):
    with file.open('rb') as stream:
        digest = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(chunk)
        return digest.hexdigest()


def main():
    root = pathlib.Path(__file__).resolve().parent
    lock = json.loads((root / 'resource-lock.json').read_text('utf-8'))
    content = root / 'Resources/GameContent'
    manifest_file = content / 'manifest.json'
    if digest_file(manifest_file) != lock['manifestSHA256']:
        raise ValueError('Content manifest hash mismatch')
    manifest = json.loads(manifest_file.read_text('utf-8'))
    if manifest['contentVersion'] != '1.1.10' or manifest['sourceAPK'] != lock['originalAPK']:
        raise ValueError('Wrong content version')
    cache = root / '.cache'
    cache.mkdir(exist_ok=True)
    apk = pathlib.Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else cache / 'android110.apk'
    if not apk.exists():
        if not lock['downloadURL'].startswith('https://'):
            raise ValueError('HTTPS required')
        temporary = apk.with_suffix('.part')
        with urllib.request.urlopen(lock['downloadURL'], timeout=120) as response, temporary.open('wb') as output:
            total = 0
            while True:
                chunk = response.read(1024 * 1024)
                if not chunk:
                    break
                total += len(chunk)
                if total > lock['downloadBytes']:
                    raise ValueError('Download exceeds pinned size')
                output.write(chunk)
        if temporary.stat().st_size != lock['downloadBytes'] or digest_file(temporary) != lock['downloadSHA256']:
            raise ValueError('Android APK hash mismatch')
        temporary.replace(apk)
    if apk.stat().st_size != lock['downloadBytes'] or digest_file(apk) != lock['downloadSHA256']:
        raise ValueError('Wrong Android APK')
    total = 0
    seen = set()
    with zipfile.ZipFile(apk) as archive:
        for entry in manifest['files']:
            relative = pathlib.PurePosixPath(entry['path'])
            if relative.is_absolute() or '..' in relative.parts or '\\' in entry['path'] or ':' in entry['path'] or entry['path'].lower() in seen:
                raise ValueError('Unsafe/duplicate resource path')
            seen.add(entry['path'].lower())
            target = content.joinpath(*relative.parts)
            if content.resolve() not in target.resolve().parents:
                raise ValueError('Resource escaped bundle')
            if entry['bytes'] > 128 * 1024 * 1024:
                raise ValueError('Resource exceeds size limit')
            if relative.parts[0] == 'assets':
                info = archive.getinfo(entry['path'])
                if info.file_size != entry['bytes']:
                    raise ValueError('APK asset size mismatch: ' + entry['path'])
                data = archive.read(info)
                if hashlib.sha256(data).hexdigest() != entry['sha256']:
                    raise ValueError('APK asset hash mismatch: ' + entry['path'])
                target.parent.mkdir(parents=True, exist_ok=True)
                if not target.exists() or digest_file(target) != entry['sha256']:
                    target.write_bytes(data)
            if not target.is_file() or target.stat().st_size != entry['bytes'] or digest_file(target) != entry['sha256']:
                raise ValueError('Resource hash mismatch: ' + entry['path'])
            total += entry['bytes']
    if total != manifest['totalBytes']:
        raise ValueError('Bundle size mismatch')
    print(json.dumps({'contentVersion': '1.1.10', 'filesVerified': len(seen), 'bytes': total, 'apkCodeIncluded': False}))
    import runpy
    runpy.run_path(str(root / 'convert-textures.py'))['main'](content)


if __name__ == '__main__':
    main()
