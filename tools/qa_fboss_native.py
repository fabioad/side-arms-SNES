#!/usr/bin/env python3
"""Compare the final boss tick (fboss_update -> 65816 native_fboss_loop) with
the C reference native_fboss_update_slow.

Real final-boss states are taken from gameplay, then the chain segments, the
frame parity, the players and the debug autohit flag are randomised (segments
are often parked on live shots so the hit path runs). Both routines run from
the same Snes9x state through a trampoline in unused bank 55 of the in-memory
test ROM (the production cartridge is unchanged), with NMI disabled; every byte
of WRAM above the direct page/stack area must match afterwards.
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
for fn in ('fboss_update','native_fboss_update_slow'):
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
fstate=symbols['tccs_src/logic/boss_final.asm_f']&0x1ffff
seg=fstate+4;SEG=28
ROLES=(0,1,0x48,0x4d,0x54)
r.logic(5);r.press('START');r.logic(10);r.press('START');r.logic(5);r.press('START')
for _ in range(3):r.press('B')
r.logic(450)
r.write('dbg_warp',10|(1<<8))
scenes=[]
for k in range(16):
    r.write('players',255,1,r.layout['invuln']);r.logic(25,['B'] if k%4!=3 else [])
    if r.ram[fstate]:
        roles=[r.ram[seg+i*SEG] for i in range(8)]
        assert all(x in ROLES for x in roles),('Seg layout?',roles)
        scenes.append(grab())
assert len(scenes)>=10,('final boss not active',len(scenes))
L=r.layout;PS=L['player_size']
live=symbols['native_live_shots_arr']&0x1ffff
scratch=symbols['native_fbl_regs']&0x1ffff
skip=[(0,0x2000),(0x1ff00,0x1ff10),(scratch,scratch+6)]
def wram():
    m=bytearray(r.ram)
    for a,b in skip:m[a:b]=bytes(b-a)
    return m
rng=random.Random(0x6005);cases=2000
events=hits=kills=touches=offs=0
for case in range(cases):
    states=scenes[case%len(scenes)]
    assert r.core.retro_unserialize(states[0],size)
    nshots=r.read('native_live_shots')
    shots=[(int.from_bytes(bytes(r.ram[live+i*12+4:live+i*12+6]),'little',signed=True),
            int.from_bytes(bytes(r.ram[live+i*12+6:live+i*12+8]),'little',signed=True)) for i in range(nshots)]
    writes=[]
    for k in range(8):
        o=seg+k*SEG
        if rng.random()<0.7:
            role=rng.choice((0,1,0x48,0x4d,0x4d,0x54)) if rng.random()<0.3 else r.ram[o]
            writes.append((o,role,1))
            if shots and rng.random()<0.5:
                cx,cy=rng.choice(shots)
                writes.append((o+2,(cy-8+rng.randrange(-8,9))&65535,2));writes.append((o+4,(cx-8+rng.randrange(-8,9))&65535,2))
            elif rng.random()<0.3:
                writes.append((o+2,rng.randrange(-16,240)&65535,2));writes.append((o+4,rng.randrange(0x20,0x1d0),2))
            writes.append((o+6,rng.randrange(-3,4)&255,1));writes.append((o+7,rng.randrange(-3,4)&255,1))
            writes.append((o+8,rng.choice((1,1,2,3,rng.randrange(256))),1))
            writes.append((o+21,rng.choice((1,1,2,3,40)),1))
            writes.append((o+23,rng.choice((0,0,0,1)),1));writes.append((o+24,rng.choice((0,0,1)),1))
            writes.append((o+25,rng.choice((1,1,1,0)),1))
    for pi in range(2):
        b=pi*PS
        writes.append(('p',b,rng.choice((0,1,1,2)),2))
        writes.append(('p',b+L['invuln'],rng.choice((0,0,1)),1))
        if rng.random()<0.3:
            writes.append(('p',b+L['x'],rng.randrange(-32,300)&65535,2))
            writes.append(('p',b+L['y'],rng.randrange(-32,240)&65535,2))
    frame=rng.randrange(65536)|(1 if rng.random()<0.75 else 0)
    autohit=1 if rng.random()<0.1 else 0
    noshots=rng.random()<0.1
    results=[]
    for which in range(2):
        assert r.core.retro_unserialize(states[which],size)
        for w in writes:
            if w[0]=='p':r.write('players',w[2],w[3],w[1])
            else:off,val,sz=w;r.ram[off:off+sz]=val.to_bytes(sz,'little')
        r.write('frame',frame);r.write('boss_dbg_autohit',autohit,1)
        if noshots:r.write('native_live_shots',0)
        r.ram[0x1ff08:0x1ff0a]=[0,0]
        before=bytes(r.ram[seg:seg+8*SEG])
        for _ in range(4):
            r.run(1)
            if int.from_bytes(bytes(r.ram[0x1ff08:0x1ff0a]),'little')==0xa55a:break
        assert int.from_bytes(bytes(r.ram[0x1ff08:0x1ff0a]),'little')==0xa55a,('Trampoline did not finish',case,which)
        results.append(wram())
    if results[0]!=results[1]:
        diff=[hex(0x7e0000+i) for i in range(len(results[0])) if results[0][i]!=results[1][i]]
        for k in range(8):
            print(k,before[k*SEG:k*SEG+26].hex(' '),'|',results[0][seg+k*SEG:seg+k*SEG+26].hex(' '),'|',results[1][seg+k*SEG:seg+k*SEG+26].hex(' '))
        base=symbols['players']&0x1ffff
        for pi in range(2):print('P',pi,[results[w][base+pi*PS:base+pi*PS+8].hex(' ') for w in (0,1)])
        print('frame',hex(frame),'autohit',autohit,'noshots',noshots,'shots',shots)
        raise AssertionError((case,'differs at',diff[:24]))
    after=results[0]
    for k in range(8):
        o=seg+k*SEG
        if before[k*SEG]==0:continue
        if before[k*SEG+8]==1:events+=1
        if after[o+21]!=before[k*SEG+21]:hits+=1
        if before[k*SEG]!=1 and after[o]==1:kills+=1
        if before[k*SEG]!=0 and after[o]==0:offs+=1
assert events>1000 and hits>200 and kills>20 and offs>5,('Insufficient coverage',events,hits,kills,offs)
result={'cases':cases,'scenes':len(scenes),'segment_events':events,'segment_hits':hits,'segment_kills':kills,'segments_off':offs,'production_rom_sha256':hashlib.sha256((ROOT/'snes/sidearms_md_snes.sfc').read_bytes()).hexdigest(),'passed':True}
(ROOT/'build/qa/native-fboss.json').write_text(json.dumps(result,indent=2)+'\n')
print(result)
