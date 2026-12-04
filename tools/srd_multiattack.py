#!/usr/bin/env python3
"""Dev-only, run after tools/srd_monsters.py: a Multiattack that repeats one named attack ("two Greatclub attacks")
becomes that ability's "swings", instead of extra swings for every weapon attack (no double rock throws)."""
import json,re,sys
DB = sys.argv[1] if len(sys.argv) > 1 else '../5e-database'
A=json.load(open('data/abilities.json'));U=json.load(open('data/units.json'))
src={}
for v in ('2014','2024'):
    for m in json.load(open(f'{DB}/src/{v}/en/5e-SRD-Monsters.json')):
        src[(v,m['name'])]=m
changed=[]
for uid,u in U.items():
    if not isinstance(u,dict) or 'srd' not in u: continue
    multi=[p for p in u.get('passives',[]) if p.startswith('multiattack_')]
    if not multi: continue
    v='2014' if u['srd'].startswith('SRD 5.1') else '2024'
    m=src.get((v,u['srd'].split('(')[1].split(')')[0]))
    if not m: continue
    ma=[a for a in m['actions'] if a['name']=='Multiattack']
    acts=(ma[0].get('actions') or []) if ma else []
    names=[(a['action_name'],int(str(a.get('count',1)).split()[0]) if str(a.get('count',1)).split()[0].isdigit() else 1) for a in acts]
    if len(names)==1:   # "makes N <attack> attacks": only that attack repeats
        k='%s_%s'%(uid,re.sub(r'[^a-z0-9]+','_',names[0][0].lower()).strip('_'))
        if k in A:
            A[k]['swings']=names[0][1]
            u['passives']=[p for p in u['passives'] if p not in multi]
            if not u['passives']: u.pop('passives')
            changed.append((uid,k,names[0][1]))
json.dump(A,open('data/abilities.json','w'),indent='\t',ensure_ascii=False)
json.dump(U,open('data/units.json','w'),indent='\t',ensure_ascii=False)
print(changed)
