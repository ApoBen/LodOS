#!/bin/bash
set -e; export LC_ALL=C.UTF-8; cd "$(git rev-parse --show-toplevel)"
S=docs/site; for f in index.html tr.html style.css; do [ -f $S/$f ] || { echo "no $f"; exit 1; }; done
python3 -I - <<'P'
import re,os,html.parser
S="docs/site"
for page in ("index.html","tr.html"):
    t=open(os.path.join(S,page),encoding="utf-8").read()
    assert "<title>" in t and 'name="description"' in t and 'og:title' in t, page+" meta"
    assert not re.search(r'<script[^>]+src=["\']https?:',t), page+" external script"
    assert not re.search(r'fonts\.googleapis|googletagmanager|analytics',t), page+" tracker"
    for ref in re.findall(r'(?:href|src)=["\']([^"\'#]+)["\']',t):
        if re.match(r'(https?:|mailto:)',ref): continue
        p=os.path.normpath(os.path.join(S,ref)); assert os.path.exists(p), page+" broken "+ref
    assert "github.com/ApoBen/LodOS" in t, page+" repo link"
assert "tr.html" in open(S+"/index.html").read() and "index.html" in open(S+"/tr.html").read(), "lang switch"
assert "prefers-color-scheme" in open(S+"/style.css").read(), "dark mode"
for f in os.listdir(S+"/img") if os.path.isdir(S+"/img") else []:
    assert os.path.getsize(S+"/img/"+f) < 400*1024, "big img "+f
P
c=$(grep -o '[ğüşıöçİ]' $S/tr.html | wc -l); [ $c -ge 40 ] || { echo "tr thin"; exit 1; }
W=.github/workflows/pages.yml; [ -f $W ] && grep -q deploy-pages $W && grep -q 'docs/site' $W || { echo pages.yml; exit 1; }
echo PASS
