#include "palette.h"
#include "gen/assets.h"
u16 pal_source[64],pal_shown[64];
#define source pal_source
#define shown pal_shown
u8 color_mode=COLOR_VIVID;
extern void native_palette(u16 index,const u16 *src,u16 n);
typedef union { const u16 *ptr; struct { u16 addr,bank; } w; } PalPtr;
extern u8 native_pal_load(u16 index,u16 bank,u16 addr,u16 count);
void pal_load_slow(u16 index,const u16 *cols,u16 count)
{
    u16 i,c,k;
    memcpy(source+index,cols,count*2);
    for(i=index;i<index+count;i++) {
        c=source[i]; k=((c>>1)&7)|(((c>>5)&7)<<3)|(((c>>9)&7)<<6);
        shown[i]=color_mode==COLOR_VIVID?vivid_lut[k]:c;
    }
    native_palette(index,shown+index,count);
}
void pal_load(u16 index,const u16 *cols,u16 count)
{
    PalPtr p; p.ptr=cols;
    if(!native_pal_load(index,p.w.bank,p.w.addr,count)) pal_load_slow(index,cols,count);
}
void pal_set_mode(u8 mode) { color_mode=mode; pal_load(0,source,64); }
