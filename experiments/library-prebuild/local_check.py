#!/usr/bin/env python3
"""Check library reuse with real library files on an ordinary machine: no root, no sandbox.

Every real solver module imports InitECandidate.Solver.Gate, whose two heaviest library files need
31-38 GB of memory each. So this builds a tiny solver module of its own over 81 light library files.
It shows what Lake accepts and rebuilds. It says nothing about time saved or the verifier's sandbox.
"""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

import prebuild as p

R = p.ROOT
W = R / "work" / "local-check"
LIB = "InitECandidate.Proofs.FrontendStages.Declarations.Agreement415"
DECL = "InitECandidate.Proofs.FrontendStages.Declarations.original415_eq"
PROBE = "InitECandidate.Solver.PrebuildProbe"
REL = Path(PROBE.replace(".", "/") + ".lean")
LREL = Path(LIB.replace(".", "/") + ".lean")
bad = []


def clear():
    if W.exists():
        subprocess.run(["chmod", "-R", "u+w", W], check=True)
        shutil.rmtree(W)


clear()
W.mkdir(parents=True)
def check(what,ok):
    print('PASS' if ok else 'FAIL',what,flush=True)
    if not ok:bad.append(what)
def lake(project,name,*t):
    s=time.time();log=W/(name+'.log')
    with log.open('wb') as f:
        c=subprocess.run(['lake','build',*t],cwd=project,stdout=f,stderr=f,env={**os.environ,'LAKE_ARTIFACT_CACHE':'false','LEAN_NUM_THREADS':'4'}).returncode
    n=p.count_built(log);print(f'{name}: exit {c}, {time.time()-s:.0f}s, {n}',flush=True)
    return c,n
def replace(path,text):   # sources may be hard links, so never write in place
    path.unlink(missing_ok=True);path.write_text(text)
def stage(name,strip):
    src=W/(name+'-src');p.verify.clone_tree(R/'submission',src)
    replace(src/REL,f'import {LIB}\n\ntheorem prebuildProbe : True := by\n  have := @{DECL}\n  trivial\n')
    g=p.reachable(src,PROBE)
    if strip:p.remove_submission_code(src)
    pr=W/name;p.verify.prepare_project(R,src,pr,{'K':'infinity'},link_source=True);return pr,g
def source(project,rel):
    hit=[x for x in (project/'submission'/rel,project/rel) if x.exists()];return hit[0]
c,_=lake(R,'trusted','InitE');check('trusted code builds',c==0)
a,g=stage('pre',True);need=len(p.library_modules(g));print('library modules needed',need,'targets',p.library_targets(g),flush=True)
c,n=lake(a,'library',*['+'+x for x in p.library_targets(g)]);check('library builds alone, without solver code',c==0 and n['library']==need and n['solver']==0)
if c:print((W/'library.log').read_text()[-2000:]);sys.exit(1)
st=W/'store'
for k in p.ARTIFACTS:
    p.library_dir(st,k).parent.mkdir(parents=True);p.library_dir(a/'.lake/build',k).rename(p.library_dir(st,k))
fp=p.fingerprint(st);print('store',fp['files'],'files',fp['bytes'],'bytes',flush=True)
b,_=stage('reuse',False)
for k in p.ARTIFACTS:
    d=p.library_dir(b/'.lake/build',k);d.parent.mkdir(parents=True,exist_ok=True)
    shutil.copytree(p.library_dir(st,k),d);subprocess.run(['chmod','-R','a-w',d],check=True)
c,n=lake(b,'reuse','+'+PROBE);check('saved library accepted, only solver built',c==0 and n['library']==0 and n['solver']==1)
f=source(b,REL);replace(f,f.read_text()+'\ntheorem prebuildProbe2 : True := trivial\n')
c,n=lake(b,'solver-edit','+'+PROBE);check('changed solver file rebuilds alone',c==0 and n['library']==0 and n['solver']==1)
f=source(b,LREL);replace(f,f.read_text()+'\ntheorem prebuildTampered : True := trivial\n')
c,n=lake(b,'library-edit','+'+PROBE);check('changed library source is not accepted',c!=0 and f'Building {LIB}' in (W/'library-edit.log').read_text());print((W/'library-edit.log').read_text()[-500:])
e,_=stage('clean',False)
c,n=lake(e,'clean','+'+PROBE);check('clean build rebuilds the whole library',c==0 and n['library']==need and n['solver']==1)
check('store unchanged',p.fingerprint(st)==fp)
check('original source untouched',not (R/'submission'/REL).exists() and 'prebuildTampered' not in (R/'submission'/LREL).read_text())
if not bad:clear()
print('RESULT','FAIL' if bad else 'PASS',bad);sys.exit(bool(bad))
