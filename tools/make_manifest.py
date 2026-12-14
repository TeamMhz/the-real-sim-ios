#!/usr/bin/env python3
"""Write www/manifest.json: the file list the iOS app uses for in-app game updates.

Usage: python3 tools/make_manifest.py <www-dir> <build-number> <label>
Bump the build number every time the game files change.
"""
import hashlib, json, os, sys

root, build, label = sys.argv[1], int(sys.argv[2]), sys.argv[3]
files = {}
for dp, dirs, names in os.walk(root):
    dirs[:] = [d for d in dirs if not d.startswith('.')]
    for n in sorted(names):
        full = os.path.join(dp, n)
        rel = os.path.relpath(full, root).replace(os.sep, '/')
        if rel in ('manifest.json', 'README.md') or n.startswith('.'):
            continue
        h = hashlib.sha256(open(full, 'rb').read()).hexdigest()
        files[rel] = {'h': h, 's': os.path.getsize(full)}
json.dump({'build': build, 'label': label, 'files': dict(sorted(files.items()))},
          open(os.path.join(root, 'manifest.json'), 'w'), separators=(',', ':'))
print(f'{len(files)} files, build {build} ({label})')
