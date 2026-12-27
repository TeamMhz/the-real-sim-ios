#!/usr/bin/env bash
# Copy the published game into www/, make it work offline, write the manifest,
# commit and push. Usage: tools/sync_game.sh <build> <label> "<summary>" [source-dir]
set -euo pipefail
BUILD=$1; LABEL=$2; MSG=$3; SRC=${4:-/mnt/project-files/fahsai-life}
cd "$(dirname "$0")/.."
git fetch -q --depth=5 origin main
rm -rf www/assets && cp -r "$SRC/assets" www/assets && cp "$SRC/index.html" www/index.html
python3 - <<'PY'
import re
p='www/index.html';h=open(p).read()
h=h.replace('<script src="https://cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js">','<script src="lib/three.min.js">')
h=re.sub(r'<link rel="preconnect"[^>]*>\s*','',h)
h=h.replace('<link href="https://fonts.googleapis.com/css2?family=Mitr:wght@400;500;600&family=IBM+Plex+Sans+Thai:wght@400;500;600&display=swap" rel="stylesheet">','<link href="fonts.css" rel="stylesheet">')
if 'apple-touch-icon' not in h:
  h=h.replace('<title>The real sim</title>','<title>The real sim</title>\n<link rel="apple-touch-icon" href="icon-180.png">\n<meta name="apple-mobile-web-app-title" content="The real sim">',1)
open(p,'w').write(h)
assert 'cdnjs.cloudflare.com' not in h and 'fonts.googleapis.com' not in h and 'apple-touch-icon' in h
PY
python3 tools/make_manifest.py www "$BUILD" "$LABEL"
git add -A && git status --short
git commit -qm "Sync game $LABEL (build $BUILD): $MSG

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01NaXfTiNq6u3BBSaiwJua3U"
git -c push.negotiate=true push -q 2>&1 | grep -v negotiat || true
sleep 15
S=$(curl -s -H 'Accept: application/vnd.github.sha' https://api.github.com/repos/TeamMhz/the-real-sim-ios/commits/main)
python3 - "$S" <<'PY'
import json,hashlib,urllib.request,sys,subprocess
S=sys.argv[1];base=f'https://raw.githubusercontent.com/TeamMhz/the-real-sim-ios/{S}/www/'
r=json.loads(urllib.request.urlopen(base+'manifest.json').read())
changed=subprocess.run(['git','diff','--name-only','HEAD~1','--','www'],capture_output=True,text=True).stdout.split()
ps=[p[4:] for p in changed if p!='www/manifest.json' and p[4:] in r['files']]
ok=all(hashlib.sha256(urllib.request.urlopen(base+p).read()).hexdigest()==r['files'][p]['h'] for p in ps)
print('remote',r['build'],r['label'],'checked',len(ps),'ok',ok)
PY
