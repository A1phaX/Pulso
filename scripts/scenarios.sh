#!/bin/zsh
# Makes the six test recordings, clips each one with the real models, and checks the results.
set -e
cd "${0:h}/.."; dir=demo/scenarios; mkdir -p $dir
[[ -f "$dir/Kitchen Science with Ada.mp4" ]] || .build/release/pulso demo $dir --scenario all
export PULSO_HOME="$(mktemp -d)"; trap 'rm -rf "$PULSO_HOME"' EXIT
for f in $dir/*.mp4; do .build/release/pulso clip "$f" --count 1 --out "exports/scenarios/${${f:t}:r}" 2>/dev/null >/dev/null || true; done
python3 - <<'P'
import json,glob,os
ok=0
for d in sorted(glob.glob('exports/scenarios/*/')):
    name=d.split('/')[-2]; c=json.load(open(d+'clips.json'))[0]; k=c['candidate']; p=json.load(open(f'demo/scenarios/{name}.planted.json'))[0]
    kept=max(0,min(p['end'],k['end'])-max(p['start'],k['start']))/(p['end']-p['start'])
    bad=[q for q in c['quality']['checks'] if not q['passed']]
    print(f"\n{name}\n  title: {k['metadata']['titles'][0]}\n  others: {k['metadata']['titles'][1:]}\n  why: {k['explanation']}\n  what: {k['metadata']['description']}\n  {k['end']-k['start']:.0f} s, {kept:.0%} of the planted story kept, starts {k['start']-p['start']:+.1f}, ends {k['end']-p['end']:+.1f}, category {k['category']}, potential\n  checks: {'all '+str(len(c['quality']['checks']))+' pass' if not bad else bad}")
    ok+=kept>.85 and not bad
print(f"\n{ok} of 6 scenarios kept their story and passed every check")
P
