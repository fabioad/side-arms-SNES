#!/usr/bin/env python3
"""Compare the 65816 native_pj_update with the C reference native_pj_update_slow.

Real boss states (sprite boss, wheel, final chain) are taken from gameplay, then
the bullet slots and the players are randomised. Both routines run from the same
Snes9x state through a trampoline in unused bank 55 of the in-memory test ROM
(the production cartridge is unchanged), with NMI disabled; every byte of WRAM
above the direct page/stack area must match afterwards.
"""
import ctypes as C
import random,re,json,hashlib
from test_snes import Runner,ROOT
symbols={}
for line in (ROOT/'snes/sidearms_md_snes.sym').read_text().splitlines():
    m=re.match(r'([0-9a-fA-F]+) (\S+)$',line)
    if m:symbols[m[2]]=int(m[1],16)
def le(n,size=2):return n.to_bytes(size,'little')
codes=[]
for fn in ('native_pj_update','native_pj_update_slow'):
    code=bytearray.fromhex('18 fb c2 30 08 e2 20 a9 00 8f 00 42 00 c2 30')
    code+=b'\x22'+le(symbols[fn],3)
    code+=bytes.fromhex('a9 5a a5 8f 08 ff 7f 28 db')
    codes.append(code)
def patch(raw):
    raw=bytearray(raw);start=55*65536
    for i,code in enumerate(codes):
        off=start+i*256
        assert len(set(raw[off:off+len(code)]))==1,'Test trampoline bank is occupied'
        raw[off:off+len(code)]=code
    return bytes(raw)
r=Runner(False,rom_patch=patch)
r.core.retro_serialize_size.restype=C.c_size_t
r.core.retro_serialize.argtypes=[C.c_void_p,C.c_size_t]
r.core.retro_unserialize.argtypes=[C.c_void_p,C.c_size_t];r.core.retro_unserialize.restype=C.c_bool
size=r.core.retro_serialize_size()
def grab():
    buf=C.create_string_buffer(size);assert r.core.retro_serialize(buf,size)
    base=bytearray(buf.raw);pos=base.index(b'\n')+1
    while base[pos:pos+3]!=b'REG':pos+=11+int(base[pos+4:pos+10])
    pos+=11
    base[pos]=0xf7;base[pos+8:pos+10]=(0x1ff0).to_bytes(2,'big');base[pos+6:pos+8]=b'\0\0'
    out=[]
    for i in range(2):
        base[pos+14:pos+16]=(i*256).to_bytes(2,'big');out.append(C.create_string_buffer(bytes(base)))
    return out
r.logic(5);r.press('START');r.logic(10);r.press('START');r.logic(5);r.press('START')
for _ in range(3):r.press('B')
r.logic(450)
scenes=[]
for section,boss in ((10,1),(7,1),(4,1),(8,2),(2,1)):
    r.write('dbg_warp',section|(boss<<8))
    for k in range(4):
        r.write('players',255,1,r.layout['invuln']);r.logic(60,['B'] if k&1 else [])
        scenes.append(((section,boss),grab()))
L=r.layout;PS=L['player_size']
pj=r.addr('native_pj')&0x1ffff
scratch=symbols['native_pju_small']&0x1ffff   # native-only scratch (small_check, lvl)
skip=[(0,0x2000),(0x1ff00,0x1ff10),(scratch,scratch+4)]
def wram():
    m=bytearray(r.ram)
    for a,b in skip:m[a:b]=bytes(b-a)
    return m
rng=random.Random(4022);cases=1500;bullets=0;kills=0;others=0
for case in range(cases):
    scene,states=scenes[case%len(scenes)]
    assert r.core.retro_unserialize(states[0],size)
    before=bytes(r.ram[pj:pj+40*32])
    kinds=[before[k*32] for k in range(40)]
    writes=[]
    for k in range(40):
        o=pj+k*32
        if kinds[k] in (0,3) and rng.random()<0.5:
            kind=3 if rng.random()<0.8 else 0
            writes.append((o,kind,1));writes.append((o+1,rng.choice((0,1,255)),1))
            writes.append((o+2,rng.choice((rng.randrange(-8,250),rng.randrange(65536)))&65535,2))
            writes.append((o+4,rng.choice((rng.randrange(0x20,0x1d0),rng.randrange(65536)))&65535,2))
            writes.append((o+12,rng.choice((0,1,1)),1))
            writes.append((o+24,rng.randrange(32),1));writes.append((o+25,rng.randrange(256) if rng.random()<0.05 else rng.randrange(4),1))
            writes.append((o+26,rng.randrange(2,20),1));writes.append((o+27,rng.randrange(2,20),1))
            writes.append((o+28,rng.choice((255,255,rng.randrange(40))),1))
            kinds[k]=kind
        elif kinds[k]==0 and rng.random()<0.15:
            # beam / missile / blast / spark with real step tables (st at +16)
            kind=rng.choice((1,2,2,4,5,5))
            if kind==2:st,n,i=symbols['missile_heading'],rng.choice((0,0,3)),0
            else:st,n=rng.choice((symbols['small_explosion_steps'],symbols['final_blast_steps'])),7;i=rng.randrange(7)
            heading=rng.randrange(16)*2
            if kind==2 and n==0:i=heading>>1
            writes+=[(o,kind,1),(o+1,255,1),(o+2,rng.randrange(-8,250)&65535,2),(o+4,rng.randrange(0x20,0x1d0),2),
                     (o+8,rng.randrange(1,4),1),(o+9,i,1),(o+10,n,1),(o+11,rng.randrange(2),1),(o+12,rng.choice((0,1)),1),
                     (o+16,st&0xffffff,4),(o+23,heading,1),(o+26,rng.randrange(2,20),1),(o+27,rng.randrange(2,20),1),(o+28,255,1)]
            kinds[k]=kind
    for pi in range(2):
        b=pi*PS
        writes.append(('p',b,rng.choice((0,1,1,2)),2))
        writes.append(('p',b+L['invuln'],rng.choice((0,0,1)),1))
        writes.append(('p',b+L['x'],rng.randrange(-32,300)&65535,2))
        writes.append(('p',b+L['y'],rng.randrange(-32,240)&65535,2))
    frame=rng.randrange(65536);speed=rng.choice((2,3,4,5,6,7))
    live=sum(1 for k in kinds if k)
    results=[]
    for which in range(2):
        assert r.core.retro_unserialize(states[which],size)
        for w in writes:
            if w[0]=='p':r.write('players',w[2],w[3],w[1])
            else:off,val,sz=w;r.ram[off:off+sz]=val.to_bytes(sz,'little')
        r.write('native_pj_live',live);r.write('frame',frame);r.write('level_bullet_speed',speed,1)
        r.ram[0x1ff08:0x1ff0a]=[0,0]
        r.run(1)
        assert int.from_bytes(bytes(r.ram[0x1ff08:0x1ff0a]),'little')==0xa55a,('Trampoline did not finish',case,which)
        results.append(wram())
    if results[0]!=results[1]:
        diff=[hex(0x7e0000+i) for i in range(len(results[0])) if results[0][i]!=results[1][i]]
        raise AssertionError((case,scene,'differs at',diff[:24]))
    after=results[0]
    bullets+=sum(1 for k in range(40) if kinds[k]==3)
    kills+=sum(1 for k in range(40) if kinds[k]==3 and after[pj+k*32]==0)
    others+=sum(1 for k in range(40) if kinds[k] not in (0,3))
assert bullets>5000 and kills>500 and others>50,('Insufficient coverage',bullets,kills,others)
result={'cases':cases,'scenes':sorted({s for s,_ in scenes}),'bullets':bullets,'bullet_kills':kills,'other_projectiles':others,'production_rom_sha256':hashlib.sha256((ROOT/'snes/sidearms_md_snes.sfc').read_bytes()).hexdigest(),'passed':True}
(ROOT/'build/qa/native-pj.json').write_text(json.dumps(result,indent=2)+'\n')
print(result)
