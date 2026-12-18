#!/usr/bin/env python3
"""Compare the 65816 JOY_readJoypad / native_input_map with their C references
(native_joy_read_slow / native_input_map_slow) on random pads, control
configurations, player states and autofire counters. Both run from the same
Snes9x state through probe trampolines (production ROM unchanged); the return
value and all WRAM above the direct page/stack area must match."""
import hashlib,json,random
from native_probe import Probe,symbols,le
from test_snes import ROOT
s=symbols()
def call(fn,nargs):
    b=bytearray.fromhex('18 fb c2 30 08')
    for k in reversed(range(nargs)):b+=bytes.fromhex('af')+le(0x7fff40+2*k,3)+b'\x48'
    b+=b'\x22'+le(s[fn],3)+bytes.fromhex('c2 30 3b 18 69')+le(2*nargs)+b'\x1b'
    b+=bytes.fromhex('a5 00 8f 46 ff 7f')                      # lda tcc__r0 ; sta $7fff46
    b+=bytes.fromhex('a9 5a a5 8f 08 ff 7f 28 db')
    return bytes(b)
p=Probe([call('JOY_readJoypad',1),call('native_joy_read_slow',1),
         call('native_input_map',3),call('native_input_map_slow',3)])
r=p.r;rng=random.Random(2048)
players=s['players']&0x1ffff
def wram():
    m=bytearray(r.ram);m[0:0x2000]=bytes(0x2000);m[0x1ff00:0x1ff10]=bytes(16);return bytes(m)
def args(vals):
    for k,v in enumerate(vals):r.ram[0x1ff40+2*k:0x1ff42+2*k]=le(v)
joy=0
for case in range(400):
    port=rng.randrange(2);keys=[rng.randrange(65536),rng.randrange(65536)];out=[]
    for slow in range(2):
        p.restore(slow);r.ram[0x15c:0x160]=le(keys[0])+le(keys[1]);args([port]);p.run()
        out.append((bytes(r.ram[0x1ff46:0x1ff48]),wram()))
    assert out[0]==out[1],('joy',case,port,keys)
    joy+=1
mapped=fired=autofire=reqs=0
for case in range(6000):
    i=rng.randrange(2)
    rr=rng.choice((0,rng.randrange(4096),rng.randrange(65536),rng.choice((16,32,48,64,256,512,1024))|rng.randrange(16)))
    pressed=rng.randrange(4096) if rng.random()<0.5 else rr
    cfg=bytes([rng.randrange(8) if rng.random()<0.2 else rng.randrange(3) for _ in range(3)]+
              [rng.choice((0,1,2,3,4,7,8,8,9,12)) for _ in range(3)]+[rng.randrange(2),rng.randrange(2)])
    six=bytes([rng.randrange(2),rng.randrange(2)]);af=bytes(rng.randrange(256) if rng.random()<0.3 else rng.randrange(6) for _ in range(4))
    comb=rng.choice((0,0,0,1,2));req=bytes([rng.randrange(9),rng.randrange(9)])
    pl=[]
    for k in range(2):
        pl.append((rng.choice((0,1,1,1,2)),rng.randrange(2),rng.choice((0,1,2,3,4,5,5)),rng.choice((0,1,1,1))))
    out=[]
    for slow in range(2):
        p.restore(2+slow)
        a=s['pad_cfg']&0x1ffff;r.ram[a:a+8]=cfg
        a=s['pad_six']&0x1ffff;r.ram[a:a+2]=six
        a=s['native_af_t']&0x1ffff;r.ram[a:a+4]=af
        a=s['pad_weapon_req']&0x1ffff;r.ram[a:a+2]=req
        r.write('combined',comb,1)
        for k,(st,face,wpn,inplay) in enumerate(pl):
            b=players+k*284;r.ram[b:b+2]=le(st);r.ram[b+12]=face;r.ram[b+15]=wpn;r.ram[b+234]=inplay
        args([i,rr,pressed]);p.run()
        out.append((bytes(r.ram[0x1ff46:0x1ff47]),wram()))
    if out[0]!=out[1]:
        d=[hex(0x7e0000+k) for k in range(len(out[0][1])) if out[0][1][k]!=out[1][1][k]]
        raise AssertionError(('map',case,i,hex(rr),hex(pressed),cfg.hex(),six.hex(),af.hex(),comb,pl,out[0][0].hex(),out[1][0].hex(),d[:8]))
    b=out[0][0][0];mapped+=1
    if b&0x30:fired+=1
    if rr and (rr&0x30 or rr&0x700) and b&0x30==0:autofire+=1
    a=s['pad_weapon_req']&0x1ffff
    if out[0][1][a:a+2]!=req:reqs+=1
assert fired>1000 and autofire>200 and reqs>100,('coverage',fired,autofire,reqs)
result={'rom_sha256':hashlib.sha256((ROOT/'snes/sidearms_md_snes.sfc').read_bytes()).hexdigest(),'joy_cases':joy,'map_cases':mapped,'fire_outputs':fired,'suppressed_fire':autofire,'weapon_requests':reqs,'passed':True}
(ROOT/'build/qa/native-input.json').write_text(json.dumps(result,indent=2)+'\n');print(result)
