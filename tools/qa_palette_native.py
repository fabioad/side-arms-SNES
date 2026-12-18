#!/usr/bin/env python3
"""Compare native pal_load with the C reference and check the boot screen is visible.

A second ROM image has native_pal_load patched to return 0 at entry, so every
pal_load() call takes pal_load_slow().  Both images run the same scripts and
must leave identical palram/pal_shown/pal_source after the Capcom logo, in the
menus and in gameplay (Arcade and Home)."""
from test_snes import Runner,ROOT
import re

sym={}
for line in (ROOT/'snes/sidearms_md_snes.sym').read_text().splitlines():
    m=re.match(r'^([0-9a-fA-F]+) (\S+)$',line)
    if m:sym[m[2]]=int(m[1],16)
entry=sym['native_pal_load'];offset=((entry>>16)&63)*65536+(entry&65535)

def slow_only(raw):
    b=bytearray(raw)
    b[offset:offset+5]=bytes([0xC2,0x20,0x64,sym.get('tcc__r0',0)&255,0x6B])  # rep #$20; stz r0; rtl
    return bytes(b)

def state(r):
    return [bytes(r.ram[(r.addr(n)&0x1ffff):(r.addr(n)&0x1ffff)+size]) for n,size in (('palram',512),('pal_shown',128),('pal_source',128))]

def script(r,home,sec):
    snaps=[]
    for _ in range(520):r.run(1)
    snaps.append(('boot',state(r)))
    if home:r.press('DOWN')
    r.press('START');r.logic(30);snaps.append(('menu',state(r)))
    r.press('START');r.logic(10);r.press('START')
    for _ in range(3):r.press('B')
    r.logic(450);snaps.append(('game',state(r)))
    if sec:
        r.write('dbg_warp',sec)
        for i in range(400):
            r.write('players',255,1,r.layout['invuln']);r.run(1,['B'] if i&3<2 else [])
        snaps.append(('section %d'%sec,state(r)))
    return snaps

# The boot/title screen after the Capcom logo must not be black.
r=Runner(True)
for _ in range(520):r.run(1)
brightness=float(r.frame.mean())
assert brightness>10,'Boot screen is black after the Capcom logo (mean %.1f)'%brightness

checked=0
for home,sec in ((0,0),(1,0),(0,3),(0,7),(0,10),(1,5)):
    fast=script(Runner(False),home,sec);slow=script(Runner(False,rom_patch=slow_only),home,sec)
    for (name,a),(_,b) in zip(fast,slow):
        for label,x,y in zip(('palram','pal_shown','pal_source'),a,b):
            assert x==y,'%s differs (%s, %s)'%(label,'Home' if home else 'Arcade',name)
        checked+=1
print('native palette QA passed: boot brightness %.1f, %d checkpoints identical to pal_load_slow'%(brightness,checked))
