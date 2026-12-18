#!/usr/bin/env python3
"""Compare the 65816 native_collect_shots with the C reference native_collect_shots_slow.

Only the in-memory test ROM gains a tiny trampoline in unused bank 55. The
production cartridge is unchanged. Each case runs both routines from the same
Snes9x state and the same randomised players, then compares every output.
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
for fn in ('native_collect_shots','native_collect_shots_slow'):
    code=bytearray.fromhex('18 fb c2 30 08')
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
r=Runner(False,rom_patch=patch);r.logic(5)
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
for which in range(2):
    base[pos+14:pos+16]=(which*256).to_bytes(2,'big')
    states.append(C.create_string_buffer(bytes(base)))
r.core.retro_unserialize.argtypes=[C.c_void_p,C.c_size_t];r.core.retro_unserialize.restype=C.c_bool
L=r.layout;PS=L['player_size'];SH=L['shots'];SS=L['shot_size']
def s16(rng):
    return rng.choice((rng.randrange(-64,400),rng.randrange(-32768,32768),rng.choice((-32768,32767,-32761,32760))))
def outputs():
    n=r.read('native_live_shots',2)
    out={'n':n,'p2':r.read('native_live_p2',2),
         'box':[r.read(k,2) for k in ('native_shots_x0','native_shots_x1','native_shots_y0','native_shots_y1')],
         'pl':[r.read(k,1,i) for k in ('pl_alive','pl_y','pl_x2') for i in range(2)]}
    out['list']=[r.read('native_live_shots_arr',2,j) for j in range(0,12*n,2)]
    return out
rng=random.Random(816);cases=1500;total=0;empty=0
for case in range(cases):
    writes=[]
    for pi in range(2):
        b=pi*PS
        writes.append((b,rng.choice((0,1,1,2)),2))
        writes.append((b+L['x'],s16(rng)&65535,2));writes.append((b+L['y'],s16(rng)&65535,2))
        density=rng.choice((0,0.2,0.6,1))
        for k in range(9):
            o=b+SH+k*SS
            writes.append((o+8,(1 if rng.random()<density else rng.choice((0,2))),1))
            writes.append((o,s16(rng)&65535,2));writes.append((o+2,s16(rng)&65535,2))
            writes.append((o+12,rng.choice((rng.randrange(4,20),rng.randrange(256))),1))
            writes.append((o+13,rng.choice((rng.randrange(4,20),rng.randrange(256))),1))
    junk=[rng.randrange(65536) for _ in range(6)]
    results=[]
    for which in range(2):
        assert r.core.retro_unserialize(states[which],size)
        for off,val,sz in writes:r.write('players',val,sz,off)
        for k,v in zip(('native_live_shots','native_live_p2','native_shots_x0','native_shots_x1','native_shots_y0','native_shots_y1'),junk):
            r.write(k,v,2)
        r.ram[0x1ff08:0x1ff0a]=[0,0]
        r.run(1)
        assert int.from_bytes(bytes(r.ram[0x1ff08:0x1ff0a]),'little')==0xa55a,('Trampoline did not finish',case,which)
        results.append(outputs())
    assert results[0]==results[1],(case,results)
    total+=results[0]['n'];empty+=results[0]['n']==0
assert total>2000 and empty>50,'Insufficient coverage'
result={'cases':cases,'shots':total,'empty_cases':empty,'production_rom_sha256':hashlib.sha256((ROOT/'snes/sidearms_md_snes.sfc').read_bytes()).hexdigest(),'passed':True}
(ROOT/'build/qa/native-collect.json').write_text(json.dumps(result,indent=2)+'\n')
print(result)
