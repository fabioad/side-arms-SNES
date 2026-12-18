#!/usr/bin/env python3
"""Stage-start regressions in the native SNES paths.

Covers four bugs that QA based only on logic rates missed:
  * native_bg_next_slot was never initialised, so the background block cache
    could pick a slot past its 47-entry tables and write into en_small;
  * enemies_update landed at $C4:0000 and 816-tcc's `if (enemies_update)`
    tests only the low word, so enemies spawned but never moved;
  * the native spawn copied EnemyInit.pool (byte 28) into Enemy.wall;
  * native_game_panel_fast probed the panel before hud_panel() probed it
    again, so score changes were consumed and never drawn.
The native spawn and panel paths are compared with their C references by
running a second ROM image with the native entry patched to return 0."""
from test_snes import Runner,ROOT
import re

sym={}
for line in (ROOT/'snes/sidearms_md_snes.sym').read_text().splitlines():
    m=re.match(r'^([0-9a-fA-F]+) (\S+)$',line)
    if m:sym[m[2]]=int(m[1],16)
def returns_zero(*names):
    def patch(raw):
        b=bytearray(raw)
        for name in names:
            a=sym[name];o=((a>>16)&63)*65536+(a&65535)
            b[o:o+5]=bytes([0xC2,0x20,0x64,sym.get('tcc__r0',0)&255,0x6B])   # rep #$20; stz r0; rtl
        return bytes(b)
    return patch

def start(patch=None,home=False):
    r=Runner(False,rom_patch=patch)
    r.logic(5)
    if home:r.press('DOWN')
    r.press('START');r.logic(10);r.press('START');r.logic(5);r.press('START')
    return r
def until(r,fc):
    while r.read('frame_counter',4)<fc:r.run(1)
def block(r,name,n):
    a=r.addr(name)&0x1ffff;return bytes(r.ram[a:a+n])
POOLS=(('en_small',16*40),('en_big',9*40),('en_item',8*40))
def pools(r):return b''.join(block(r,n,k) for n,k in POOLS)

checks=0
for home in (False,True):
    native=start(home=home);c_spawn=start(returns_zero('native_spawn_event_fast'),home)
    c_panel=start(returns_zero('native_game_panel_fast'),home)
    moved=False;first={}
    for fc in range(660,1000,4):
        for r in (native,c_spawn,c_panel):until(r,fc)
        assert native.read('native_bg_next_slot')<94,'BG slot cursor out of range at fc %d'%fc
        p=pools(native)
        assert p==pools(c_spawn),'native spawn differs from C spawn_event at fc %d'%fc
        a=native.addr('en_big')&0x1ffff
        for i in range(9):
            e=bytes(native.ram[a+i*40:a+i*40+40])
            if e[0]:
                key=i;x=int.from_bytes(e[4:6],'little')
                if key in first and first[key]!=x:moved=True
                first.setdefault(key,x)
        checks+=1
    assert native.read('native_n_live',1,1)>0,'no big enemies spawned'
    assert moved,'live enemies never moved (enemies_update not running)'
    # Panel: the native fast path must draw exactly what the C game_panel draws.
    # HUD rows 0-1 (scores, lives) live in the BG3 map at VRAM word $5800.
    for r in (native,c_panel):until(r,1000);r.run(2)
    hud=lambda r:r.snapshot_block(b'VRA')[0x5800*2:0x5800*2+128]
    score=int.from_bytes(block(native,'players',36)[32:36],'little')
    assert score>0,'test did not score any points'
    assert hud(native)==hud(c_panel),'native panel HUD differs from C game_panel (score %d)'%score
print('stage start QA passed: %d checkpoints, Arcade and Home, spawn/panel identical to C, enemies move, BG slots in range'%checks)
