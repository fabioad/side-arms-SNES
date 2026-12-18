#!/usr/bin/env python3
"""Compare the 65816 native_enemy_collide with the C reference native_enemy_collide_slow.

Starts from a real Arcade gameplay state, randomises one enemy and both players'
shots around it, then runs native_collect_shots + collide through a trampoline in
unused bank 55 of the in-memory test ROM (the production cartridge is unchanged).
NMI is disabled inside the trampoline so the two runs see identical RAM; every
byte of WRAM above the direct page/stack area must match afterwards.
"""
import ctypes as C
import random,re,json,hashlib
from test_snes import Runner,ROOT
symbols={}
for line in (ROOT/'snes/sidearms_md_snes.sym').read_text().splitlines():
    m=re.match(r'([0-9a-fA-F]+) (\S+)$',line)
    if m:symbols[m[2]]=int(m[1],16)
def le(n,size=2):return n.to_bytes(size,'little')
targets={0:symbols['en_small'],1:symbols['en_big']}
codes=[]
for fn in ('native_enemy_collide','native_enemy_collide_slow'):
    for big in range(2):
        e=targets[big]
        code=bytearray.fromhex('18 fb c2 30 08 e2 20 a9 00 8f 00 42 00 c2 30')
        code+=b'\x22'+le(symbols['native_collect_shots'],3)
        code+=b'\xf4'+le(big)+b'\xf4'+le(e>>16)+b'\xf4'+le(e&65535)
        code+=b'\x22'+le(symbols[fn],3)
        code+=bytes.fromhex('3b 18 69 06 00 1b')
        code+=bytes.fromhex('a9 5a a5 8f 08 ff 7f 28 db')
        codes.append(code)
def patch(raw):
    raw=bytearray(raw);start=55*65536
    for i,code in enumerate(codes):
        off=start+i*256
        assert len(set(raw[off:off+len(code)]))==1,'Test trampoline bank is occupied'
        raw[off:off+len(code)]=code
    return bytes(raw)
r=Runner(False,rom_patch=patch);r.logic(5)
r.press('START');r.logic(10);r.press('START');r.logic(5);r.press('START')
r.logic(400)
r.core.retro_serialize_size.restype=C.c_size_t
size=r.core.retro_serialize_size();buf=C.create_string_buffer(size)
r.core.retro_serialize.argtypes=[C.c_void_p,C.c_size_t]
assert r.core.retro_serialize(buf,size)
base=bytearray(buf.raw);pos=base.index(b'\n')+1
while base[pos:pos+3]!=b'REG':pos+=11+int(base[pos+4:pos+10])
pos+=11
base[pos]=0xf7
base[pos+8:pos+10]=(0x1ff0).to_bytes(2,'big')
base[pos+6:pos+8]=b'\0\0'
states=[]
for i in range(4):
    base[pos+14:pos+16]=(i*256).to_bytes(2,'big')
    states.append(C.create_string_buffer(bytes(base)))
r.core.retro_unserialize.argtypes=[C.c_void_p,C.c_size_t];r.core.retro_unserialize.restype=C.c_bool
L=r.layout;PS=L['player_size'];SH=L['shots'];SS=L['shot_size']
skip=[(0,0x2000),(0x1ff00,0x1ff10)]
def wram():
    m=bytearray(r.ram)
    for a,b in skip:m[a:b]=bytes(b-a)
    return m
rng=random.Random(2525);cases=1200;hits=0;kills=0
for case in range(cases):
    big=rng.randrange(2);ea=targets[big]&0x1ffff
    writes=[]
    ex=rng.randrange(-16,300);ey=rng.randrange(-16,230)
    hp=rng.choice((1,1,2,3,20))
    writes+= [(ea,1,1),(ea+1,big,1),(ea+2,rng.choice((0,0,0,0,1,2,4)),1),(ea+3,rng.choice((0,1,5)),1),
              (ea+4,ex&65535,2),(ea+6,ey&65535,2),(ea+16,hp,1),(ea+17,rng.choice((0,0,0,1,6)),1)]
    for k in range(4):writes.append((ea+18+k,rng.randrange(1,24),1))
    cx=ex+(16 if big else 8);cy=ey+(16 if big else 8)
    for pi in range(2):
        b=pi*PS
        writes.append((b,rng.choice((0,1,1,2)),2))
        writes.append((b+L['invuln'],rng.choice((0,0,1)),1))
        writes.append((b+L['x'],(cx-16+rng.randrange(-60,61))&65535,2))
        writes.append((b+L['y'],(cy-16+rng.randrange(-60,61))&65535,2))
        density=rng.choice((0,0.2,0.5,1))
        for k in range(9):
            o=b+SH+k*SS
            writes.append((o+8,(1 if rng.random()<density else rng.choice((0,2))),1))
            writes.append((o,(cx-8+rng.randrange(-40,41))&65535,2))
            writes.append((o+2,(cy-8+rng.randrange(-40,41))&65535,2))
            writes.append((o+12,rng.randrange(1,17),1));writes.append((o+13,rng.randrange(1,17),1))
            writes.append((o+14,rng.choice((0,0,0,1)),1))
            writes.append((o+16,rng.randrange(65536),2));writes.append((o+18,rng.randrange(256),1))
            writes.append((o+10,rng.randrange(256),1))
    frame=(rng.randrange(32768)*2+big) if rng.random()<0.9 else rng.randrange(65536)
    results=[]
    for which in range(2):
        assert r.core.retro_unserialize(states[which*2+big],size)
        for off,val,sz in writes:
            if off>=PS*2 and off<0x20000: r.ram[off:off+sz]=val.to_bytes(sz,'little')
            else: r.write('players',val,sz,off)
        r.write('frame',frame);r.write('combined',0,1)
        r.ram[0x1ff08:0x1ff0a]=[0,0]
        r.run(1)
        assert int.from_bytes(bytes(r.ram[0x1ff08:0x1ff0a]),'little')==0xa55a,('Trampoline did not finish',case,which)
        results.append(wram())
    if results[0]!=results[1]:
        diff=[hex(0x7e0000+i) for i in range(len(results[0])) if results[0][i]!=results[1][i]]
        raise AssertionError((case,big,'differs at',diff[:24]))
    after=results[0][ea+16];live=results[0][ea]
    hits+=after!=hp or not live;kills+=after==0 or not live
assert hits>100 and kills>30,('Insufficient coverage',hits,kills)
result={'cases':cases,'hits':hits,'kills':kills,'production_rom_sha256':hashlib.sha256((ROOT/'snes/sidearms_md_snes.sfc').read_bytes()).hexdigest(),'passed':True}
(ROOT/'build/qa/native-collide.json').write_text(json.dumps(result,indent=2)+'\n')
print(result)
