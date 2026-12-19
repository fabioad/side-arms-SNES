.INCLUDE "hdr.asm"
.BASE $00
.RAMSECTION "port_bss" BANK $7e SLOT 2 ORGA $2000 FORCE KEEP
.ENDS
.BASE $c0
.SECTION "native_oam" SUPERFREE
; Clear the packed OAM table once. Every native_obj call owns a distinct
; entry until the next clear, allowing high-table bits to be ORed in.
native_oam_clear:
    php
    phx
    rep #$30
    lda.l native_spr_count
    and #255
    beq native_oam_high_clear
    asl a
    asl a
    tax
    dex
    dex
    dex
    dex
    lda #$e000
-   sta.l oamMemory,x
    dex
    dex
    dex
    dex
    bpl -
native_oam_high_clear:
    ldx #30
    lda #0
-   sta.l oamMemory+512,x
    dex
    dex
    bpl -
    plx
    plp
    rtl

; 816-tcc stack parameters: offset, x, y, tile/attributes, large.
; Preserve signed X's ninth bit; SDK oamSetEx(OBJ_SHOW) clears that bit.
native_obj:
    php
    phb
    phx
    phy
    rep #$30
    lda 10,s
    tax
    lda 12,s
    sep #$20
    sta.l oamMemory,x
    rep #$20
    lda 14,s
    sep #$20
    sta.l oamMemory+1,x
    rep #$20
    lda 16,s
    sta.l oamMemory+2,x
    lda 10,s
    and #12
    tay
    lda 12,s
    and #$0100
    beq native_obj_no_x
    iny
native_obj_no_x:
    lda 18,s
    and #1
    beq native_obj_no_large
    iny
    iny
native_obj_no_large:
    lda 10,s
    lsr a
    lsr a
    lsr a
    lsr a
    tax
    phk
    plb
    sep #$20
    lda native_obj_mask,y
    ora.l oamMemory+512,x
    sta.l oamMemory+512,x
    rep #$30
    ply
    plx
    plb
    plp
    rtl
native_obj_mask:
    .db 0,1,2,3,0,4,8,12,0,16,32,48,0,64,128,192
.ENDS
.BASE $00
.RAMSECTION "native_cache_indices" BANK $7f SLOT 3 KEEP
native_sprite_hint dsb 32768
native_meta_slot dsb 1024
.ENDS
.BASE $C0
.SECTION "native_clear_bss" SUPERFREE
native_clear_bss:
    php
    phb
    rep #$30
    pea $7e7e
    plb
    plb
    ldx #((SECTIONEND_port_bss-SECTIONSTART_port_bss+1)&$fffe)
    beq +
-   dex
    dex
    stz.w $2000,x
    bne -
+   plb
    plp
    rtl
.ENDS
.SECTION "native_offset" SUPERFREE
; 816-tcc's pointer + u32 expression drops the high-word result.
; Explicit full-width HiROM address arithmetic, returned in the pointer ABI.
native_offset:
    php
    rep #$30
    clc
    lda 5,s
    adc 9,s
    sta.b tcc__r0
    lda 7,s
    adc 11,s
    sta.b tcc__r0h
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_vblank_dma" SUPERFREE
; Flush prepared transfers in bounded VBlank batches. X is the descriptor's
; byte offset, Y is its conservative DMA-byte cost (including setup overhead).
; Keep the display enabled while large scene loads span several VBlanks.
native_flush:
    php
    phb
    phx
    phy
    rep #$30
    lda #0
    sep #$20
    pha
    plb
    rep #$20
    ldx #0
    ldy #0
native_flush_next:
    txa
    lsr a
    cmp.l queue_count
    bcc +
    brl native_flush_finish
+   lda.l queue_size,x
    sta.b tcc__r1
    tya
    clc
    adc.b tcc__r1
    adc #96
    cmp.l native_dma_budget
    bcc native_flush_transfer
    beq native_flush_transfer
    tya
    sta.b tcc__r2
    lda.l native_dma_budget
    sec
    sbc.b tcc__r2
    bcc native_flush_wait
    sec
    sbc #96
    bcc native_flush_wait
    and #$fffe
    cmp #128
    bcc native_flush_wait
    sta.b tcc__r1
    tya
    clc
    adc.b tcc__r1
    adc #96
    bra native_flush_transfer
native_flush_wait:
    sep #$20
    lda.l $4212
    bmi +
    rep #$20
    lda.l native_dma_late
    inc a
    sta.l native_dma_late
+   rep #$20
    jsl native_next_vblank
    ldy #0
    brl native_flush_next
native_flush_transfer:
    tay
    lda.l queue_dest,x
    sta $2116
    lda.b tcc__r1
    sta $4305
    lda.l queue_off,x
    sta $4302
    lda #$1801
    sta $4300
    sep #$20
    lda.l queue_bank,x
    sta $4304
    lda.l queue_bank+1,x
    sta $2115
    lda #1
    sta $420b
    rep #$20
    lda.b tcc__r1
    cmp.l queue_size,x
    beq native_flush_advance
    lda.l queue_size,x
    sec
    sbc.b tcc__r1
    sta.l queue_size,x
    lda.l queue_off,x
    clc
    adc.b tcc__r1
    sta.l queue_off,x
    lda.b tcc__r1
    lsr a
    sta.b tcc__r2
    lda.l queue_bank,x
    and #$0100
    beq native_flush_dest
    lda.b tcc__r2
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.b tcc__r2
native_flush_dest:
    lda.l queue_dest,x
    clc
    adc.b tcc__r2
    sta.l queue_dest,x
    lda.l native_dma_splits
    inc a
    sta.l native_dma_splits
    brl native_flush_next
native_flush_advance:
    inx
    inx
    brl native_flush_next
native_flush_finish:
    sep #$20
    lda.l paldirty
    beq native_flush_oam
    stz $2121
    rep #$20
    lda #$2200
    sta $4300
    lda #palram
    sta $4302
    lda #512
    sta $4305
    sep #$20
    lda #:palram
    sta $4304
    lda #1
    sta $420b
    lda #0
    sta.l paldirty
native_flush_oam:
    rep #$30
    jsl oamUpdate
    jsl native_parallax_commit
    sep #$20
    lda.l $4212
    bmi +
    rep #$20
    lda.l native_dma_late
    inc a
    sta.l native_dma_late
+   rep #$30
    lda #0
    sta.l queue_count
    sta.l queue_used
    sta.l queue_total
    lda.l snes_vblank_count
    sta.l native_last_vblank
    ply
    plx
    plb
    plp
    rtl
.ENDS

.BASE $00
.RAMSECTION "parallax_hdma_buffer" BANK $7f SLOT 3 KEEP
par_hdma_active dsb 100
par_hdma_pending dsb 100
par_column_map dsb 2048
par_xoff dsb 8
par_yoff dsb 8
par_last_columns dsb 8
par_lx dsb 8
par_vs dsb 2
par_scroll_x dsb 2
par_scroll_y dsb 2
par_map_register dsb 2
native_bg_x dsb 2
native_bg_y dsb 2
native_bg_map_register dsb 2
native_wheel_current dsb 4
native_wheel_shown dsb 2
native_wheel_active dsb 2
native_zone_scan_x dsb 2
native_zone_scan_y dsb 2
native_zone_rect dsb 10
native_zone_map dsb 4
native_bg_frame_fallback dsb 2
native_dma_splits dsb 2
native_sprite_missing_keys dsb 512
native_big_missing_keys dsb 512
native_sprite_missing_count dsb 2
native_big_missing_count dsb 2
.ENDS
.BASE $C0
.SECTION "parallax_commit" SUPERFREE
native_par_column:
    php
    phb
    phx
    phy
    rep #$30
    lda 12,s
    sta.b tcc__r1
    lda 14,s
    sta.b tcc__r1h
    lda 10,s
    asl a
    tax
    lda 16,s
    and #31
    asl a
    tay
    lda #32
    sta.b tcc__r2
par_column_loop:
    lda [tcc__r1],y
    sta.l par_column_map,x
    txa
    clc
    adc #64
    tax
    tya
    inc a
    inc a
    and #63
    tay
    dec.b tcc__r2
    bne par_column_loop
    ply
    plx
    plb
    plp
    rtl

native_par_rows:
    php
    phb
    phx
    phy
    rep #$30
    sep #$20
    lda #:par_hdma_pending
    pha
    plb
    rep #$20
    lda.w par_vs
    lsr a
    lsr a
    lsr a
    and #31
    sta.b tcc__r0
    lda.w par_vs
    and #7
    eor #7
    inc a
    sta.b tcc__r1
    lda #224
    sta.b tcc__r2
    ldy #0
par_rows_loop:
    lda.b tcc__r1
    sep #$20
    sta.w par_hdma_pending,y
    rep #$20
    ldx.b tcc__r0
    lda.l par_star_row,x
    and #255
    asl a
    tax
    lda.w par_lx,x
    sta.w par_hdma_pending+1,y
    iny
    iny
    iny
    lda.b tcc__r0
    inc a
    and #31
    sta.b tcc__r0
    lda.b tcc__r2
    sec
    sbc.b tcc__r1
    beq par_rows_end
    sta.b tcc__r2
    cmp #8
    bcc +
    lda #8
+   sta.b tcc__r1
    bra par_rows_loop
par_rows_end:
    sep #$20
    lda #0
    sta.w par_hdma_pending,y
    rep #$30
    ply
    plx
    plb
    plp
    rtl

; Snapshot the next HDMA table only after all graphics have been committed.
; Channel 7 is reserved for BG3 horizontal offsets (two writes to $2111).
; Intermediate VBlanks retain the previous immutable table.
native_parallax_commit:
    php
    phx
    rep #$30
    lda.l par_hdma_enabled
    beq par_hdma_off
    ldx #98
-   lda.l par_hdma_pending,x
    sta.l par_hdma_active,x
    dex
    dex
    bpl -
    lda #$1102
    sta.l $4370
    lda #par_hdma_active
    sta.l $4372
    sep #$20
    lda #:par_hdma_active
    sta.l $4374
    lda #$80
    sta.l $420c
    bra par_hdma_done
par_hdma_off:
    sep #$20
    lda #0
    sta.l $420c
par_hdma_done:
    lda.l native_bg_map_register
    sta.l $2108
    lda.l native_bg_x
    sta.l $210f
    lda.l native_bg_x+1
    sta.l $210f
    lda.l native_bg_y
    sta.l $2110
    lda.l native_bg_y+1
    sta.l $2110
    ; The previous frame's HDMA can overwrite scroll writes made by the
    ; simulation. Commit both registers after disabling/replacing that table.
    lda.l par_map_register
    sta.l $2109
    lda.l par_scroll_x
    sta.l $2111
    lda.l par_scroll_x+1
    sta.l $2111
    lda.l par_scroll_y
    sta.l $2112
    lda.l par_scroll_y+1
    sta.l $2112
    rep #$30
    plx
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_enemy_move" SUPERFREE
; Enemy's fixed layout is 40 bytes. Move by signed dy/dx, then apply the
; arcade's wrapped Y and raw X bounds. Same result as the original C move().
native_enemy_move:
    php
    phb
    phx
    phy
    rep #$30
    lda 10,s
    sta.b tcc__r1
    lda 12,s
    sta.b tcc__r1h
    lda 14,s
    and #255
    sta.b tcc__r0h
    jsr native_enemy_move_body
    ply
    plx
    plb
    plp
    rtl
native_enemy_move_fast:
    sta.b tcc__r0h
    ldy.b tcc__r4
    sep #$20
    lda.w $0008,y
    rep #$20
    and #$00ff
    cmp #128
    bcc +
    ora #$ff00
+   clc
    adc.w $0006,y
    clc
    adc #16
    and #255
    sta.b tcc__r1
    cmp #241
    bcc native_emf_y_ok
    cmp #248
    bcs native_emf_wrap
    bra native_emf_kill
native_emf_wrap:
    lda.b tcc__r0h
    and #255
    beq native_emf_kill
    lda.b tcc__r1
native_emf_y_ok:
    cmp #248
    bcc +
    ora #$ff00
+   sec
    sbc #16
    sta.w $0006,y
    sep #$20
    lda.w $0009,y
    rep #$20
    and #$00ff
    cmp #128
    bcc +
    ora #$ff00
+   clc
    adc.w $0004,y
    sta.w $0004,y
    clc
    adc #96
    cmp #448
    bcs native_emf_kill
    sta.b tcc__r1
    lda.b tcc__r0h
    and #255
    beq native_emf_smallx
    lda.b tcc__r1
    cmp #32
    bcc native_emf_kill
    bra native_emf_moved
native_emf_smallx:
    lda.b tcc__r1
    cmp #48
    bcc native_emf_kill
native_emf_moved:
    lda #1
    sta.b tcc__r0
    rtl
native_emf_kill:
    lda.b tcc__r4
    sta.b tcc__r1
    lda.b tcc__r4h
    sta.b tcc__r1h
    pei (tcc__r1h)
    pei (tcc__r1)
    jsl en_remove
    pla
    pla
    stz.b tcc__r0
    rtl
native_enemy_move_body:
    ldy #8
    lda #0
    sep #$20
    lda [tcc__r1],y
    rep #$20
    cmp #128
    bcc +
    ora #$ff00
+   ldy #6
    clc
    adc [tcc__r1],y
    clc
    adc #16
    and #255
    cmp #241
    bcc native_enemy_y_ok
    cmp #248
    bcs native_enemy_check_small
    bra native_enemy_kill
native_enemy_check_small:
    tax
    lda.b tcc__r0h
    and #255
    beq native_enemy_kill
    txa
native_enemy_y_ok:
    cmp #248
    bcc +
    ora #$ff00
+   sec
    sbc #16
    sta [tcc__r1],y
    ldy #9
    lda #0
    sep #$20
    lda [tcc__r1],y
    rep #$20
    cmp #128
    bcc +
    ora #$ff00
+   ldy #4
    clc
    adc [tcc__r1],y
    sta [tcc__r1],y
    clc
    adc #96
    cmp #448
    bcs native_enemy_kill
    tax
    lda.b tcc__r0h
    and #255
    beq native_enemy_small_x
    txa
    cmp #32
    bcc native_enemy_kill
    bra native_enemy_moved
native_enemy_small_x:
    txa
    cmp #48
    bcc native_enemy_kill
native_enemy_moved:
    lda #1
    sta.b tcc__r0
    bra native_enemy_move_return
native_enemy_kill:
    pei (tcc__r1h)
    pei (tcc__r1)
    jsl en_remove
    pla
    pla
    stz.b tcc__r0
native_enemy_move_return:
    rts
.ENDS

.BASE $00
.RAMSECTION "native_bands_ram" APPENDTO "port_bss"
native_enemy_band dsb 10
.ENDS
.BASE $C0
.SECTION "native_enemy_bands" SUPERFREE
native_enemy_bands:
    php
    phx
    phy
    rep #$30
    lda #0
    ldx #8
-   sta.l native_enemy_band,x
    dex
    dex
    bpl -
    lda #:players
    sta.b tcc__r1h
    lda #players
    sta.b tcc__r1
    lda #2
    sta.b tcc__r3
    sta.b tcc__r5
    lda #284
    sta.b tcc__r4
    jsr native_bands_pool
    lda #:en_big
    sta.b tcc__r1h
    lda #en_big
    sta.b tcc__r1
    lda #9
    sta.b tcc__r3
    lda #1
    sta.b tcc__r5
    lda #40
    sta.b tcc__r4
    jsr native_bands_pool
    lda #:en_small
    sta.b tcc__r1h
    lda #en_small
    sta.b tcc__r1
    lda #16
    sta.b tcc__r3
    stz.b tcc__r5
    jsr native_bands_pool
    lda #:en_item
    sta.b tcc__r1h
    lda #en_item
    sta.b tcc__r1
    lda #8
    sta.b tcc__r3
    jsr native_bands_pool
    stz.b tcc__r0
    ldx #9
-   lda.l native_enemy_band,x
    and #255
    cmp #21
    bcs native_bands_over
    dex
    bpl -
    bra native_bands_done
native_bands_over:
    inc.b tcc__r0
native_bands_done:
    ply
    plx
    plp
    rtl
native_bands_pool:
    ldy #0
    lda [tcc__r1],y
    and #255
    bne +
    brl native_bands_next
+   lda.b tcc__r5
    cmp #2
    beq native_bands_live
    ldy #12
    lda [tcc__r1],y
    bne native_bands_live
    brl native_bands_next
native_bands_live:
    ldy #6
    lda [tcc__r1],y
    clc
    adc #32
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    tax
    stx.b tcc__r2
    lda.b tcc__r5
    beq native_bands_small
    cpx #9
    bcs native_bands_next
    sep #$20
    lda.l native_enemy_band,x
    clc
    adc #2
    sta.l native_enemy_band,x
    lda.l native_enemy_band+1,x
    clc
    adc #2
    sta.l native_enemy_band+1,x
    rep #$20
    bra native_bands_next
native_bands_small:
    cpx #10
    bcs +
    sep #$20
    lda.l native_enemy_band,x
    inc a
    sta.l native_enemy_band,x
    rep #$20
+   lda [tcc__r1],y
    clc
    adc #47
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    cmp.b tcc__r2
    beq native_bands_next
    cmp #10
    bcs native_bands_next
    tax
    sep #$20
    lda.l native_enemy_band,x
    inc a
    sta.l native_enemy_band,x
    rep #$20
native_bands_next:
    clc
    lda.b tcc__r1
    adc.b tcc__r4
    sta.b tcc__r1
    dec.b tcc__r3
    beq +
    brl native_bands_pool
+   rts
.ENDS

.BASE $C0
.SECTION "native_copy_fast" SUPERFREE
; Fast queue insertion for immutable, bank-contained ROM graphics. RAM,
; large chunks and bank crossings retain the C snapshot/splitting path.
native_copy:
    php
    phb
    phx
    phy
    rep #$30
    lda 16,s
    bne +
    brl native_copy_return
+
    cmp #2049
    bcc +
    brl native_copy_fallback
+
    lda 10,s
    clc
    adc 16,s
    bcc +
    brl native_copy_fallback
+
    lda.l queue_count
    tax
    cpx #512
    bcc +
    brl native_copy_overflow
+
    lda.l queue_total
    clc
    adc 16,s
    cmp #30001
    bcc +
    brl native_copy_overflow
+
    sta.l queue_total
    txa
    asl a
    tax
    lda 12,s
    and #255
    cmp #$c0
    bcs native_copy_rom
    lda.l queue_used
    clc
    adc #queue_data
    sta.b tcc__r2
    lda 16,s
    pha
    lda 14,s
    pha
    lda 14,s
    pha
    pea :queue_data
    pei (tcc__r2)
    jsl memcpy
    rep #$30
    tsc
    clc
    adc #10
    tcs
    lda.l queue_count
    asl a
    tax
    lda.l queue_used
    clc
    adc #queue_data
    sta.l queue_off,x
    lda #($8000 | :queue_data)
    sta.l queue_bank,x
    lda.l queue_used
    clc
    adc 16,s
    sta.l queue_used
    bra native_copy_descriptor
native_copy_rom:
    lda 10,s
    sta.l queue_off,x
    lda 12,s
    and #255
    ora #$8000
    sta.l queue_bank,x
native_copy_descriptor:
    lda 14,s
    sta.l queue_dest,x
    lda 16,s
    sta.l queue_size,x
    lda.l queue_count
    inc a
    sta.l queue_count
native_copy_return:
    ply
    plx
    plb
    plp
    rtl
native_copy_overflow:
    lda.l native_dma_overflow
    inc a
    sta.l native_dma_overflow
    bra native_copy_return
native_copy_fallback:
    ply
    plx
    plb
    plp
    jml native_copy_slow
.ENDS

.BASE $C0
.SECTION "native_collision" SUPERFREE
; Same odd/even cadence and arcade x/2 latch as enemies.c::collide.
native_collision_tick:
    php
    phb
    phx
    phy
    rep #$30
    lda.l frame
    and #1
    sta.b tcc__r0
    lda 14,s
    and #255
    cmp.b tcc__r0
    beq native_collision_due
    cmp #0
    beq native_collision_skip
    lda.l combined
    and #255
    beq native_collision_skip
native_collision_due:
    lda 10,s
    sta.b tcc__r1
    lda 12,s
    sta.b tcc__r1h
    ldy #4
    lda [tcc__r1],y
    clc
    adc #96
    lsr a
    ldy #29
    sep #$20
    sta [tcc__r1],y
    rep #$20
    lda #1
    bra native_collision_tick_done
native_collision_skip:
    lda #0
native_collision_tick_done:
    sta.b tcc__r0
    ply
    plx
    plb
    plp
    rtl

; Return the first eligible player's index, or $ffff. The snapshots match
; collect_shots; current player state and immunity can change during collisions.
native_enemy_contact:
    php
    phb
    phx
    phy
    rep #$30
    lda 10,s
    sta.b tcc__r1
    lda 12,s
    sta.b tcc__r1h
    ldy #6
    lda [tcc__r1],y
    clc
    adc #16
    and #255
    sta.b tcc__r2
    ldy #29
    lda [tcc__r1],y
    and #255
    sta.b tcc__r3
    stz.b tcc__r0
native_contact_player:
    ldx.b tcc__r0
    lda.l pl_alive,x
    and #255
    bne +
    brl native_contact_next
+   lda.l pl_y,x
    and #255
    sta.b tcc__r4
    lda 14,s
    and #255
    bne +
    lda.b tcc__r4
    clc
    adc #8
    and #255
    sta.b tcc__r4
+   lda.b tcc__r4
    sec
    sbc.b tcc__r2
    bpl +
    eor #$ffff
    inc a
+   sta.b tcc__r4
    ldy #20
    lda [tcc__r1],y
    and #255
    sta.b tcc__r5
    lda.b tcc__r4
    cmp.b tcc__r5
    bcc +
    brl native_contact_next
+   lda.l pl_x2,x
    and #255
    sta.b tcc__r4
    lda 14,s
    and #255
    bne +
    lda.b tcc__r4
    clc
    adc #4
    and #255
    sta.b tcc__r4
+   lda.b tcc__r4
    sec
    sbc.b tcc__r3
    bpl +
    eor #$ffff
    inc a
+   sta.b tcc__r4
    ldy #21
    lda [tcc__r1],y
    and #255
    sta.b tcc__r5
    lda.b tcc__r4
    cmp.b tcc__r5
    bcs native_contact_next
    ldx #0
    lda.b tcc__r0
    beq +
    lda.l native_player_layout
    tax
+   lda.l players,x
    cmp #1
    bne native_contact_next
    lda 14,s
    and #255
    bne native_contact_hostile
    ldy #17
    lda [tcc__r1],y
    and #255
    bne native_contact_done
native_contact_hostile:
    lda.l players+23,x
    and #255
    beq native_contact_done
native_contact_next:
    inc.b tcc__r0
    lda.b tcc__r0
    cmp #2
    beq +
    brl native_contact_player
+   lda #$ffff
    sta.b tcc__r0
native_contact_done:
    ply
    plx
    plb
    plp
    rtl
.ENDS

.BASE $00
.RAMSECTION "native_vblank_state" APPENDTO "port_bss"
native_last_vblank dsb 2
native_vblank_reused dsb 2
native_dma_budget dsb 2
.ENDS
.BASE $C0
.SECTION "native_wait_vblank" SUPERFREE
; Reuse the current VBlank only when it has not committed a logical frame.
; The per-line budget reserves OAM/palette and setup time; queue rollover
; always waits for a fresh VBlank and samples its remaining transfer budget.
native_wait_vblank:
    php
    phx
    rep #$30
    lda #3800
    sta.l native_dma_budget
    lda.l snes_vblank_count
    cmp.l native_last_vblank
    beq native_wait_next
    sep #$20
    lda.l $4212
    and #$80
    beq native_wait_next
    lda.l $213f
    lda.l $2137
    lda.l $213d
    cmp #225
    bcc native_wait_next
    cmp #252
    bcs native_wait_next
    rep #$20
    and #255
    sec
    sbc #225
    asl a
    tax
    lda.l native_vblank_budget,x
    sta.l native_dma_budget
    lda.l native_vblank_reused
    inc a
    sta.l native_vblank_reused
    plx
    plp
    rtl
native_wait_next:
    rep #$30
    jsl native_next_vblank
    plx
    plp
    rtl
native_next_vblank:
    php
    phx
    rep #$30
    jsl WaitForVBlank
    sep #$20
    lda.l $213f
    lda.l $2137
    lda.l $213d
    cmp #225
    bcc native_fresh_short
    cmp #252
    bcs native_fresh_short
    rep #$20
    and #255
    sec
    sbc #225
    asl a
    tax
    lda.l native_vblank_budget,x
    bra native_fresh_store
native_fresh_short:
    rep #$20
    lda #100
native_fresh_store:
    sta.l native_dma_budget
    plx
    plp
    rtl
native_vblank_budget:
    .dw 3800,3650,3500,3350,3200,3050,2900,2750,2600,2450,2300,2150,2000,1850,1700,1550,1400,1250,1100,950,800,650,500,350,200,100,100
.ENDS

.BASE $00
.RAMSECTION "native_glyph_cache" BANK $7f SLOT 3 KEEP
native_glyph_hint dsb 16384
.ENDS
.BASE $00
.RAMSECTION "native_boss_scratch" BANK $7f SLOT 3 KEEP
native_pju_small dsb 2
native_pju_lvl dsb 2
native_fbl_regs dsb 6
native_pu_nx dsb 4
native_pu_ny dsb 4
native_pu_cur dsb 2
native_big_hint dsb 4096
native_draw_tmp dsb 10
native_pd_off dsb 2
native_pd_id dsb 2
native_pd_k dsb 4
.ENDS
.BASE $C0
.SECTION "native_boss_small_prefetch" SUPERFREE
native_prefetch_reset:
    lda #0
    sta.l native_boss_pf_count
    rtl
native_boss_prefetch_small:
    php
    phx
    phy
    rep #$30
    lda.l native_boss_pf_count
    cmp #22
    bcs native_bps_done
    asl a
    tax
    lda.l native_bps_keys,x
    sta.b tcc__r0
    lda.l native_boss_pf_count
    inc a
    sta.l native_boss_pf_count
    jsl native_small_prefetch_key
    rep #$30
native_bps_done:
    ply
    plx
    plp
    rtl
native_bps_keys:
    .dw $4120,$4121,$4122,$4123,$4124,$4125
    .dw $2a90,$2a91,$2a92,$2a93,$2a94,$2a95,$2a96,$2a97
    .dw $2a98,$2a99,$2a9a,$2a9b,$2a9c,$2a9d,$2a9e,$2a9f
.ENDS

.BASE $C0
.SECTION "native_big_prefetch" SUPERFREE
; bc_prefetch: load a 32x32 sprite composite into the big cache without
; emitting OAM, so boss colour changes do not stall on first draw.
native_big_prefetch:
    php
    phx
    phy
    rep #$30
    lda 11,s
    and #15
    xba
    asl a
    asl a
    asl a
    sta.b tcc__r0
    lda 9,s
    and #2047
    ora.b tcc__r0
    sta.b tcc__r0
    lda.b tcc__r0
    lsr a
    lsr a
    lsr a
    lsr a
    sta.b tcc__r1
    lda.b tcc__r0
    xba
    and #$00ff
    eor.b tcc__r1
    eor.b tcc__r0
    and #4095
    sta.b tcc__r9
    tax
    lda.l native_big_hint,x
    and #255
    beq native_bp_search
    dec a
    asl a
    tax
    lda.l native_big_keys,x
    cmp.b tcc__r0
    bne +
    brl native_bp_done
+
native_bp_search:
    ldx #0
native_bp_scan:
    lda.l native_big_keys,x
    cmp.b tcc__r0
    bne +
    brl native_bp_done
+
    inx
    inx
    cpx #48
    bcc native_bp_scan
    lda.b tcc__r0
    asl a
    tax
    lda.l spr_big_index,x
    sta.b tcc__r4
    and #$7fff
    bne +
    brl native_bp_done
+
    lda.b tcc__r0
    sta.l native_sprite_key
    jsl native_big_victim
    rep #$30
    lda.b tcc__r0
    cmp #$ffff
    bne +
    brl native_bp_done
+
    sta.l native_sprite_bslot
    sta.b tcc__r5
    asl a
    tax
    lda.l native_sprite_key
    sta.l native_big_keys,x
    lda.b tcc__r5
    and #$1c
    asl a
    asl a
    asl a
    asl a
    clc
    adc #128
    sta.b tcc__r1
    lda.b tcc__r5
    and #3
    asl a
    asl a
    clc
    adc.b tcc__r1
    sta.b tcc__r1
    lda.b tcc__r4
    and #$8000
    xba
    asl a
    asl a
    ora.b tcc__r1
    ora #$3000
    sta.b tcc__r2
    lda.b tcc__r5
    asl a
    tax
    lda.b tcc__r2
    sta.l native_big_attributes,x
    lda.l native_small_uploads
    clc
    adc #4
    sta.l native_small_uploads
    lda.b tcc__r4
    and #$7fff
    sec
    sbc #1
    sta.b tcc__r2
    and #$007f
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.b tcc__r3
    lda.b tcc__r2
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    sta.b tcc__r4
    lda #spr_big
    clc
    adc.b tcc__r3
    sta.l native_sprite_src
    lda #:spr_big
    adc.b tcc__r4
    sta.l native_sprite_src+2
    lda.b tcc__r1
    sta.l native_sprite_t
    lda.l native_sprite_src
    sta.b tcc__r1
    lda.l native_sprite_src+2
    sta.b tcc__r2
    lda.l native_sprite_t
    asl a
    asl a
    asl a
    asl a
    clc
    adc #$6000
    sta.b tcc__r3
    jsr native_bp_copy128
    lda.l native_sprite_src
    clc
    adc #128
    sta.b tcc__r1
    lda.l native_sprite_src+2
    sta.b tcc__r2
    lda.l native_sprite_t
    asl a
    asl a
    asl a
    asl a
    clc
    adc #($6000+256)
    sta.b tcc__r3
    jsr native_bp_copy128
    lda.l native_sprite_src
    clc
    adc #256
    sta.b tcc__r1
    lda.l native_sprite_src+2
    sta.b tcc__r2
    lda.l native_sprite_t
    asl a
    asl a
    asl a
    asl a
    clc
    adc #($6000+512)
    sta.b tcc__r3
    jsr native_bp_copy128
    lda.l native_sprite_src
    clc
    adc #384
    sta.b tcc__r1
    lda.l native_sprite_src+2
    sta.b tcc__r2
    lda.l native_sprite_t
    asl a
    asl a
    asl a
    asl a
    clc
    adc #($6000+768)
    sta.b tcc__r3
    jsr native_bp_copy128
    ldx.b tcc__r9
    lda.l native_sprite_bslot
    inc a
    sep #$20
    sta.l native_big_hint,x
    rep #$20
    ldx.b tcc__r9
    lda.l native_sprite_bslot
    asl a
    tax
    lda.l native_spr_stamp
    sta.l native_big_used,x
native_bp_done:
    ply
    plx
    plp
    rtl
native_bp_copy128:
    lda #128
    pha
    lda.b tcc__r3
    pha
    lda.b tcc__r2
    pha
    lda.b tcc__r1
    pha
    jsl native_copy
    rep #$30
    tsa
    clc
    adc #8
    tas
    rts
.ENDS

.BASE $C0
.SECTION "native_pj_alloc" SUPERFREE
; Allocate and clear one boss projectile slot for the C pool helpers.
native_pj_alloc_fast:
    php
    phx
    phy
    rep #$30
    lda 9,s
    sta.b tcc__r3
    ldx #0
native_pja_scan:
    lda.l native_pj,x
    and #255
    beq native_pja_found
    txa
    clc
    adc #32
    tax
    cmp #1280
    bcc native_pja_scan
    lda #0
    sta.b tcc__r0
    sta.b tcc__r0h
    sep #$20
    lda #$ff
    sta.l native_pj_new
    rep #$20
    ply
    plx
    plp
    rtl
native_pja_found:
    stx.b tcc__r10
    lda #0
    sta.l native_pj+0,x
    sta.l native_pj+2,x
    sta.l native_pj+4,x
    sta.l native_pj+6,x
    sta.l native_pj+8,x
    sta.l native_pj+10,x
    sta.l native_pj+12,x
    sta.l native_pj+14,x
    sta.l native_pj+16,x
    sta.l native_pj+18,x
    sta.l native_pj+20,x
    sta.l native_pj+22,x
    sta.l native_pj+24,x
    sta.l native_pj+26,x
    sta.l native_pj+28,x
    sta.l native_pj+30,x
    sep #$20
    lda.b tcc__r3
    sta.l native_pj+0,x
    lda #$ff
    sta.l native_pj+1,x
    sta.l native_pj+28,x
    txa
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    sta.l native_pj_new
    rep #$20
    lda.l native_pj_live
    inc a
    sta.l native_pj_live
    ldx.b tcc__r10
    lda #native_pj
    clc
    adc.b tcc__r10
    sta.b tcc__r0
    lda #:native_pj
    sta.b tcc__r0h
    ply
    plx
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_pj_bullet_fast" SUPERFREE
; Fast final-boss burst bullet allocation (bank != 0xFF); the C wrapper keeps
; enemy-bullet spawning and the capped path in native_pj_bullet_slow.
native_pj_bullet_fast:
    php
    phx
    phy
    rep #$30
    ldx #0
native_pjb_scan:
    lda.l native_pj,x
    and #255
    beq native_pjb_found
    txa
    clc
    adc #32
    tax
    cmp #1280
    bcc native_pjb_scan
    sep #$20
    lda #$ff
    sta.l native_pj_new
    rep #$20
    lda #0
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
native_pjb_found:
    stx.b tcc__r10
    lda #0
    sta.l native_pj+0,x
    sta.l native_pj+2,x
    sta.l native_pj+4,x
    sta.l native_pj+6,x
    sta.l native_pj+8,x
    sta.l native_pj+10,x
    sta.l native_pj+12,x
    sta.l native_pj+14,x
    sta.l native_pj+16,x
    sta.l native_pj+18,x
    sta.l native_pj+20,x
    sta.l native_pj+22,x
    sta.l native_pj+24,x
    sta.l native_pj+26,x
    sta.l native_pj+28,x
    sta.l native_pj+30,x
    lda 9,s
    sta.l native_pj+2,x
    lda 11,s
    sta.l native_pj+4,x
    lda #$0126
    sta.l native_pj+20,x
    sep #$20
    lda #3
    sta.l native_pj+0,x
    lda 15,s
    sta.l native_pj+1,x
    lda 13,s
    and #31
    sta.l native_pj+24,x
    lda #8
    sta.l native_pj+22,x
    lda #1
    sta.l native_pj+12,x
    lda #12
    sta.l native_pj+26,x
    sta.l native_pj+27,x
    lda #$ff
    sta.l native_pj+28,x
    ldx.b tcc__r10
    txa
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    sta.l native_pj_new
    rep #$20
    lda.l native_pj_live
    inc a
    sta.l native_pj_live
    lda #1
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_zone_scan" SUPERFREE
; Return the zone containing cell (x,y), or $ffff when outside every zone.
native_bg_find_zone:
    php
    phx
    phy
    rep #$30
    lda 9,s
    sta.b tcc__r4
    lda 11,s
    sta.b tcc__r5
    lda 13,s
    sta.b tcc__r3
    cmp #24
    bcs native_fz_scan
    ; Fast path: current zone still contains the cell.
    asl a
    asl a
    sta.b tcc__r0
    lda.b tcc__r3
    asl a
    asl a
    asl a
    asl a
    asl a
    sec
    sbc.b tcc__r0
    clc
    adc #zones
    sta.b tcc__r1
    lda #:zones
    sta.b tcc__r1h
    ldy #0
    lda [tcc__r1],y
    sta.b tcc__r0
    lda.b tcc__r4
    cmp.b tcc__r0
    bcc native_fz_scan
    ldy #2
    lda [tcc__r1],y
    sta.b tcc__r0
    lda.b tcc__r5
    cmp.b tcc__r0
    bcc native_fz_scan
    ldy #0
    lda [tcc__r1],y
    sta.b tcc__r0
    ldy #4
    lda [tcc__r1],y
    clc
    adc.b tcc__r0
    sta.b tcc__r0
    lda.b tcc__r4
    cmp.b tcc__r0
    bcs native_fz_scan
    ldy #6
    lda [tcc__r1],y
    ldy #2
    clc
    adc [tcc__r1],y
    sta.b tcc__r0
    lda.b tcc__r5
    cmp.b tcc__r0
    bcs native_fz_scan
    lda.b tcc__r3
    bra native_fz_done
native_fz_scan:
    lda #zones
    sta.b tcc__r1
    lda #:zones
    sta.b tcc__r1h
    lda #0
    sta.b tcc__r3
native_fz_loop:
    ldy #0
    lda [tcc__r1],y
    sta.b tcc__r0
    lda.b tcc__r4
    cmp.b tcc__r0
    bcc native_fz_next
    ldy #2
    lda [tcc__r1],y
    sta.b tcc__r0
    lda.b tcc__r5
    cmp.b tcc__r0
    bcc native_fz_next
    lda.b tcc__r0
    ldy #6
    lda [tcc__r1],y
    clc
    adc.b tcc__r0
    sta.b tcc__r0
    lda.b tcc__r5
    cmp.b tcc__r0
    bcs native_fz_next
    ldy #0
    lda [tcc__r1],y
    sta.b tcc__r0
    ldy #4
    lda [tcc__r1],y
    clc
    adc.b tcc__r0
    sta.b tcc__r0
    lda.b tcc__r4
    cmp.b tcc__r0
    bcs native_fz_next
    lda.b tcc__r3
    bra native_fz_done
native_fz_next:
    lda.b tcc__r1
    clc
    adc #28
    sta.b tcc__r1
    inc.b tcc__r3
    lda.b tcc__r3
    cmp #24
    bcc native_fz_loop
    lda #$ffff
native_fz_done:
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_palette_fast" SUPERFREE
; Fast pal_load: update pal_source/pal_shown and expanded CGRAM copies.
; Args: index(u16), bank(u16), addr(u16), count(u16). Returns 1 in r0 if
; handled, 0 for the C fallback (invalid range or unusual colour mode).
native_pal_load:
    php
    phx
    phy
    rep #$30
    lda 9,s
    cmp #64
    bcc +
    brl native_pal_fail
+
    lda 15,s
    bne +
    brl native_pal_success
+

    clc
    adc 9,s
    cmp #65
    bcc +
    brl native_pal_fail
+
    sep #$20
    lda.l color_mode
    cmp #1
    beq +
    brl native_pal_fail8
+
    rep #$20
    lda 13,s
    sta.b tcc__r1
    lda 11,s
    and #$00ff
    sta.b tcc__r1h
    lda 9,s
    asl a
    sta.b tcc__r3          ; byte offset for index
    lda 15,s
    sta.b tcc__r4          ; count
    ldy #0                 ; cols already points at element 0
native_pal_loop:
    lda [tcc__r1],y        ; c
    sta.b tcc__r0
    ldx.b tcc__r3
    lda.b tcc__r0
    sta.l pal_source,x
    ; k = ((c>>1)&7) | ((c>>5)&7)<<3 | ((c>>9)&7)<<6
    lsr a
    and #7
    sta.b tcc__r2
    lda.b tcc__r0
    lsr a
    lsr a
    and #$38
    ora.b tcc__r2
    sta.b tcc__r2
    lda.b tcc__r0
    lsr a
    lsr a
    lsr a
    and #$01c0
    ora.b tcc__r2
    sta.b tcc__r2
    asl a
    tax
    lda.l vivid_lut,x     ; vivid value (c stored first if needed below? compute both)
    sta.b tcc__r5          ; chosen shown later? compute conditional
    ; if mode always 1 here, shown = vivid_lut[k]
    ldx.b tcc__r3
    lda.b tcc__r5
    sta.l pal_shown,x
    ; Convert shown word to SNES BGR555.
    lda.b tcc__r5
    and #$000e
    asl a
    sta.b tcc__r2
    lda.b tcc__r5
    and #$000c
    lsr a
    lsr a
    ora.b tcc__r2
    sta.b tcc__r2
    lda.b tcc__r5
    and #$00e0
    asl a
    asl a
    ora.b tcc__r2
    sta.b tcc__r2
    lda.b tcc__r5
    and #$00c0
    lsr a
    ora.b tcc__r2
    sta.b tcc__r2
    lda.b tcc__r5
    and #$0e00
    asl a
    asl a
    asl a
    ora.b tcc__r2
    sta.b tcc__r2
    lda.b tcc__r5
    and #$0c00
    ora.b tcc__r2
    sta.b tcc__r5          ; snes colour
    ldx.b tcc__r3
    lda.b tcc__r5
    sta.l palram,x
    ; k = index+i = byte offset /2
    lda.b tcc__r3
    lsr a
    cmp #32
    bcs native_pal_hi
    lda.b tcc__r5
    sta.l palram+128,x
    bra native_pal_next
native_pal_hi:
    cmp #64
    bcs native_pal_next
    lda.b tcc__r5
    sta.l palram+192,x
native_pal_next:
    iny
    iny
    lda.b tcc__r3
    inc a
    inc a
    sta.b tcc__r3
    lda.b tcc__r4
    dec a
    sta.b tcc__r4
    beq +
    brl native_pal_loop
+
    ; Star palette mirrors from native_palette().
    lda.l palram+130
    sta.l palram+10
    lda.l palram+132
    sta.l palram+12
    lda.l palram+162
    sta.l palram+14
    lda.l palram+130
    sta.l palram+18
    lda.l palram+134
    sta.l palram+20
    lda.l palram+164
    sta.l palram+22
    lda.l palram+132
    sta.l palram+26
    lda.l palram+162
    sta.l palram+28
    lda.l palram+164
    sta.l palram+30
    lda.l palram+138
    sta.l palram+42
    lda.l palram+140
    sta.l palram+44
    sep #$20
    lda #1
    sta.l paldirty
    rep #$20
native_pal_success:
    lda #1
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
native_pal_fail8:
    rep #$20
native_pal_fail:
    lda #0
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_sprite_fast" SUPERFREE
; spr_32(code:u16, colour:u8, x:s16, y:s16, flags:u8).
; Only verified cache hits take this path; misses retain the C loader.
spr_32:
    php
    phb
    phx
    phy
    rep #$30
    lda 13,s
    beq native_sprite_reject
    cmp #288
    bcs native_sprite_reject
    lda 15,s
    clc
    adc #31
    cmp #255
    bcc native_sprite_visible
native_sprite_reject:
    ply
    plx
    plb
    plp
    rtl
native_sprite_visible:
    lda.l native_spr_count
    cmp #128
    bcc +
    brl native_sprite_fallback
+   lda 12,s
    and #15
    xba
    asl a
    asl a
    asl a
    sta.b tcc__r0
    lda 10,s
    and #2047
    tax
    ora.b tcc__r0
    sta.b tcc__r0
    lda.b tcc__r0
    lsr a
    lsr a
    lsr a
    lsr a
    sta.b tcc__r1
    lda.b tcc__r0
    xba
    and #$00ff
    eor.b tcc__r1
    eor.b tcc__r0
    and #4095
    tax
    lda.l native_big_hint,x
    and #255
    beq native_sprite_big_search
    dec a
    asl a
    tax
    lda.l native_big_keys,x
    cmp.b tcc__r0
    beq native_sprite_big_hit
native_sprite_big_search:
    ldx #0
native_sprite_big_scan:
    lda.l native_big_keys,x
    cmp.b tcc__r0
    beq native_sprite_big_hit
    inx
    inx
    cpx #48
    bcc native_sprite_big_scan
    brl native_sprite_big_miss
native_sprite_big_hit:
    stx.b tcc__r5
    lda.b tcc__r0
    lsr a
    lsr a
    lsr a
    lsr a
    sta.b tcc__r1
    lda.b tcc__r0
    xba
    and #$00ff
    eor.b tcc__r1
    eor.b tcc__r0
    and #4095
    tax
    lda.b tcc__r5
    lsr a
    inc a
    sep #$20
    sta.l native_big_hint,x
    rep #$20
    ldx.b tcc__r5
    lda.l native_spr_stamp
    sta.l native_big_used,x
    lda.l native_big_attributes,x
    sta.b tcc__r3
    lda 17,s
    and #3
    asl a
    tax
    lda.l native_sprite_flips,x
    ora.b tcc__r3
    sta.b tcc__r3
    lda 13,s
    sec
    sbc #32
    sta.b tcc__r1
    lda 15,s
    sta.b tcc__r2
    lda.l native_spr_count
    asl a
    asl a
    sta.b tcc__r4
    lda.l native_spr_count
    inc a
    sta.l native_spr_count
    lda #2
    sta.b tcc__r5
    brl native_sprite_emit
native_sprite_return:
    ply
    plx
    plb
    plp
    rtl
native_sprite_fallback:
    ply
    plx
    plb
    plp
    jml spr_32_slow
native_sprite_big_miss:
    lda.b tcc__r0
    asl a
    tax
    lda.l spr_big_index,x
    sta.b tcc__r4
    and #$7fff
    bne +
    brl native_sprite_fallback
+
    lda.b tcc__r0
    sta.l native_sprite_key
    jsl native_big_victim
    rep #$30
    lda.b tcc__r0
    sta.b tcc__r5
    cmp #$ffff
    bne +
    brl native_sprite_fallback
+
    sta.l native_sprite_bslot
    lda.b tcc__r5
    asl a
    tax
    lda.l native_sprite_key
    sta.l native_big_keys,x
    lda.b tcc__r5
    and #$1c
    asl a
    asl a
    asl a
    asl a
    clc
    adc #128
    sta.b tcc__r1
    lda.b tcc__r5
    and #3
    asl a
    asl a
    clc
    adc.b tcc__r1
    sta.b tcc__r1
    lda.b tcc__r4
    and #$8000
    xba
    asl a
    asl a
    ora.b tcc__r1
    ora #$3000
    sta.b tcc__r2
    lda.b tcc__r5
    asl a
    tax
    lda.b tcc__r2
    sta.l native_big_attributes,x
    lda.l native_small_uploads
    clc
    adc #4
    sta.l native_small_uploads
    lda.b tcc__r4
    and #$7fff
    sec
    sbc #1
    sta.b tcc__r2
    and #$007f
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.b tcc__r3
    lda.b tcc__r2
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    sta.b tcc__r4
    lda #spr_big
    clc
    adc.b tcc__r3
    sta.l native_sprite_src
    lda #:spr_big
    adc.b tcc__r4
    sta.l native_sprite_src+2
    lda.b tcc__r1
    sta.l native_sprite_t
    ; four 128-byte chunks
    lda.l native_sprite_src
    sta.b tcc__r1
    lda.l native_sprite_src+2
    sta.b tcc__r2
    lda.l native_sprite_t
    asl a
    asl a
    asl a
    asl a
    clc
    adc #$6000
    sta.b tcc__r3
    jsr native_sprite_copy128
    lda.l native_sprite_src
    clc
    adc #128
    sta.b tcc__r1
    lda.l native_sprite_src+2
    sta.b tcc__r2
    lda.l native_sprite_t
    asl a
    asl a
    asl a
    asl a
    clc
    adc #($6000+256)
    sta.b tcc__r3
    jsr native_sprite_copy128
    lda.l native_sprite_src
    clc
    adc #256
    sta.b tcc__r1
    lda.l native_sprite_src+2
    sta.b tcc__r2
    lda.l native_sprite_t
    asl a
    asl a
    asl a
    asl a
    clc
    adc #($6000+512)
    sta.b tcc__r3
    jsr native_sprite_copy128
    lda.l native_sprite_src
    clc
    adc #384
    sta.b tcc__r1
    lda.l native_sprite_src+2
    sta.b tcc__r2
    lda.l native_sprite_t
    asl a
    asl a
    asl a
    asl a
    clc
    adc #($6000+768)
    sta.b tcc__r3
    jsr native_sprite_copy128
    lda.l native_sprite_key
    sta.b tcc__r0
    lda.l native_sprite_bslot
    asl a
    tax
    brl native_sprite_big_hit

native_sprite_copy128:
    lda #128
    pha
    lda.b tcc__r3
    pha
    lda.b tcc__r2
    pha
    lda.b tcc__r1
    pha
    jsl native_copy
    rep #$30
    tsa
    clc
    adc #8
    tas
    rts

native_sprite_emit:
    ldx.b tcc__r4
    lda.b tcc__r1
    sep #$20
    sta.l oamMemory,x
    lda.b tcc__r2
    sta.l oamMemory+1,x
    rep #$20
    lda.b tcc__r3
    sta.l oamMemory+2,x
    lda.b tcc__r4
    and #12
    clc
    adc.b tcc__r5
    tax
    lda.b tcc__r1
    and #$100
    beq +
    inx
+   lda.l native_obj_mask,x
    and #255
    sta.b tcc__r0
    lda.b tcc__r4
    lsr a
    lsr a
    lsr a
    lsr a
    tax
    sep #$20
    lda.b tcc__r0
    ora.l oamMemory+512,x
    sta.l oamMemory+512,x
    rep #$30
    brl native_sprite_return

spr_16:
    php
    phb
    phx
    phy
    rep #$30
    lda 13,s
    cmp #17
    bcc native_small_reject
    cmp #288
    bcs native_small_reject
    lda 15,s
    clc
    adc #15
    cmp #239
    bcc native_small_visible
native_small_reject:
    ply
    plx
    plb
    plp
    rtl
native_small_visible:
    lda.l native_spr_count
    cmp #128
    bcs native_small_fallback
    lda 12,s
    and #15
    xba
    asl a
    asl a
    asl a
    sta.b tcc__r0
    lda 10,s
    and #2047
    ora.b tcc__r0
    sta.b tcc__r0
    tax
    lda.l native_sprite_hint,x
    and #255
    bne +
    jsr native_small_pattern
    cmp #$ffff
    bne +
    brl native_small_fallback
+
    dec a
    asl a
    tax
    lda.l native_spr_stamp
    sta.l native_small_used,x
    lda.l native_small_attributes,x
    sta.b tcc__r3
    lda 17,s
    and #3
    asl a
    tax
    lda.l native_sprite_flips,x
    ora.b tcc__r3
    sta.b tcc__r3
    lda 13,s
    sec
    sbc #32
    sta.b tcc__r1
    lda 15,s
    sta.b tcc__r2
    lda.l native_spr_count
    asl a
    asl a
    sta.b tcc__r4
    lda.l native_spr_count
    inc a
    sta.l native_spr_count
    stz.b tcc__r5
    brl native_sprite_emit
native_small_return:
    ply
    plx
    plb
    plp
    rtl
native_small_fallback:
    ply
    plx
    plb
    plp
    jml spr_16_slow
; Native small sprite pattern cache miss loader (bank-contained patterns).
; Input key in tcc__r0; returns slot+1 in A, or $ffff -> C fallback.
native_small_pattern:
    lda.b tcc__r0
    asl a
    tax
    lda.l spr_bank_index,x
    sta.b tcc__r4
    and #$7fff
    bne +
    brl native_sp_bail
+
    lda.l native_spr_stamp
    sta.b tcc__r3
    lda #0
    sta.b tcc__r1
    ldx #0
native_sp_scan:
    lda.l native_small_keys,x
    cmp #$ffff
    beq native_sp_empty
    lda.b tcc__r3
    sec
    sbc.l native_small_used,x
    bra native_sp_age
native_sp_empty:
    lda #$ffff
native_sp_age:
    cmp.b tcc__r1
    bcc native_sp_next
    beq native_sp_next
    sta.b tcc__r1
    stx.b tcc__r2
    cmp #$ffff
    beq native_sp_selected
native_sp_next:
    inx
    inx
    cpx #64
    bcc native_sp_scan
    lda.b tcc__r1
    bne +
    brl native_sp_bail
+
native_sp_selected:
    lda.b tcc__r2
    lsr a
    sta.b tcc__r5
    ; clear old hint
    ldx.b tcc__r2
    lda.l native_small_keys,x
    cmp #$ffff
    beq native_sp_no_old
    tax
    sep #$20
    lda #0
    sta.l native_sprite_hint,x
    rep #$20
native_sp_no_old:
    ; store key/used/hint/uploads
    ldx.b tcc__r2
    lda.b tcc__r0
    sta.l native_small_keys,x
    lda.b tcc__r3
    sta.l native_small_used,x
    lda.b tcc__r5
    inc a
    ldx.b tcc__r0
    sep #$20
    sta.l native_sprite_hint,x
    rep #$20
    lda.l native_small_uploads
    inc a
    sta.l native_small_uploads
    ; attributes = t | pal<<9 | $3000
    lda.b tcc__r5
    and #$18
    asl a
    asl a
    sta.b tcc__r1
    lda.b tcc__r5
    and #7
    asl a
    ora.b tcc__r1
    sta.b tcc__r1
    lda.b tcc__r4
    and #$8000
    xba
    asl a
    asl a
    ora.b tcc__r1
    ora #$3000
    sta.b tcc__r2
    lda.b tcc__r5
    asl a
    tax
    lda.b tcc__r2
    sta.l native_small_attributes,x
    ; t and slot+1 to workspace
    lda.b tcc__r1
    sta.l native_sprite_t
    lda.b tcc__r5
    inc a
    sta.l native_sprite_slot
    ; source = spr_bank + (idx&0x7fff -1)*128
    lda.b tcc__r4
    and #$7fff
    sec
    sbc #1
    sta.b tcc__r1
    and #$01ff
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.b tcc__r3
    lda.b tcc__r1
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    sta.b tcc__r4
    lda #spr_bank
    clc
    adc.b tcc__r3
    sta.l native_sprite_src
    lda #:spr_bank
    adc.b tcc__r4
    sta.l native_sprite_src+2
    ; copy 4 x 32 bytes in MD cell order
    lda.l native_sprite_src
    sta.b tcc__r1
    lda.l native_sprite_src+2
    sta.b tcc__r2
    lda.l native_sprite_t
    asl a
    asl a
    asl a
    asl a
    clc
    adc #$6000
    sta.b tcc__r3
    jsr native_sprite_copy32
    lda.l native_sprite_src
    clc
    adc #64
    sta.b tcc__r1
    lda.l native_sprite_src+2
    sta.b tcc__r2
    lda.l native_sprite_t
    asl a
    asl a
    asl a
    asl a
    clc
    adc #($6000+16)
    sta.b tcc__r3
    jsr native_sprite_copy32
    lda.l native_sprite_src
    clc
    adc #32
    sta.b tcc__r1
    lda.l native_sprite_src+2
    sta.b tcc__r2
    lda.l native_sprite_t
    asl a
    asl a
    asl a
    asl a
    clc
    adc #($6000+256)
    sta.b tcc__r3
    jsr native_sprite_copy32
    lda.l native_sprite_src
    clc
    adc #96
    sta.b tcc__r1
    lda.l native_sprite_src+2
    sta.b tcc__r2
    lda.l native_sprite_t
    asl a
    asl a
    asl a
    asl a
    clc
    adc #($6000+272)
    sta.b tcc__r3
    jsr native_sprite_copy32
    lda.l native_sprite_slot
    rts
native_small_prefetch_key:
    php
    phx
    phy
    jsr native_small_pattern
    ply
    plx
    plp
    rtl
native_sp_bail:
    lda #$ffff
    rts
; r1=src low, r2=src bank, r3=dest word; queues 32 bytes.
native_sprite_copy32:
    lda #32
    pha
    lda.b tcc__r3
    pha
    lda.b tcc__r2
    pha
    lda.b tcc__r1
    pha
    jsl native_copy
    rep #$30
    tsa
    clc
    adc #8
    tas
    rts

native_sprite_flips:
    .dw 0,$4000,$8000,$c000
native_colour_key:
    .dw $0000,$0800,$1000,$1800,$2000,$2800,$3000,$3800
    .dw $4000,$4800,$5000,$5800,$6000,$6800,$7000,$7800
.ENDS

.BASE $C0
.SECTION "native_enemy_tick" SUPERFREE
; Visit slots in their original order, including newly spawned later slots.
; Keep the far bank and big flag on the stack across arbitrary AI callbacks.
native_enemy_pool:
    php
    phb
    phx
    phy
    rep #$30
    lda 10,s
    tax
    lda 14,s
    tay
    beq native_enemy_pool_empty
    sep #$20
    lda 12,s
    pha
    plb
    rep #$20
    lda 12,s
    pha
    lda 18,s
    and #255
    pha
native_enemy_pool_loop:
    lda.w 0,x
    and #255
    beq native_enemy_pool_next
    phx
    phy
    sep #$20
    lda 5,s
    pha
    rep #$20
    lda 8,s
    pha
    txa
    pha
    jsl native_enemy_update
    rep #$30
    tsc
    clc
    adc #5
    tcs
    ply
    plx
native_enemy_pool_next:
    txa
    clc
    adc #40
    tax
    dey
    bne native_enemy_pool_loop
    pla
    pla
native_enemy_pool_empty:
    ply
    plx
    plb
    plp
    rtl
; Common enemy tick. Script changes and blocked terrain retain the C path.
; r2/r3 preserve the original position; leaf movement/terrain preserve r2..r5.
native_enemy_update:
    php
    phb
    phx
    phy
    rep #$30
    sep #$20
    lda #$7e
    pha
    plb
    rep #$20
    pea 0
    lda 12,s
    sta.b tcc__r4
    lda 14,s
    sta.b tcc__r4h
    ldx.b tcc__r4
    lda.w $0002,x
    and #255
    sta.b tcc__r5
    and #$40
    beq +
    brl native_update_fallback_early
+
    lda.w $000a,x
    and #255
    cmp #1
    beq native_update_show_entry
    brl native_update_common
native_update_show_entry:
    lda.w $000a,x
    sta.b tcc__r2h
    lda.w $000c,x
    sta.b tcc__r3h
    lda.w $000e,x
    sta.b tcc__r5h
    pha
    pei (tcc__r4h)
    pei (tcc__r4)
    jsl native_enemy_show
    tsc
    clc
    adc #6
    tcs
    lda.b tcc__r0
    bne native_update_show_ok
    lda 12,s
    sta.b tcc__r4
    lda 14,s
    sta.b tcc__r4h
    jsl native_enemy_control
    lda.b tcc__r0
    bne +
    brl native_update_fallback_early
+
    cmp #2
    beq native_update_control_continue
    brl native_update_return
native_update_control_continue:
    lda #1
    sta 1,s
    lda 12,s
    sta.b tcc__r4
    lda 14,s
    sta.b tcc__r4h
    ldx.b tcc__r4
    lda.w $0002,x
    and #255
    sta.b tcc__r5
    brl native_update_common
native_update_show_ok:
    lda #1
    sta 1,s
    lda 12,s
    sta.b tcc__r4
    lda 14,s
    sta.b tcc__r4h
    ldx.b tcc__r4
    lda.w $0002,x
    and #255
    sta.b tcc__r5
    brl native_update_common
native_update_fallback_early:
    pla
    ply
    plx
    plb
    plp
    jml native_enemy_update_slow
native_update_common:
    ldx.b tcc__r4
    lda.w $0004,x
    sta.b tcc__r2
    lda.w $0006,x
    sta.b tcc__r3
    lda.b tcc__r5
    and #$20
    beq native_update_timer
    lda.l en_scroll_dx
    and #255
    cmp #128
    bcc +
    ora #$ff00
+   sta.b tcc__r0
    lda.b tcc__r2
    sec
    sbc.b tcc__r0
    ldx.b tcc__r4
    sta.w $0004,x
    lda.l en_scroll_dy
    and #255
    cmp #128
    bcc +
    ora #$ff00
+   sta.b tcc__r0
    lda.b tcc__r3
    sec
    sbc.b tcc__r0
    ldx.b tcc__r4
    sta.w $0006,x
native_update_timer:
    lda 1,s
    bne native_update_move_loaded
    ldx.b tcc__r4
    sep #$20
    lda.w $000a,x
    dec a
    sta.w $000a,x
    rep #$20
native_update_move_loaded:
    lda 16,s
    and #255
    jsl native_enemy_move_fast
    lda.b tcc__r0
    bne +
    brl native_update_return
+
    lda 16,s
    and #255
    beq native_update_terrain
    ldx.b tcc__r4
    lda.w $0004,x
    clc
    adc #112
    sta.w $0024,x
    lda.w $0006,x
    clc
    adc #16
    sep #$20
    sta.w $0021,x
    rep #$20
native_update_terrain:
    lda.b tcc__r5
    and #4
    bne native_update_collide
    lda 16,s
    and #255
    jsl native_enemy_terrain_fast
    lda.b tcc__r0
    beq native_update_collide
    ldx.b tcc__r4
    lda.b tcc__r2
    sta.w $0004,x
    lda.b tcc__r3
    sta.w $0006,x
    lda 1,s
    beq native_update_undo_timer
    lda.b tcc__r2h
    sta.w $000a,x
    lda.b tcc__r3h
    sta.w $000c,x
    lda.b tcc__r5h
    sta.w $000e,x
    brl native_update_fallback_early
native_update_undo_timer:
    sep #$20
    lda.w $000a,x
    inc a
    sta.w $000a,x
    rep #$20
    brl native_update_fallback_early
native_update_collide:
    lda 16,s
    and #255
    sta.b tcc__r0
    lda.l frame
    and #1
    cmp.b tcc__r0
    beq native_update_collide_go
    cmp #0
    beq native_update_return
    lda.l combined
    and #255
    beq native_update_return
native_update_collide_go:
    pla
    ply
    plx
    plb
    plp
    jml native_enemy_collide
native_update_return:
    pla
    ply
    plx
    plb
    plp
    rtl

native_enemy_terrain:
    php
    phb
    phx
    phy
    rep #$30
    lda 10,s
    sta.b tcc__r1
    lda 12,s
    sta.b tcc__r1h
    lda 14,s
    and #255
    xba
    ora.b tcc__r1h
    sta.b tcc__r1h
    jsr native_enemy_terrain_body
    ply
    plx
    plb
    plp
    rtl
native_enemy_terrain_fast:
    and #255
    xba
    ora.b tcc__r4h
    sta.b tcc__r1h
    lda.b tcc__r4
    sta.b tcc__r1
    jsr native_enemy_terrain_body
    rtl
native_enemy_terrain_body:
    lda.b tcc__r1h
    and #$ff00
    beq native_terrain_small
    lda #112
    bra native_terrain_x
native_terrain_small:
    lda #120
native_terrain_x:
    ldy #4
    clc
    adc [tcc__r1],y
    clc
    adc.l level+4
    and #$fff
    sta.b tcc__r0
    lda.b tcc__r1h
    and #$ff00
    beq +
    lda #32
    bra ++
+   lda #24
++  ldy #6
    clc
    adc [tcc__r1],y
    and #255
    clc
    adc.l level+6
    and #$ff0
    asl a
    sta.b tcc__r0h
    lda.b tcc__r0
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    clc
    adc.b tcc__r0h
    tax
    lda.l terrain,x
    and #255
    sta.b tcc__r0h
    lda.b tcc__r0
    lsr a
    lsr a
    lsr a
    lsr a
    and #7
    tax
    lda.l native_terrain_bits,x
    and #255
    and.b tcc__r0h
    beq +
    lda #1
+   sta.b tcc__r0
    rts
native_terrain_bits:
    .db $80,$40,$20,$10,8,4,2,1
.ENDS

.BASE $C0
.SECTION "native_collide_fast" SUPERFREE
; Skip the general projectile-collision frame when there are no flying
; player shots (or the object is shotproof). Contact actions remain shared C.
native_enemy_collide:
    php
    phb
    phx
    phy
    rep #$30
    lda 10,s
    sta.b tcc__r1
    lda 12,s
    sta.b tcc__r1h
    lda.l frame
    and #1
    sta.b tcc__r0
    lda 14,s
    and #255
    cmp.b tcc__r0
    beq native_collide_due
    cmp #0
    bne +
    brl native_collide_return
+   lda.l combined
    and #255
    bne native_collide_due
    brl native_collide_return
native_collide_due:
    ldy #4
    lda [tcc__r1],y
    clc
    adc #96
    lsr a
    ldy #29
    sep #$20
    sta [tcc__r1],y
    rep #$20
    lda.l native_live_shots
    bne +
    brl native_collide_contact
+   ldy #2
    lda [tcc__r1],y
    and #1
    beq +
    brl native_collide_contact
+   ; Native shot loop over the LiveShot array (same order and mutations as C).
    lda 14,s
    and #255
    beq +
    lda #16
    bra ++
+   lda #8
++  sta.b tcc__r0
    ldy #4
    lda [tcc__r1],y
    clc
    adc.b tcc__r0
    sta.b tcc__r2
    ldy #6
    lda [tcc__r1],y
    clc
    adc.b tcc__r0
    sta.b tcc__r3
    ldy #18
    sep #$20
    lda [tcc__r1],y
    sta.b tcc__r4
    rep #$20
    lda.b tcc__r4
    and #255
    sta.b tcc__r4
    ldy #19
    sep #$20
    lda [tcc__r1],y
    asl a
    sta.b tcc__r5
    rep #$20
    lda.b tcc__r5
    and #255
    sta.b tcc__r5
    ; Whole-object reject: a shot hits only when |Y-cy| < hh+h and |X-cx| < hw+2w,
    ; so nothing can hit when Y±h or X±2w lies outside the box around every
    ; live shot (native_collect_shots). Signed compares, overflow-corrected.
    lda.b tcc__r3
    clc
    adc.b tcc__r4
    sec
    sbc.l native_shots_y0
    bvc +
    eor #$8000
+   bmi native_collide_noshot
    beq native_collide_noshot
    lda.b tcc__r3
    sec
    sbc.b tcc__r4
    sec
    sbc.l native_shots_y1
    bvc +
    eor #$8000
+   bpl native_collide_noshot
    lda.b tcc__r2
    clc
    adc.b tcc__r5
    sec
    sbc.l native_shots_x0
    bvc +
    eor #$8000
+   bmi native_collide_noshot
    beq native_collide_noshot
    lda.b tcc__r2
    sec
    sbc.b tcc__r5
    sec
    sbc.l native_shots_x1
    bvc +
    eor #$8000
+   bmi native_collide_shots_go
native_collide_noshot:
    brl native_collide_contact
native_collide_shots_go:
    lda.l native_live_shots
    sta.b tcc__r10
    ldx #0
native_collide_shots_loop:
    lda.l native_live_shots_arr+6,x
    sta.b tcc__r0
    lda.b tcc__r3
    sec
    sbc.b tcc__r0
    bpl +
    eor #$ffff
    inc a
+   sta.b tcc__r0
    lda.l native_live_shots_arr+10,x
    clc
    adc.b tcc__r4
    cmp.b tcc__r0
    bcc native_collide_shot_skip
    beq native_collide_shot_skip
    lda.l native_live_shots_arr+4,x
    sta.b tcc__r0
    lda.b tcc__r2
    sec
    sbc.b tcc__r0
    bpl +
    eor #$ffff
    inc a
+   sta.b tcc__r0
    lda.l native_live_shots_arr+8,x
    clc
    adc.b tcc__r5
    cmp.b tcc__r0
    bcc native_collide_shot_skip
    beq native_collide_shot_skip
    stx.b tcc__r9
    lda.l native_live_shots_arr,x
    tax
    sep #$20
    lda.l $7e0008,x
    cmp #1
    bne native_collide_shot_inactive
    lda.l $7e000e,x
    bne +
    lda #2
    sta.l $7e0008,x
    lda #16
    sta.l $7e000a,x
    lda #$1c
    sta.l $7e0010,x
    lda #0
    sta.l $7e0011,x
    lda #5
    sta.l $7e0012,x
+   ldy #16
    lda [tcc__r1],y
    dec a
    sta [tcc__r1],y
    beq native_collide_shot_kill
    rep #$20
    bra native_collide_shot_inactive
native_collide_shot_skip:
    bra native_collide_shot_advance
native_collide_shot_inactive:
    rep #$20
    ldx.b tcc__r9
native_collide_shot_advance:
    txa
    clc
    adc #12
    tax
    dec.b tcc__r10
    beq native_collide_contact
    brl native_collide_shots_loop
native_collide_shot_kill:
    rep #$20
    lda.l native_live_p2
    sta.b tcc__r0
    asl a
    sta.b tcc__r4
    asl a
    clc
    adc.b tcc__r4
    asl a
    sta.b tcc__r0
    lda.b tcc__r9
    cmp.b tcc__r0
    bcc +
    lda #1
    bra ++
+   lda #0
++  sta.b tcc__r0
    jsr native_collide_push_player
    lda 16,s
    pha
    lda 16,s
    pha
    jsl native_enemy_shot_kill
    pla
    pla
    pla
    pla
    bra native_collide_return
native_collide_contact:
    ldy #2
    lda [tcc__r1],y
    and #2
    beq +
    brl native_collide_return
+   sep #$20
    lda 14,s
    pha
    rep #$20
    lda 13,s
    pha
    lda 13,s
    pha
    jsl native_enemy_contact
    tsc
    clc
    adc #5
    tcs
    lda.b tcc__r0
    cmp #2
    bcc +
    brl native_collide_return
+   lda 14,s
    and #255
    bne native_collide_hostile
    ldy #17
    lda [tcc__r1],y
    and #255
    beq native_collide_hostile
    jsr native_collide_push_player
    lda 16,s
    pha
    lda 16,s
    pha
    jsl en_pickup
    bra native_collide_clean
native_collide_hostile:
    jsr native_collide_push_player
    jsl player_kill
    lda 16,s
    pha
    lda 16,s
    pha
    jsl en_kill_by
native_collide_clean:
    pla
    pla
    pla
    pla
native_collide_return:
    ply
    plx
    plb
    plp
    rtl
; Push a Player far pointer below this JSR's return address, then return
; with that pointer as the next C call's argument block.
native_collide_push_player:
    pla
    sta.b tcc__r5
    lda.b tcc__r0
    beq +
    lda.l native_player_layout
+   clc
    adc #players
    sta.b tcc__r4
    pea :players
    pei (tcc__r4)
    pei (tcc__r5)
    rts
    .dl native_enemy_collide_slow
.ENDS

.BASE $C0
.SECTION "native_input" SUPERFREE
; JOY_readJoypad (C reference: native_joy_read_slow in native.c): SNES pad bits
; to SGDK BUTTON_* bits through two tables.
JOY_readJoypad:
    php
    phx
    rep #$30
    lda 7,s
    and #1
    asl a
    tax
    lda.l pad_keys,x
    sta.b tcc__r1
    xba
    and #255
    asl a
    tax
    lda.l native_joy_hi,x
    sta.b tcc__r0
    lda.b tcc__r1
    lsr a
    lsr a
    lsr a
    and #30
    tax
    lda.l native_joy_lo,x
    ora.b tcc__r0
    sta.b tcc__r0
    plx
    plp
    rtl
    .dl native_joy_read_slow

; u8 native_input_map(u16 i, u16 r, u16 pressed) (C: native_input_map_slow)
; r0 = b, r1 = r, r2 = i, r3 = pressed, r4 = player offset, r5 = af, r9 = bit
native_input_map:
    php
    phx
    phy
    rep #$30
    lda 9,s
    and #1
    sta.b tcc__r2
    lda 13,s
    sta.b tcc__r3
    lda 11,s
    sta.b tcc__r1
    bne native_im_some
    ldx.b tcc__r2
    sep #$20
    lda #0
    sta.l pad_fire_held,x
    rep #$20
    txa
    asl a
    tax
    lda #0
    sta.l native_af_t,x
    stz.b tcc__r0
    brl native_im_ret
native_im_some:
    stz.b tcc__r4
    lda.b tcc__r2
    beq +
    lda #284
    sta.b tcc__r4
+   lda.b tcc__r1
    and #15
    tax
    lda.l native_im_dirs,x
    and #255
    sta.b tcc__r0
    lda.b tcc__r1
    and #128
    tsb.b tcc__r0
    ldy #0
native_im_act:
    tyx
    lda.l pad_cfg,x
    and #255
    cmp #6
    bcs native_im_def
    cmp #3
    bcc native_im_btn
    ldx.b tcc__r2
    lda.l pad_six,x
    and #255
    beq native_im_def
    tyx
    lda.l pad_cfg,x
    and #255
    bra native_im_btn
native_im_def:
    tya
native_im_btn:
    asl a
    tax
    lda.l native_im_pb,x
    and.b tcc__r1
    beq native_im_act_next
    tyx
    lda.l native_im_act_in,x
    and #255
    tsb.b tcc__r0
native_im_act_next:
    iny
    cpy #3
    bcc native_im_act
    ldx.b tcc__r2
    lda.l pad_six,x
    and #255
    beq native_im_fire
    ldy #0
native_im_xyz:
    tyx
    lda.l pad_cfg+3,x
    and #255
    cmp #8                      ; XB_LOCK
    bne native_im_req
    tya
    asl a
    tax
    lda.l native_im_xyz_bits,x
    and.b tcc__r1
    beq native_im_xyz_next
    ldx.b tcc__r4
    lda.l players+12,x          ; facing_left
    and #255
    beq +
    lda #$10
    bra ++
+   lda #$20
++  tsb.b tcc__r0
    bra native_im_xyz_next
native_im_req:
    cmp #0
    beq native_im_xyz_next
    cmp #9                      ; XB_COUNT
    bcs native_im_xyz_next
    sta.b tcc__r5
    tya
    asl a
    tax
    lda.l native_im_xyz_bits,x
    and.b tcc__r3
    beq native_im_xyz_next
    ldx.b tcc__r2
    lda.b tcc__r5
    sep #$20
    sta.l pad_weapon_req,x
    rep #$20
native_im_xyz_next:
    iny
    cpy #3
    bcc native_im_xyz
native_im_fire:
    ldx.b tcc__r2
    lda.b tcc__r0
    and #$30
    sep #$20
    sta.l pad_fire_held,x
    rep #$20
    ; af = in_play && state == PL_ALIVE && weapon != WPN_AUTO && (!combined || combined == i + 1)
    stz.b tcc__r5
    ldx.b tcc__r4
    lda.l players+234,x
    and #255
    beq native_im_af_done
    lda.l players,x
    cmp #1
    bne native_im_af_done
    lda.l players+15,x
    and #255
    cmp #5
    beq native_im_af_done
    lda.l combined
    and #255
    beq +
    dec a
    cmp.b tcc__r2
    bne native_im_af_done
+   inc.b tcc__r5
native_im_af_done:
    ldy #0
native_im_af:
    lda #$10
    cpy #0
    beq +
    lda #$20
+   sta.b tcc__r9
    lda.b tcc__r2
    asl a
    sta.b tcc__r10
    tya
    clc
    adc.b tcc__r10
    tax
    lda.b tcc__r0
    and.b tcc__r9
    bne +
    sep #$20
    lda #0
    sta.l native_af_t,x
    rep #$20
    bra native_im_af_next
+   lda.b tcc__r5
    beq native_im_af_next
    phx
    tyx
    lda.l pad_cfg+6,x
    plx
    and #255
    beq native_im_af_next
    lda.l native_af_t,x
    sta.b tcc__r10
    inc a
    sep #$20
    sta.l native_af_t,x
    rep #$20
    lda.b tcc__r10
    and #2
    beq native_im_af_next
    lda.b tcc__r9
    trb.b tcc__r0
native_im_af_next:
    iny
    cpy #2
    bcc native_im_af
native_im_ret:
    lda.b tcc__r0
    and #255
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
    .dl native_input_map_slow
native_im_dirs:
    .db 0,8,4,12,2,10,6,14,1,9,5,13,3,11,7,15
native_im_pb:
    .dw 16,32,64,256,512,1024
native_im_act_in:
    .db $10,$20,$40
native_im_xyz_bits:
    .dw 256,512,1024
native_joy_lo:
    .dw $0000,$0200,$0100,$0300,$0400,$0600,$0500,$0700,$0040,$0240,$0140,$0340,$0440,$0640,$0540,$0740
native_joy_hi:
    .dw $0000,$0008,$0004,$000c,$0002,$000a,$0006,$000e,$0001,$0009,$0005,$000d,$0003,$000b,$0007,$000f
    .dw $0080,$0088,$0084,$008c,$0082,$008a,$0086,$008e,$0081,$0089,$0085,$008d,$0083,$008b,$0087,$008f
    .dw $0800,$0808,$0804,$080c,$0802,$080a,$0806,$080e,$0801,$0809,$0805,$080d,$0803,$080b,$0807,$080f
    .dw $0880,$0888,$0884,$088c,$0882,$088a,$0886,$088e,$0881,$0889,$0885,$088d,$0883,$088b,$0887,$088f
    .dw $0010,$0018,$0014,$001c,$0012,$001a,$0016,$001e,$0011,$0019,$0015,$001d,$0013,$001b,$0017,$001f
    .dw $0090,$0098,$0094,$009c,$0092,$009a,$0096,$009e,$0091,$0099,$0095,$009d,$0093,$009b,$0097,$009f
    .dw $0810,$0818,$0814,$081c,$0812,$081a,$0816,$081e,$0811,$0819,$0815,$081d,$0813,$081b,$0817,$081f
    .dw $0890,$0898,$0894,$089c,$0892,$089a,$0896,$089e,$0891,$0899,$0895,$089d,$0893,$089b,$0897,$089f
    .dw $0020,$0028,$0024,$002c,$0022,$002a,$0026,$002e,$0021,$0029,$0025,$002d,$0023,$002b,$0027,$002f
    .dw $00a0,$00a8,$00a4,$00ac,$00a2,$00aa,$00a6,$00ae,$00a1,$00a9,$00a5,$00ad,$00a3,$00ab,$00a7,$00af
    .dw $0820,$0828,$0824,$082c,$0822,$082a,$0826,$082e,$0821,$0829,$0825,$082d,$0823,$082b,$0827,$082f
    .dw $08a0,$08a8,$08a4,$08ac,$08a2,$08aa,$08a6,$08ae,$08a1,$08a9,$08a5,$08ad,$08a3,$08ab,$08a7,$08af
    .dw $0030,$0038,$0034,$003c,$0032,$003a,$0036,$003e,$0031,$0039,$0035,$003d,$0033,$003b,$0037,$003f
    .dw $00b0,$00b8,$00b4,$00bc,$00b2,$00ba,$00b6,$00be,$00b1,$00b9,$00b5,$00bd,$00b3,$00bb,$00b7,$00bf
    .dw $0830,$0838,$0834,$083c,$0832,$083a,$0836,$083e,$0831,$0839,$0835,$083d,$0833,$083b,$0837,$083f
    .dw $08b0,$08b8,$08b4,$08bc,$08b2,$08ba,$08b6,$08be,$08b1,$08b9,$08b5,$08bd,$08b3,$08bb,$08b7,$08bf
.ENDS

.BASE $C0
.SECTION "native_fboss_loop" SUPERFREE
; Final boss chain tick (C reference: native_fboss_update_slow). Arg: Seg *seg
; (8 x 28 bytes, bank $7e). Returns 1 while any segment is not R_OFF.
; r4 = segment address, r5 = k, r4h = any.
native_fboss_loop:
    php
    phb
    phx
    phy
    rep #$30
    lda 10,s
    sta.b tcc__r4
    stz.b tcc__r5
    stz.b tcc__r4h
native_fbl_loop:
    ldx.b tcc__r4
    lda.l $7e0000,x
    and #255
    bne +
    brl native_fbl_next
+   lda #1
    sta.b tcc__r4h
    sep #$20
    lda.l $7e0008,x
    dec a
    sta.l $7e0008,x
    rep #$20
    bne native_fbl_move
    jsr native_fbl_save
    pei (tcc__r5)
    pea $7e
    pei (tcc__r4)
    jsl native_fboss_event
    rep #$30
    pla
    pla
    pla
    jsr native_fbl_restore
    lda.b tcc__r0
    beq +
    brl native_fbl_next
+   ldx.b tcc__r4
native_fbl_move:
    lda.l $7e0006,x
    and #255
    cmp #128
    bcc +
    ora #$ff00
+   clc
    adc.l $7e0002,x
    sta.l $7e0002,x
    lda.l $7e0007,x
    and #255
    cmp #128
    bcc +
    ora #$ff00
+   clc
    adc.l $7e0004,x
    sta.l $7e0004,x
    lda.l frame
    and #1
    bne +
    brl native_fbl_next
+   lda.l $7e0000,x
    and #255
    cmp #1                      ; R_DYING
    bne +
    brl native_fbl_next
+   lda.l $7e0019,x             ; started
    and #255
    bne +
    brl native_fbl_next
+   lda.l $7e0017,x             ; immune
    and #255
    bne native_fbl_contact
    lda.l native_live_shots
    beq native_fbl_autohit
    ; boss_shots' own filter first: only a non-empty hit mask needs the C path
    lda.l $7e0002,x
    clc
    adc #8
    sta.b tcc__r9
    lda.l $7e0004,x
    clc
    adc #8
    sta.b tcc__r10
    jsr native_fbl_save
    pea $0a0a
    pei (tcc__r10)
    pei (tcc__r9)
    jsl native_boss_hitmask
    rep #$30
    pla
    pla
    pla
    jsr native_fbl_restore
    lda.l native_boss_masks
    ora.l native_boss_masks+2
    bne native_fbl_hits
native_fbl_autohit:
    lda.l boss_dbg_autohit
    and #255
    beq native_fbl_contact
native_fbl_hits:
    jsr native_fbl_save
    pei (tcc__r5)
    pea $7e
    pei (tcc__r4)
    jsl native_fboss_hits
    rep #$30
    pla
    pla
    pla
    jsr native_fbl_restore
native_fbl_contact:
    ldx.b tcc__r4
    lda.l $7e0018,x             ; nocontact
    and #255
    bne native_fbl_next
    lda.l native_boss_contact_possible
    beq native_fbl_next
    jsr native_fbl_save
    pea $7e
    pei (tcc__r4)
    jsl native_fboss_touch
    rep #$30
    pla
    pla
    jsr native_fbl_restore
native_fbl_next:
    lda.b tcc__r4
    clc
    adc #28
    sta.b tcc__r4
    inc.b tcc__r5
    lda.b tcc__r5
    cmp #8
    bcs +
    brl native_fbl_loop
+   lda.b tcc__r4h
    sta.b tcc__r0
    ply
    plx
    plb
    plp
    rtl
; C calls clobber the tcc registers: keep r4..r6 in a bank $7f save area.
native_fbl_save:
    lda.b tcc__r4
    sta.l native_fbl_regs
    lda.b tcc__r5
    sta.l native_fbl_regs+2
    lda.b tcc__r4h
    sta.l native_fbl_regs+4
    rts
native_fbl_restore:
    rep #$30
    lda.l native_fbl_regs
    sta.b tcc__r4
    lda.l native_fbl_regs+2
    sta.b tcc__r5
    lda.l native_fbl_regs+4
    sta.b tcc__r4h
    rts
    .dl native_fboss_update_slow
.ENDS

.BASE $C0
.SECTION "native_pj_update" SUPERFREE
; Boss projectile pool tick (C reference: native_pj_update_slow). Bullets are
; stepped, moved, culled and contact-tested here; every other kind runs the C
; loop body (native_pj_update_one) in slot order.
native_pj_update:
    php
    phb
    phx
    phy
    rep #$30
    lda.l native_pj_live
    bne +
    brl native_pju_return
+   jsl native_boss_contact_snapshot
    rep #$30
    lda.l frame
    and #1
    eor #1
    sta.l native_pju_small
    lda.l level_bullet_speed
    and #255
    cmp #3
    bcs +
    lda #0
    bra ++
+   cmp #7
    bcc +
    lda #3
    bra ++
+   sec
    sbc #3
++  sta.l native_pju_lvl
    ldx #0
    lda #40
    sta.b tcc__r5
native_pju_loop:
    lda.l native_pj,x
    and #255
    bne +
    brl native_pju_next
+   cmp #3
    beq +
    brl native_pju_other
+   ; bullet: phase step from bullet_cycle[((lvl*32+dir)*4+phase)*2]
    lda.l native_pju_lvl
    xba
    and #$ff00
    sta.b tcc__r2
    lda.l native_pj+24,x
    and #255
    asl a
    asl a
    asl a
    clc
    adc.b tcc__r2
    sta.b tcc__r2
    lda.l native_pj+25,x
    and #255
    sta.b tcc__r3
    asl a
    clc
    adc.b tcc__r2
    txy
    tax
    lda.l bullet_cycle,x
    tyx
    sta.l native_pj+6,x
    lda.b tcc__r3
    inc a
    and #3
    sep #$20
    sta.l native_pj+25,x
    rep #$20
    and #1
    beq +
    lda #$126
    sta.l native_pj+20,x
    lda #8
    bra ++
+   lda #$127
    sta.l native_pj+20,x
    lda #7
++  sep #$20
    sta.l native_pj+22,x
    rep #$20
    ; move
    lda.l native_pj+6,x
    and #255
    cmp #128
    bcc +
    ora #$ff00
+   clc
    adc.l native_pj+2,x
    sta.l native_pj+2,x
    lda.l native_pj+7,x
    and #255
    cmp #128
    bcc +
    ora #$ff00
+   clc
    adc.l native_pj+4,x
    sta.l native_pj+4,x
    sec
    sbc #$30                    ; x < $30 || x >= $1C0
    cmp #$190
    bcs native_pju_kill
    lda.l native_pj+2,x
    cmp #$f1                    ; y < 0 || y >= $F1
    bcs native_pju_kill
    lda.l native_pju_small
    beq native_pju_next
    lda.l native_pj+12,x
    and #255
    beq native_pju_next
    lda.l native_boss_contact_possible
    beq native_pju_next
    lda #native_pj_contact
    sta.b tcc__r9
    lda #:native_pj_contact
    bra native_pju_call
native_pju_kill:
    lda #native_pj_kill_ext
    sta.b tcc__r9
    lda #:native_pj_kill_ext
    bra native_pju_call
native_pju_other:
    lda #native_pj_update_one
    sta.b tcc__r9
    lda #:native_pj_update_one
native_pju_call:
    ; C call fn(Pj *p) through a pushed return + RTL trampoline.
    sta.b tcc__r10
    phx
    lda.b tcc__r5
    pha
    pea :native_pj
    txa
    clc
    adc #native_pj
    pha
    phk
    per native_pju_back-1
    sep #$20
    lda.b tcc__r10
    pha
    rep #$20
    lda.b tcc__r9
    dec a
    pha
    rtl
native_pju_back:
    rep #$30
    pla
    pla
    pla
    sta.b tcc__r5
    plx
native_pju_next:
    txa
    clc
    adc #32
    tax
    dec.b tcc__r5
    beq native_pju_return
    brl native_pju_loop
native_pju_return:
    ply
    plx
    plb
    plp
    rtl
    .dl native_pj_update_slow
.ENDS

.BASE $C0
.SECTION "native_collect_shots" SUPERFREE
; Snapshot player contact points and the flying-shot list in one 65816 pass.
native_collect_shots:
    php
    phb
    phx
    phy
    rep #$30
    sep #$20
    lda #$7e
    pha
    plb
    rep #$20
    lda.w players
    cmp #1
    sep #$20
    beq +
    lda #0
    bra ++
+   lda #1
++  sta.w pl_alive
    rep #$20
    lda.w players+6
    clc
    adc #16
    sep #$20
    sta.w pl_y
    rep #$20
    lda.w players+4
    clc
    adc #96
    lsr a
    sep #$20
    sta.w pl_x2
    rep #$20
    lda.w players+284
    cmp #1
    sep #$20
    beq +
    lda #0
    bra ++
+   lda #1
++  sta.w pl_alive+1
    rep #$20
    lda.w players+290
    clc
    adc #16
    sep #$20
    sta.w pl_y+1
    rep #$20
    lda.w players+288
    clc
    adc #96
    lsr a
    sep #$20
    sta.w pl_x2+1
    rep #$20
    lda #$7fff
    sta.w native_shots_x0
    sta.w native_shots_y0
    lda #$8001
    sta.w native_shots_x1
    sta.w native_shots_y1
    stz.w native_live_shots
    stz.w native_live_p2
    lda #36
    sta.b tcc__r4
    lda #0
    sta.b tcc__r5
    ldy #0
native_cs_player:
    lda #9
    sta.b tcc__r3
native_cs_shot:
    ldx.b tcc__r4
    lda.w players+8,x
    and #255
    cmp #1
    beq +
    brl native_cs_next
+   lda.w players,x
    clc
    adc #8
    sta.b tcc__r0
    lda.w players+2,x
    clc
    adc #8
    sta.b tcc__r1
    txa
    clc
    adc #players
    sta.w native_live_shots_arr,y
    lda #$7e
    sta.w native_live_shots_arr+2,y
    lda.b tcc__r0
    sta.w native_live_shots_arr+4,y
    lda.b tcc__r1
    sta.w native_live_shots_arr+6,y
    lda.w players+12,x
    and #255
    sta.b tcc__r2
    sta.w native_live_shots_arr+8,y
    lda.b tcc__r0
    sec
    sbc.b tcc__r2
    sta.b tcc__r9
    sec
    sbc.w native_shots_x0
    bvc +
    eor #$8000
+   bpl +
    lda.b tcc__r9
    sta.w native_shots_x0
+   lda.b tcc__r0
    clc
    adc.b tcc__r2
    sta.b tcc__r9
    sec
    sbc.w native_shots_x1
    bvc +
    eor #$8000
+   beq +
    bmi +
    lda.b tcc__r9
    sta.w native_shots_x1
+   lda.w players+13,x
    and #255
    sta.b tcc__r2
    sta.w native_live_shots_arr+10,y
    lda.b tcc__r1
    sec
    sbc.b tcc__r2
    sta.b tcc__r9
    sec
    sbc.w native_shots_y0
    bvc +
    eor #$8000
+   bpl +
    lda.b tcc__r9
    sta.w native_shots_y0
+   lda.b tcc__r1
    clc
    adc.b tcc__r2
    sta.b tcc__r9
    sec
    sbc.w native_shots_y1
    bvc +
    eor #$8000
+   beq +
    bmi +
    lda.b tcc__r9
    sta.w native_shots_y1
+   tya
    clc
    adc #12
    tay
    lda.w native_live_shots
    inc a
    sta.w native_live_shots
native_cs_next:
    lda.b tcc__r4
    clc
    adc #22
    sta.b tcc__r4
    dec.b tcc__r3
    beq +
    brl native_cs_shot
+   inc.b tcc__r5
    lda.b tcc__r5
    cmp #1
    bne +
    lda.w native_live_shots
    sta.w native_live_p2
    lda #320
    sta.b tcc__r4
    brl native_cs_player
+   ply
    plx
    plb
    plp
    rtl
    .dl native_collect_shots_slow,native_collect_contacts
.ENDS

.BASE $C0
.SECTION "native_collect_contacts" SUPERFREE
; Snapshot both players, including an absent partner whose ring may still
; own live shots. Return whether the detailed C projectile list is needed.
native_collect_contacts:
    php
    phx
    phy
    rep #$30
    lda.l players
    cmp #1
    beq +
    lda #0
    bra ++
+   lda #1
++  sep #$20
    sta.l pl_alive
    rep #$20
    lda.l players+6
    clc
    adc #16
    sep #$20
    sta.l pl_y
    rep #$20
    lda.l players+4
    clc
    adc #96
    lsr a
    sep #$20
    sta.l pl_x2
    rep #$20
    lda.l players+284
    cmp #1
    beq +
    lda #0
    bra ++
+   lda #1
++  sep #$20
    sta.l pl_alive+1
    rep #$20
    lda.l players+290
    clc
    adc #16
    sep #$20
    sta.l pl_y+1
    rep #$20
    lda.l players+288
    clc
    adc #96
    lsr a
    sep #$20
    sta.l pl_x2+1
    rep #$20
    ldx #44
    ldy #18
native_collect_scan:
    lda.l players,x
    and #255
    cmp #1
    beq native_collect_present
    txa
    clc
    adc #22
    tax
    dey
    beq native_collect_empty
    cpy #9
    bne native_collect_scan
    txa
    clc
    adc #86
    tax
    bra native_collect_scan
native_collect_present:
    lda #1
    bra native_collect_done
native_collect_empty:
    lda #0
native_collect_done:
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_big_lookup" SUPERFREE
native_big_find:
    php
    phx
    rep #$30
    ldx #0
-   lda.l native_big_keys,x
    cmp 7,s
    beq native_big_found
    inx
    inx
    cpx #48
    bcc -
    lda #$ffff
    bra native_big_find_done
native_big_found:
    txa
    lsr a
native_big_find_done:
    sta.b tcc__r0
    plx
    plp
    rtl
native_big_victim:
    php
    phx
    rep #$30
    lda #$ffff
    sta.b tcc__r0
    stz.b tcc__r2
    ldx #0
native_big_lru:
    lda.l native_big_keys,x
    cmp #$ffff
    beq native_big_empty
    lda.l native_spr_stamp
    sec
    sbc.l native_big_used,x
    cmp.b tcc__r2
    bcc native_big_lru_next
    beq native_big_lru_next
    sta.b tcc__r2
    txa
    lsr a
    sta.b tcc__r0
native_big_lru_next:
    inx
    inx
    ; Slots 16-23 use OBJ tiles 384-511 (VRAM $7800-$7FFF), which is BG3's
    ; star map whenever no stage is shown ($2109 = $79): keep them free then.
    lda.l par_map_register
    and #$00ff
    cmp #$0079
    bne +
    cpx #32
    bcc native_big_lru
    bra native_big_lru_done
+   cpx #48
    bcc native_big_lru
    bra native_big_lru_done
native_big_empty:
    lda.b tcc__r2
    cmp #$ffff
    beq native_big_lru_done
    txa
    lsr a
    sta.b tcc__r0
native_big_lru_done:
    plx
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_panel_speed" SUPERFREE
; Write one player's speed meter straight into the SNES 32-column window shadow.
; MD row 27 keeps cells 0 and 3 of each 4-cell segment (native_panel_cells), so
; the 3 segments land on 6 cells from column 8 (P1) or 24 (P2). Called once per
; flash phase.
native_panel_speed:
    php
    phb
    phx
    phy
    rep #$30
    sep #$20
    lda #$7e
    pha
    plb
    rep #$20
    lda 10,s
    bne +
    ldx #1744              ; (27*32 + 8) * 2
    bra ++
+   ldx #1776              ; (27*32 + 24) * 2
++  lda 12,s
    and #255
    sta.b tcc__r3
    lda 13,s
    and #255
    beq +
    lda #24
+   tay
    lda #0
    sta.b tcc__r0
native_panel_speed_loop:
    lda.b tcc__r0
    cmp.b tcc__r3
    bcs native_panel_speed_blank
    lda.w native_speed_cache,y
    sta.w hud_map,x
    lda.w native_speed_cache+6,y
    sta.w hud_map+2,x
    bra native_panel_speed_next
native_panel_speed_blank:
    stz.w hud_map,x
    stz.w hud_map+2,x
native_panel_speed_next:
    inx
    inx
    inx
    inx
    tya
    clc
    adc #8
    tay
    inc.b tcc__r0
    lda.b tcc__r0
    cmp #3
    bcc native_panel_speed_loop
    lda.w hud_dirty+2
    ora #$0800
    sta.w hud_dirty+2
    ply
    plx
    plb
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_hud_fast" SUPERFREE
native_hud_put:
    php
    phx
    rep #$30
    lda 7,s
    sec
    sbc #4
    cmp #32
    bcs native_hud_return
    asl a
    sta.b tcc__r0
    lda 9,s
    cmp #28
    bcs native_hud_return
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc.b tcc__r0
    tax
    bra native_hud_store
native_panel_put:
    php
    phx
    rep #$30
    lda 7,s
    cmp #40
    bcs native_hud_return
    lda 9,s
    cmp #28
    bcs native_hud_return
    asl a
    asl a
    asl a
    sta.b tcc__r0
    asl a
    asl a
    clc
    adc.b tcc__r0
    clc
    adc 7,s
    asl a
    tax
    lda.l native_panel_cells,x
    cmp #$ffff
    beq native_hud_return
    tax
native_hud_store:
    lda 11,s
    cmp.l hud_map,x
    beq native_hud_return
    sta.l hud_map,x
    txa
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    asl a
    asl a
    tax
    lda.l native_hud_rows,x
    ora.l hud_dirty
    sta.l hud_dirty
    lda.l native_hud_rows+2,x
    ora.l hud_dirty+2
    sta.l hud_dirty+2
native_hud_return:
    plx
    plp
    rtl
native_hud_rows:
    .dw 1,0
    .dw 2,0
    .dw 4,0
    .dw 8,0
    .dw 16,0
    .dw 32,0
    .dw 64,0
    .dw 128,0
    .dw 256,0
    .dw 512,0
    .dw 1024,0
    .dw 2048,0
    .dw 4096,0
    .dw 8192,0
    .dw 16384,0
    .dw 32768,0
    .dw 0,1
    .dw 0,2
    .dw 0,4
    .dw 0,8
    .dw 0,16
    .dw 0,32
    .dw 0,64
    .dw 0,128
    .dw 0,256
    .dw 0,512
    .dw 0,1024
    .dw 0,2048
    .dw 0,4096
    .dw 0,8192
    .dw 0,16384
    .dw 0,32768
.ENDS

.BASE $00
.RAMSECTION "boss_contact_masks" BANK $7f SLOT 3 KEEP
native_boss_masks dsb 4
native_boss_shot_list dsb 72
native_boss_shot_list_bytes dsb 2
native_boss_snapshot_frame dsb 4
native_boss_snapshot_valid dsb 2
native_boss_contact_possible dsb 2
.ENDS
.BASE $C0
.SECTION "native_boss_hitmask" SUPERFREE
; Exact boss_shots geometry. Player/shot fields are asserted by the QA
; layout checks; emit a nine-bit mask per player, preserving P1/P2 order.
; PHP/PHX/PHY add five bytes: py +9, px +11, c +13, d2 +14.
native_boss_hitmask:
    php
    phx
    phy
    rep #$30
    lda #0
    sta.l native_boss_masks
    sta.l native_boss_masks+2
    lda.l native_boss_snapshot_valid
    beq native_boss_snapshot_build
    lda.l frame_counter
    cmp.l native_boss_snapshot_frame
    bne native_boss_snapshot_build
    lda.l frame_counter+2
    cmp.l native_boss_snapshot_frame+2
    bne native_boss_snapshot_build
    brl native_boss_cached_geometry
native_boss_snapshot_build:
    lda #18
    sta.b tcc__r0
    lda #0
    sta.b tcc__r1
    ldx #36
    ldy #1
native_boss_snapshot_scan:
    lda.l players+8,x
    and #255
    cmp #1
    bne native_boss_snapshot_next
    txa
    sta.b tcc__r2
    ldx.b tcc__r1
    lda.b tcc__r2
    sta.l native_boss_shot_list,x
    tya
    sta.l native_boss_shot_list+2,x
    ldx.b tcc__r2
    lda.b tcc__r1
    clc
    adc #4
    sta.b tcc__r1
native_boss_snapshot_next:
    dec.b tcc__r0
    beq native_boss_snapshot_done
    lda.b tcc__r0
    cmp #9
    beq native_boss_snapshot_p2
    txa
    clc
    adc #22
    tax
    tya
    asl a
    tay
    bra native_boss_snapshot_scan
native_boss_snapshot_p2:
    ldx #320
    ldy #1
    bra native_boss_snapshot_scan
native_boss_snapshot_done:
    lda.b tcc__r1
    sta.l native_boss_shot_list_bytes
    lda.l frame_counter
    sta.l native_boss_snapshot_frame
    lda.l frame_counter+2
    sta.l native_boss_snapshot_frame+2
    lda #1
    sta.l native_boss_snapshot_valid
native_boss_cached_geometry:
    lda.l native_boss_shot_list_bytes
    sta.b tcc__r4h
    bne +
    brl native_boss_cached_return
+   lda 9,s
    sec
    sbc #16
    sta.b tcc__r1
    lda 11,s
    sec
    sbc #96
    sec
    sbc.l boss_shift
    sta.b tcc__r2
    lda 13,s
    and #255
    sta.b tcc__r3
    lda 14,s
    and #255
    sta.b tcc__r3h
    lda #0
    sta.b tcc__r5
native_boss_cached_loop:
    ldx.b tcc__r5
    lda.l native_boss_shot_list+2,x
    sta.b tcc__r4
    lda.l native_boss_shot_list,x
    tax
    lda.l players+8,x
    and #255
    cmp #1
    bne native_boss_cached_next
    lda.l players+13,x
    and #255
    clc
    adc.b tcc__r3
    sta.b tcc__r0
    lda.b tcc__r1
    sec
    sbc.l players+2,x
    bpl +
    eor #$ffff
    inc a
+   cmp.b tcc__r0
    bcs native_boss_cached_next
    lda.l players+12,x
    and #255
    clc
    adc.b tcc__r3h
    sta.b tcc__r0
    lda.b tcc__r2
    sec
    sbc.l players,x
    bpl +
    eor #$ffff
    inc a
+   cmp.b tcc__r0
    bcs native_boss_cached_next
    cpx #320
    bcs native_boss_cached_p2
    lda.l native_boss_masks
    ora.b tcc__r4
    sta.l native_boss_masks
    bra native_boss_cached_next
native_boss_cached_p2:
    lda.l native_boss_masks+2
    ora.b tcc__r4
    sta.l native_boss_masks+2
native_boss_cached_next:
    lda.b tcc__r5
    clc
    adc #4
    sta.b tcc__r5
    cmp.b tcc__r4h
    bcs native_boss_cached_return
    brl native_boss_cached_loop
native_boss_cached_return:
    ply
    plx
    plp
    rtl

.ENDS

.BASE $C0
.SECTION "native_pj_draw" SUPERFREE
weapon_select:
    php
    phx
    phy
    rep #$30
    lda 9,s
    sta.b tcc__r1
    lda 11,s
    sta.b tcc__r1h
    ldy #15
    lda [tcc__r1],y
    and #255
    bne native_select_owned
    ldy #17
native_select_scan:
    lda [tcc__r1],y
    and #255
    bne native_select_first
    iny
    cpy #22
    bne native_select_scan
    bra native_select_clear
native_select_first:
    tya
    sec
    sbc #16
    ldy #15
    sep #$20
    sta [tcc__r1],y
    rep #$20
native_select_clear:
    ldy #2
    lda [tcc__r1],y
    and #255
    tax
    sep #$20
    lda #0
    sta.l pad_weapon_req,x
    rep #$30
    ply
    plx
    plp
    rtl
native_select_owned:
    ply
    plx
    plp
    jml native_weapon_select_slow
native_weapon_linear:
    php
    phb
    phx
    phy
    rep #$30
    lda 14,s
    and #255
    tay
    bne +
    brl native_linear_return
+   lda 10,s
    clc
    adc #36
    tax
    sep #$20
    lda 12,s
    pha
    plb
    rep #$20
    lda 12,s
    pha
native_linear_loop:
    ; native_linear_slot inlined: shot_move (active 1) / explode_tick (2+)
    lda.w 8,x
    and #255
    beq native_linear_next
    cmp #1
    bne native_linear_tick
    lda.w 2,x
    clc
    adc.w 6,x
    sta.w 2,x
    clc
    adc #16
    cmp #$f4                    ; (u16)(y + 16) >= $F4: off screen
    bcs native_linear_free
    lda.w 0,x
    clc
    adc.w 4,x
    sta.w 0,x
    clc
    adc #96-$30                 ; (u16)(x + 96 - $30) >= $190: off screen
    cmp #$190
    bcs native_linear_free
    jsr native_linear_terrain
    bra native_linear_next
native_linear_free:
    sep #$20
    stz.w 8,x
    rep #$20
    bra native_linear_next
native_linear_tick:
    ; 16-bit compares only: WLA sizes immediates from the textually previous
    ; sep/rep, which is wrong at branch targets reached in the other mode.
    lda.w 10,x
    dec a
    sep #$20
    sta.w 10,x
    rep #$20
    and #255
    bne +
    sep #$20
    stz.w 8,x
    rep #$20
    bra native_linear_next
+   cmp #10
    beq +
    cmp #5
    bne native_linear_next
+   inc.w 16,x
native_linear_next:
    txa
    clc
    adc #22
    tax
    dey
    bne native_linear_loop
    pla
native_linear_return:
    ply
    plx
    plb
    plp
    rtl
; terrain_solid(probe_x + x, probe_y + y) -> shot_explode. X = shot (DB bank).
native_linear_terrain:
    lda.w 0,x
    clc
    adc.l native_probe_x
    cmp #4096
    bcs native_lt_done
    sta.b tcc__r1
    lda.w 2,x
    clc
    adc.l native_probe_y
    cmp #4096
    bcs native_lt_done
    and #$ff0
    asl a
    sta.b tcc__r0h
    lda.b tcc__r1
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    clc
    adc.b tcc__r0h
    phx
    tax
    lda.l terrain,x
    sta.b tcc__r0h
    lda.b tcc__r1
    lsr a
    lsr a
    lsr a
    lsr a
    and #7
    tax
    lda.l native_terrain_bits,x
    plx
    and.b tcc__r0h
    and #255
    beq native_lt_done
    lda.w 8,x                   ; shot_explode: active 2, life 16, code $1C, colour 5
    and #$ff00
    ora #2
    sta.w 8,x
    lda.w 10,x
    and #$ff00
    ora #16
    sta.w 10,x
    lda.w 18,x
    and #$ff00
    ora #5
    sta.w 18,x
    lda #$1c
    sta.w 16,x
native_lt_done:
    rts
    .dl native_linear_slow,native_linear_slot
native_final_draw:
    php
    phb
    phx
    phy
    rep #$30
    lda 10,s
    tax
    sep #$20
    lda 12,s
    pha
    plb
    rep #$20
    ldy #8
native_final_draw_loop:
    lda.w 0,x
    and #255
    beq native_final_draw_next
    lda.w 16,x
    beq native_final_draw_next
    phx
    phy
    sep #$20
    lda #0
    pha
    rep #$20
    lda.w 2,x
    sec
    sbc #16
    pha
    lda.w 4,x
    sec
    sbc #96
    sec
    sbc.l boss_shift
    pha
    sep #$20
    lda.w 18,x
    pha
    rep #$20
    lda.w 16,x
    pha
    jsl spr_32
    rep #$30
    tsc
    clc
    adc #8
    tcs
    ply
    plx
native_final_draw_next:
    txa
    clc
    adc #28
    tax
    dey
    bne native_final_draw_loop
    ply
    plx
    plb
    plp
    rtl
    .dl native_final_draw_slow
pj_draw:
    php
    phx
    phy
    rep #$30
    lda.l native_pj_live
    bne +
    brl native_pj_draw_end
+   lda #0
    sta.b tcc__r4
    lda #40
    sta.b tcc__r5
native_pj_draw_loop:
    ldx.b tcc__r4
    lda.l native_pj,x
    and #255
    bne +
    brl native_pj_draw_next
+   lda.l native_pj+20,x
    bne +
    brl native_pj_draw_next
+   lda.l native_pj,x
    and #255
    cmp #4
    bne +
    brl native_pj_draw_big
+   lda.l native_pj+2,x
    sec
    sbc #16
    sta.b tcc__r2
    lda.l native_pj+4,x
    sec
    sbc #96
    sec
    sbc.l boss_shift
    sta.b tcc__r1
    cmp #17
    bcs +
    brl native_pj_draw_next
+   cmp #288
    bcc +
    brl native_pj_draw_next
+   lda.b tcc__r2
    clc
    adc #15
    cmp #239
    bcc +
    brl native_pj_draw_next
+
    lda.l native_pj+22,x
    and #15
    asl a
    tax
    lda.l native_colour_key,x
    sta.b tcc__r0
    ldx.b tcc__r4
    lda.l native_pj+20,x
    and #2047
    ora.b tcc__r0
    sta.b tcc__r0
    lda.b tcc__r0
    tax
    sep #$20
    lda.l native_sprite_hint,x
    and #255
    bne +
    rep #$20
    brl native_pj_draw_fallback
+   dec a
    rep #$20
    and #255
    asl a
    tax
    lda.l native_spr_stamp
    sta.l native_small_used,x
    lda.l native_small_attributes,x
    sta.b tcc__r3
    lda.b tcc__r1
    sec
    sbc #32
    sta.b tcc__r1
    lda.l native_spr_count
    cmp #128
    bcc +
    brl native_pj_draw_fallback
+
    asl a
    asl a
    sta.b tcc__r0
    lda.l native_spr_count
    inc a
    sta.l native_spr_count
    ldx.b tcc__r0
    sep #$20
    lda.b tcc__r1
    sta.l oamMemory,x
    lda.b tcc__r2
    sta.l oamMemory+1,x
    rep #$20
    lda.b tcc__r3
    sta.l oamMemory+2,x
    lda.b tcc__r1
    and #$0100
    bne +
    brl native_pj_draw_next
+   lda.b tcc__r0
    and #12
    inc a
    tax
    lda.l native_obj_mask,x
    and #255
    sta.b tcc__r1
    lda.b tcc__r0
    lsr a
    lsr a
    lsr a
    lsr a
    tax
    sep #$20
    lda.b tcc__r1
    ora.l oamMemory+512,x
    sta.l oamMemory+512,x
    rep #$20
    brl native_pj_draw_next
native_pj_draw_big:
    lda.b tcc__r4
    pha
    lda.b tcc__r5
    pha
    phx
    sep #$20
    lda #0
    pha
    rep #$20
    lda.l native_pj+2,x
    sec
    sbc #16
    pha
    lda.l native_pj+4,x
    sec
    sbc #96
    sec
    sbc.l boss_shift
    pha
    sep #$20
    lda.l native_pj+22,x
    pha
    rep #$20
    lda.l native_pj+20,x
    pha
    jsl spr_32
    rep #$30
    tsc
    clc
    adc #8
    tcs
    plx
    pla
    sta.b tcc__r5
    pla
    sta.b tcc__r4
    bra native_pj_draw_next
native_pj_draw_fallback:
    lda.b tcc__r4
    pha
    lda.b tcc__r5
    pha
    ldx.b tcc__r4
    phx
    sep #$20
    lda #0
    pha
    rep #$20
    lda.l native_pj+2,x
    sec
    sbc #16
    pha
    lda.l native_pj+4,x
    sec
    sbc #96
    sec
    sbc.l boss_shift
    pha
    sep #$20
    lda.l native_pj+22,x
    pha
    rep #$20
    lda.l native_pj+20,x
    pha
    jsl spr_16
    rep #$30
    tsc
    clc
    adc #8
    tcs
    plx
    pla
    sta.b tcc__r5
    pla
    sta.b tcc__r4
native_pj_draw_next:
    lda.b tcc__r4
    clc
    adc #32
    sta.b tcc__r4
    dec.b tcc__r5
    beq +
    brl native_pj_draw_loop
+
native_pj_draw_end:
    ply
    plx
    plp
    rtl
; Retained as a differential oracle for the native paths.
    .dl native_pj_draw_slow,native_boss_shots_slow
.ENDS

.BASE $C0
.SECTION "native_boss_touch" SUPERFREE
boss_touch:
    php
    phb
    phx
    phy
    rep #$30
    ldx #0
    ldy #0
native_touch_loop:
    jsr native_touch_test
    beq native_touch_next
    phx
    phy
    pea :players
    txa
    clc
    adc #players
    pha
    jsl player_kill
    rep #$30
    tsc
    clc
    adc #4
    tcs
    ply
    plx
    ldy #1
native_touch_next:
    txa
    clc
    adc #284
    tax
    cpx #568
    bcc native_touch_loop
    sty.b tcc__r0
    ply
    plx
    plb
    plp
    rtl
native_touch_test:
    lda.l players,x
    cmp #1
    bne native_touch_miss
    lda.l players+23,x
    and #255
    bne native_touch_miss
    lda 18,s
    and #255
    cmp #128
    bcc +
    ora #$ff00
+   clc
    adc.l players+6,x
    clc
    adc #16
    sec
    sbc 12,s
    bpl +
    eor #$ffff
    inc a
+   sta.b tcc__r0
    lda 16,s
    and #255
    cmp.b tcc__r0
    bcc native_touch_miss
    beq native_touch_miss
    lda 19,s
    and #255
    cmp #128
    bcc +
    ora #$ff00
+   clc
    adc.l players+4,x
    clc
    adc #96
    clc
    adc.l boss_shift
    sec
    sbc 14,s
    bpl +
    eor #$ffff
    inc a
+   sta.b tcc__r0
    lda 17,s
    and #255
    cmp.b tcc__r0
    bcc native_touch_miss
    beq native_touch_miss
    lda #1
    rts
native_touch_miss:
    lda #0
    rts
    .dl native_boss_touch_slow
.ENDS

.BASE $C0
.SECTION "native_bg_cell" SUPERFREE
; Expand one 32x32 metatile into the 64x32 ring, preserving empty tiles,
; palette and both flips. Only sixteen source words are read.
native_bg_cell:
    php
    phx
    phy
    rep #$30
    lda 9,s
    sta.b tcc__r1
    lda 11,s
    sta.b tcc__r1h
    lda 13,s
    asl a
    asl a
    asl a
    asl a
    clc
    adc #$3010
    sta.b tcc__r2
    lda 15,s
    and #$c000
    ora.b tcc__r2
    sta.b tcc__r2
    lda #0
    sta.b tcc__r3
    lda 15,s
    bit #$4000
    beq +
    lda #3
    sta.b tcc__r3
+   lda 15,s
    bit #$8000
    beq +
    lda.b tcc__r3
    ora #12
    sta.b tcc__r3
+   lda 17,s
    asl a
    tax
    lda #0
    sta.b tcc__r4
native_bg_cell_loop:
    lda.b tcc__r1h
    and #255
    beq native_bg_cell_blank
    lda.b tcc__r4
    eor.b tcc__r3
    sta.b tcc__r5
    asl a
    tay
    lda [tcc__r1],y
    beq native_bg_cell_blank
    and #$2000
    lsr a
    lsr a
    lsr a
    ora.b tcc__r2
    clc
    adc.b tcc__r5
    bra native_bg_cell_store
native_bg_cell_blank:
    lda #0
native_bg_cell_store:
    sta.l native_bg_map,x
    inx
    inx
    inc.b tcc__r4
    lda.b tcc__r4
    cmp #16
    beq native_bg_cell_end
    and #3
    bne native_bg_cell_loop
    txa
    clc
    adc #56
    tax
    bra native_bg_cell_loop
native_bg_cell_end:
    ply
    plx
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_final_motion" SUPERFREE
native_final_load:
    php
    phx
    phy
    rep #$30
    lda 9,s
    sta.b tcc__r1
    lda 11,s
    sta.b tcc__r1h
    ldy #9
    lda [tcc__r1],y
    and #255
    asl a
    sta.b tcc__r0
    asl a
    clc
    adc.b tcc__r0
    sta.b tcc__r0
    ldy #12
    lda [tcc__r1],y
    clc
    adc.b tcc__r0
    sta.b tcc__r2
    ldy #14
    lda [tcc__r1],y
    sta.b tcc__r2h
    ldy #0
    lda [tcc__r2],y
    sta.b tcc__r3
    ldy #4
    lda [tcc__r2],y
    ldy #6
    sta [tcc__r1],y
    ldy #2
    lda [tcc__r2],y
    ldy #16
    sta [tcc__r1],y
    lda.b tcc__r3
    sep #$20
    ldy #8
    sta [tcc__r1],y
    rep #$20
    lda.b tcc__r3
    xba
    sep #$20
    ldy #18
    sta [tcc__r1],y
    rep #$30
    ply
    plx
    plp
    rtl
native_final_move:
    php
    phx
    phy
    rep #$30
    lda 9,s
    sta.b tcc__r1
    lda 11,s
    sta.b tcc__r1h
    ldy #6
    lda [tcc__r1],y
    and #255
    cmp #128
    bcc +
    ora #$ff00
+   ldy #2
    clc
    adc [tcc__r1],y
    sta [tcc__r1],y
    ldy #7
    lda [tcc__r1],y
    and #255
    cmp #128
    bcc +
    ora #$ff00
+   ldy #4
    clc
    adc [tcc__r1],y
    sta [tcc__r1],y
    ply
    plx
    plp
    rtl
    .dl native_final_load_slow,native_final_move_slow
.ENDS

.BASE $C0
.SECTION "native_weapon_shots" SUPERFREE
native_weapon_shots:
    php
    phx
    phy
    rep #$30
    lda 9,s
    sec
    sbc #players
    clc
    adc #36
    sta.b tcc__r4
    lda #9
    sta.b tcc__r5
native_weapon_draw_loop:
    ldx.b tcc__r4
    lda.l players+8,x
    and #255
    bne +
    brl native_weapon_draw_next
+   lda.l players,x
    cmp #17
    bcs +
    brl native_weapon_draw_next
+   cmp #288
    bcc +
    brl native_weapon_draw_next
+   lda.l players+2,x
    clc
    adc #15
    cmp #239
    bcc +
    brl native_weapon_draw_next
+   lda.l players+18,x
    and #15
    asl a
    tax
    lda.l native_colour_key,x
    sta.b tcc__r0
    ldx.b tcc__r4
    lda.l players+16,x
    and #2047
    ora.b tcc__r0
    sta.b tcc__r0
    lda.b tcc__r0
    tax
    sep #$20
    lda.l native_sprite_hint,x
    and #255
    bne +
    rep #$20
    brl native_weapon_draw_fallback
+   dec a
    rep #$20
    and #255
    asl a
    tax
    lda.l native_spr_stamp
    sta.l native_small_used,x
    lda.l native_small_attributes,x
    sta.b tcc__r3
    ldx.b tcc__r4
    lda.l players,x
    sec
    sbc #32
    sta.b tcc__r1
    lda.l players+2,x
    sta.b tcc__r2
    lda.l native_spr_count
    cmp #128
    bcc +
    brl native_weapon_draw_fallback
+
    asl a
    asl a
    sta.b tcc__r0
    lda.l native_spr_count
    inc a
    sta.l native_spr_count
    ldx.b tcc__r0
    sep #$20
    lda.b tcc__r1
    sta.l oamMemory,x
    lda.b tcc__r2
    sta.l oamMemory+1,x
    rep #$20
    lda.b tcc__r3
    sta.l oamMemory+2,x
    lda.b tcc__r1
    and #$0100
    bne +
    brl native_weapon_draw_next
+   lda.b tcc__r0
    and #12
    inc a
    tax
    lda.l native_obj_mask,x
    and #255
    sta.b tcc__r1
    lda.b tcc__r0
    lsr a
    lsr a
    lsr a
    lsr a
    tax
    sep #$20
    lda.b tcc__r1
    ora.l oamMemory+512,x
    sta.l oamMemory+512,x
    rep #$20
    brl native_weapon_draw_next
native_weapon_draw_fallback:
    lda.b tcc__r4
    pha
    lda.b tcc__r5
    pha
    ldx.b tcc__r4
    phx
    sep #$20
    lda #0
    pha
    rep #$20
    lda.l players+2,x
    pha
    lda.l players,x
    pha
    sep #$20
    lda.l players+18,x
    pha
    rep #$20
    lda.l players+16,x
    pha
    jsl spr_16
    rep #$30
    tsc
    clc
    adc #8
    tcs
    plx
    pla
    sta.b tcc__r5
    pla
    sta.b tcc__r4
native_weapon_draw_next:
    clc
    lda.b tcc__r4
    adc #22
    sta.b tcc__r4
    dec.b tcc__r5
    beq +
    brl native_weapon_draw_loop
+   ply
    plx
    plp
    rtl
    .dl native_weapons_draw_slow
.ENDS

.BASE $C0
.SECTION "native_pj_bullet" SUPERFREE
native_pj_bullet_step:
    php
    phx
    phy
    rep #$30
    lda 9,s
    sta.b tcc__r1
    lda 11,s
    sta.b tcc__r1h
    lda 13,s
    xba
    and #$0300
    sta.b tcc__r2
    ldy #24
    lda [tcc__r1],y
    and #255
    asl a
    asl a
    asl a
    clc
    adc.b tcc__r2
    sta.b tcc__r2
    ldy #25
    lda [tcc__r1],y
    and #255
    asl a
    clc
    adc.b tcc__r2
    tax
    lda.l bullet_cycle,x
    ldy #6
    sta [tcc__r1],y
    ldy #25
    lda [tcc__r1],y
    inc a
    and #3
    sep #$20
    sta [tcc__r1],y
    rep #$20
    and #1
    beq native_pj_even_phase
    lda #$126
    ldy #20
    sta [tcc__r1],y
    lda #8
    bra native_pj_colour
native_pj_even_phase:
    lda #$127
    ldy #20
    sta [tcc__r1],y
    lda #7
native_pj_colour:
    sep #$20
    ldy #22
    sta [tcc__r1],y
    rep #$30
    ply
    plx
    plp
    rtl
pj_bank_live:
    php
    phx
    phy
    rep #$30
    lda #0
    sta.b tcc__r0
    ldx #0
    ldy #40
native_pj_bank_loop:
    lda.l native_pj,x
    and #255
    cmp #3
    bne native_pj_bank_next
    lda.l native_pj+1,x
    and #255
    cmp 9,s
    ; Parameter is a byte: compare its low byte only.
    sep #$20
    cmp 9,s
    rep #$20
    bne native_pj_bank_next
    inc.b tcc__r0
native_pj_bank_next:
    txa
    clc
    adc #32
    tax
    dey
    bne native_pj_bank_loop
    ply
    plx
    plp
    rtl
pj_capped_live:
    php
    phx
    phy
    rep #$30
    lda #0
    sta.b tcc__r0
    ldx #0
    ldy #40
native_pj_cap_loop:
    lda.l native_pj,x
    and #255
    cmp #2
    beq native_pj_cap_count
    cmp #3
    bne native_pj_cap_next
    lda.l native_pj+1,x
    and #255
    cmp #255
    bne native_pj_cap_next
native_pj_cap_count:
    inc.b tcc__r0
native_pj_cap_next:
    txa
    clc
    adc #32
    tax
    dey
    bne native_pj_cap_loop
    ply
    plx
    plp
    rtl
    .dl native_pj_bank_slow,native_pj_capped_slow,native_pj_bullet_step_slow
.ENDS

.BASE $00
.RAMSECTION "native_panel_snapshot" BANK $7f SLOT 3 KEEP
native_hud_snapshot dsb 56
.ENDS
.BASE $C0
.SECTION "native_panel_probe" SUPERFREE
native_panel_probe:
    php
    phx
    phy
    rep #$30
    lda 9,s
    sta.b tcc__r1
    lda 11,s
    sta.b tcc__r1h
    lda 13,s
    and #255
    bne +
    brl native_panel_dirty
+
    ldy #0
    ldx #0
native_panel_cmp:
    lda [tcc__r1],y
    cmp.l native_hud_snapshot,x
    beq +
    brl native_panel_dirty
+
    iny
    iny
    inx
    inx
    cpx #28
    bcc native_panel_cmp
    ldx #0
native_panel_scores:
    lda.l players+32,x
    cmp.l native_hud_snapshot+28,x
    beq +
    brl native_panel_dirty
+
    lda.l players+316,x
    cmp.l native_hud_snapshot+32,x
    beq +
    brl native_panel_dirty
+
    inx
    inx
    cpx #4
    bcc native_panel_scores
    ldx #0
native_panel_stats:
    lda.l players+14,x
    cmp.l native_hud_snapshot+36,x
    beq +
    brl native_panel_dirty
+
    lda.l players+298,x
    cmp.l native_hud_snapshot+45,x
    beq +
    brl native_panel_dirty
+
    inx
    inx
    cpx #8
    bcc native_panel_stats
    lda.l players+22
    and #255
    sta.b tcc__r0
    lda.l native_hud_snapshot+44
    and #255
    cmp.b tcc__r0
    beq +
    brl native_panel_dirty
+
    lda.l players+306
    and #255
    sta.b tcc__r0
    lda.l native_hud_snapshot+53
    and #255
    cmp.b tcc__r0
    beq +
    brl native_panel_dirty
+
    lda.l frame
    and #12
    sta.b tcc__r2
    lda.l native_hud_snapshot+54
    and #255
    cmp.b tcc__r2
    beq native_panel_unchanged
    sep #$20
    lda.b tcc__r2
    sta.l native_hud_snapshot+54
    rep #$20
    lda #2
    bra native_panel_return
native_panel_unchanged:
    lda #0
    bra native_panel_return
native_panel_dirty:
    ldy #0
    ldx #0
native_panel_copy:
    lda [tcc__r1],y
    sta.l native_hud_snapshot,x
    iny
    iny
    inx
    inx
    cpx #28
    bcc native_panel_copy
    ldx #0
native_panel_copy_scores:
    lda.l players+32,x
    sta.l native_hud_snapshot+28,x
    lda.l players+316,x
    sta.l native_hud_snapshot+32,x
    inx
    inx
    cpx #4
    bcc native_panel_copy_scores
    ldx #0
native_panel_copy_stats:
    lda.l players+14,x
    sta.l native_hud_snapshot+36,x
    lda.l players+298,x
    sta.l native_hud_snapshot+45,x
    inx
    inx
    cpx #8
    bcc native_panel_copy_stats
    sep #$20
    lda.l players+22
    sta.l native_hud_snapshot+44
    lda.l players+306
    sta.l native_hud_snapshot+53
    lda.l frame
    and #12
    sta.l native_hud_snapshot+54
    rep #$20
    lda #1
native_panel_return:
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
    .dl native_panel_changed_slow
.ENDS

.BASE $C0
.SECTION "native_par_columns_fast" SUPERFREE
; The ROM stores each visible column twice vertically. Fully unrolled
; copies avoid per-tile address arithmetic and source-wrap branches.
native_par_columns:
    php
    phb
    phx
    phy
    rep #$30
    lda 10,s
    sta.b tcc__r0
    lda #0
    sta.b tcc__r1
    sep #$20
    lda #:par_column_map
    pha
    plb
    rep #$20
native_par_fast_loop:
    lda.b tcc__r1
    clc
    adc #4
    lsr a
    tax
    lda.l par_star_col,x
    and #255
    asl a
    tax
    lda.l par_lx,x
    sta.b tcc__r2
    and #$007c             ; only bits 2-6 select a star phase
    sta.b tcc__r3
    lda.l par_last_columns,x
    and #$007c
    cmp.b tcc__r3
    bne native_par_fast_changed
    lda.b tcc__r0
    bne native_par_fast_changed
    brl native_par_fast_next
native_par_fast_changed:
    lda.b tcc__r2
    and #7
    xba
    asl a
    asl a
    asl a
    asl a
    sta.b tcc__r4
    lda.b tcc__r1
    xba
    lsr a
    clc
    adc.b tcc__r4
    sta.b tcc__r4
    lda.b tcc__r2
    lsr a
    lsr a
    and #62
    clc
    adc.b tcc__r4
    tax
    lda.b tcc__r1
    asl a
    tay
    lda.l native_star_phases+0,x
    sta.w par_column_map+0,y
    lda.l native_star_phases+2,x
    sta.w par_column_map+64,y
    lda.l native_star_phases+4,x
    sta.w par_column_map+128,y
    lda.l native_star_phases+6,x
    sta.w par_column_map+192,y
    lda.l native_star_phases+8,x
    sta.w par_column_map+256,y
    lda.l native_star_phases+10,x
    sta.w par_column_map+320,y
    lda.l native_star_phases+12,x
    sta.w par_column_map+384,y
    lda.l native_star_phases+14,x
    sta.w par_column_map+448,y
    lda.l native_star_phases+16,x
    sta.w par_column_map+512,y
    lda.l native_star_phases+18,x
    sta.w par_column_map+576,y
    lda.l native_star_phases+20,x
    sta.w par_column_map+640,y
    lda.l native_star_phases+22,x
    sta.w par_column_map+704,y
    lda.l native_star_phases+24,x
    sta.w par_column_map+768,y
    lda.l native_star_phases+26,x
    sta.w par_column_map+832,y
    lda.l native_star_phases+28,x
    sta.w par_column_map+896,y
    lda.l native_star_phases+30,x
    sta.w par_column_map+960,y
    lda.l native_star_phases+32,x
    sta.w par_column_map+1024,y
    lda.l native_star_phases+34,x
    sta.w par_column_map+1088,y
    lda.l native_star_phases+36,x
    sta.w par_column_map+1152,y
    lda.l native_star_phases+38,x
    sta.w par_column_map+1216,y
    lda.l native_star_phases+40,x
    sta.w par_column_map+1280,y
    lda.l native_star_phases+42,x
    sta.w par_column_map+1344,y
    lda.l native_star_phases+44,x
    sta.w par_column_map+1408,y
    lda.l native_star_phases+46,x
    sta.w par_column_map+1472,y
    lda.l native_star_phases+48,x
    sta.w par_column_map+1536,y
    lda.l native_star_phases+50,x
    sta.w par_column_map+1600,y
    lda.l native_star_phases+52,x
    sta.w par_column_map+1664,y
    lda.l native_star_phases+54,x
    sta.w par_column_map+1728,y
    lda.l native_star_phases+56,x
    sta.w par_column_map+1792,y
    lda.l native_star_phases+58,x
    sta.w par_column_map+1856,y
    lda.l native_star_phases+60,x
    sta.w par_column_map+1920,y
    lda.l native_star_phases+62,x
    sta.w par_column_map+1984,y
native_par_fast_next:
    inc.b tcc__r1
    lda.b tcc__r1
    cmp #32
    bcs +
    brl native_par_fast_loop
+   lda.l queue_count
    cmp #512
    bcs native_par_fast_overflow
    asl a
    tax
    lda #par_column_map
    sta.l queue_off,x
    lda #($8000 | :par_column_map)
    sta.l queue_bank,x
    lda #$5000
    sta.l queue_dest,x
    lda #2048
    sta.l queue_size,x
    clc
    adc.l queue_total
    cmp #30001
    bcs native_par_fast_overflow
    sta.l queue_total
    lda.l queue_count
    inc a
    sta.l queue_count
    bra native_par_fast_done
native_par_fast_overflow:
    lda.l native_dma_overflow
    inc a
    sta.l native_dma_overflow
native_par_fast_done:
    ply
    plx
    plb
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_enemy_draw" SUPERFREE
native_enemy_draw_small:
    php
    phb
    phx
    phy
    rep #$30
    lda 14,s
    bne +
    brl native_enemy_small_return
+   tay
    asl a
    asl a
    clc
    adc 14,s
    asl a
    asl a
    asl a
    clc
    adc 10,s
    pha
    lda 12,s
    pha
    lda 20,s
    asl a
    asl a
    clc
    adc 20,s
    asl a
    asl a
    asl a
    clc
    adc 14,s
    tax
    stx.b tcc__r4
    sty.b tcc__r5
native_enemy_small_loop:
    lda.b tcc__r4
    cmp 3,s
    bne +
    lda 1,s
    sta.b tcc__r4
+   ldx.b tcc__r4
    lda.l $7e0000,x
    and #255
    bne +
    brl native_enemy_small_next
+   lda.l $7e000c,x
    bne +
    brl native_enemy_small_next
+   lda.l $7e0004,x
    cmp #17
    bcs +
    brl native_enemy_small_next
+   cmp #288
    bcc +
    brl native_enemy_small_next
+   lda.l $7e0006,x
    clc
    adc #15
    cmp #239
    bcc +
    brl native_enemy_small_next
+   lda.l $7e000b,x
    and #15
    asl a
    tax
    lda.l native_colour_key,x
    sta.b tcc__r0
    ldx.b tcc__r4
    lda.l $7e000c,x
    and #2047
    ora.b tcc__r0
    sta.b tcc__r0
    lda.b tcc__r0
    tax
    sep #$20
    lda.l native_sprite_hint,x
    and #255
    bne +
    rep #$20
    brl native_enemy_small_fallback
+   dec a
    rep #$20
    and #255
    asl a
    tax
    lda.l native_spr_stamp
    sta.l native_small_used,x
    lda.l native_small_attributes,x
    sta.b tcc__r3
    ldx.b tcc__r4
    lda.l $7e0004,x
    sec
    sbc #32
    sta.b tcc__r1
    lda.l $7e0006,x
    sta.b tcc__r2
    lda.l native_spr_count
    cmp #128
    bcc +
    brl native_enemy_small_fallback
+
    asl a
    asl a
    sta.b tcc__r0
    lda.l native_spr_count
    inc a
    sta.l native_spr_count
    ldx.b tcc__r0
    sep #$20
    lda.b tcc__r1
    sta.l oamMemory,x
    lda.b tcc__r2
    sta.l oamMemory+1,x
    rep #$20
    lda.b tcc__r3
    sta.l oamMemory+2,x
    lda.b tcc__r1
    and #$0100
    bne +
    brl native_enemy_small_next
+   lda.b tcc__r0
    and #12
    inc a
    tax
    lda.l native_obj_mask,x
    and #255
    sta.b tcc__r1
    lda.b tcc__r0
    lsr a
    lsr a
    lsr a
    lsr a
    tax
    sep #$20
    lda.b tcc__r1
    ora.l oamMemory+512,x
    sta.l oamMemory+512,x
    rep #$20
    brl native_enemy_small_next
native_enemy_small_fallback:
    lda.b tcc__r4
    pha
    lda.b tcc__r5
    pha
    ldx.b tcc__r4
    phx
    sep #$20
    lda #0
    pha
    rep #$20
    lda.l $7e0006,x
    pha
    lda.l $7e0004,x
    pha
    sep #$20
    lda.l $7e000b,x
    pha
    rep #$20
    lda.l $7e000c,x
    pha
    jsl spr_16
    rep #$30
    tsc
    clc
    adc #8
    tcs
    plx
    pla
    sta.b tcc__r5
    pla
    sta.b tcc__r4
native_enemy_small_next:
    lda.b tcc__r4
    clc
    adc #40
    sta.b tcc__r4
    dec.b tcc__r5
    beq +
    brl native_enemy_small_loop
+   pla
    pla
native_enemy_small_return:
    ply
    plx
    plb
    plp
    rtl
native_enemy_draw_big:
    php
    phx
    phy
    rep #$30
    lda 9,s
    jsr native_enemy_big_body
    ply
    plx
    plp
    rtl
; A = big slot index (0..8). Draws directly into OAM on cache hits.
native_enemy_big_body:
    sta.b tcc__r1
    asl a
    asl a
    clc
    adc.b tcc__r1
    asl a
    asl a
    asl a
    tax
    stx.b tcc__r10
    lda.l en_big,x
    and #255
    bne +
    brl native_enemy_big_done
+
    lda.l en_big+12,x
    bne +
    brl native_enemy_big_done
+
    lda.l en_big+4,x
    bne +
    brl native_enemy_big_done
+
    cmp #288
    bcc +
    brl native_enemy_big_done
+
    lda.l en_big+6,x
    clc
    adc #31
    cmp #255
    bcc +
    brl native_enemy_big_done
+
    lda.l native_spr_count
    cmp #128
    bcc +
    brl native_enemy_big_bail
+
    lda.l en_big+11,x
    and #15
    xba
    asl a
    asl a
    asl a
    sta.b tcc__r0
    lda.l en_big+12,x
    and #2047
    ora.b tcc__r0
    sta.b tcc__r0
    lda.b tcc__r0
    lsr a
    lsr a
    lsr a
    lsr a
    sta.b tcc__r1
    lda.b tcc__r0
    xba
    and #$00ff
    eor.b tcc__r1
    eor.b tcc__r0
    and #4095
    sta.b tcc__r9
    tax
    lda.l native_big_hint,x
    and #255
    bne +
    brl native_enemy_big_bail
+
    dec a
    asl a
    tax
    lda.l native_big_keys,x
    cmp.b tcc__r0
    beq +
    brl native_enemy_big_bail
+
    stx.b tcc__r5
    lda.b tcc__r9
    tax
    lda.b tcc__r5
    lsr a
    inc a
    sep #$20
    sta.l native_big_hint,x
    rep #$20
    ldx.b tcc__r5
    lda.l native_spr_stamp
    sta.l native_big_used,x
    lda.l native_big_attributes,x
    sta.b tcc__r3
    ldx.b tcc__r10
    lda.l en_big+4,x
    sec
    sbc #32
    sta.b tcc__r1
    lda.l en_big+6,x
    sta.b tcc__r2
    lda.l native_spr_count
    asl a
    asl a
    sta.b tcc__r4
    lda.l native_spr_count
    inc a
    sta.l native_spr_count
    ldx.b tcc__r4
    lda.b tcc__r1
    sep #$20
    sta.l oamMemory,x
    lda.b tcc__r2
    sta.l oamMemory+1,x
    rep #$20
    lda.b tcc__r3
    sta.l oamMemory+2,x
    lda.b tcc__r4
    and #12
    clc
    adc #2
    tax
    lda.b tcc__r1
    and #$0100
    beq +
    inx
+   lda.l native_obj_mask,x
    and #255
    sta.b tcc__r0
    lda.b tcc__r4
    lsr a
    lsr a
    lsr a
    lsr a
    tax
    sep #$20
    lda.b tcc__r0
    ora.l oamMemory+512,x
    sta.l oamMemory+512,x
    rep #$20
native_enemy_big_done:
    rts
native_enemy_big_bail:
    ldx.b tcc__r10
    sep #$20
    lda #0
    pha
    rep #$20
    lda.l en_big+6,x
    pha
    lda.l en_big+4,x
    pha
    sep #$20
    lda.l en_big+11,x
    pha
    rep #$20
    lda.l en_big+12,x
    pha
    jsl spr_32
    rep #$30
    tsc
    clc
    adc #8
    tcs
    rts
; Native enemies_draw(): same draw order as C, avoiding its loop overhead and
; skipping fx_draw when there are no live effects.
enemies_draw:
    php
    phx
    phy
    rep #$30
    lda.l en_dbg_nodraw
    and #255
    beq +
    brl native_edraw_done
+
    sep #$20
    lda.l native_n_live
    sta.b tcc__r0
    lda.l native_n_live+1
    asl a
    clc
    adc.b tcc__r0
    sta.b tcc__r0
    lda.l native_n_live+2
    clc
    adc.b tcc__r0
    rep #$20
    and #255
    cmp #18
    bcc native_edraw_rot0
    beq native_edraw_rot0
    jsl native_enemy_bands
    rep #$30
    lda.b tcc__r0
    and #255
    beq native_edraw_rot0
    lda.l frame
    bra native_edraw_rot_set
native_edraw_rot0:
    lda #0
native_edraw_rot_set:
    sta.l native_edraw_rot
    ; small pool
    lda.l native_n_live
    and #255
    beq native_edraw_after_small
    lda.l native_edraw_rot
    and #15
    pha
    lda #16
    pha
    pea :en_small
    pea en_small+0
    jsl native_enemy_draw_small
    rep #$30
    tsa
    clc
    adc #8
    tas
native_edraw_after_small:
    lda.l native_fx_live
    beq native_edraw_after_fx
    jsl fx_draw
    rep #$30
native_edraw_after_fx:
    lda.l native_n_live+1
    and #255
    beq native_edraw_after_big
    lda.l native_edraw_rot
    and #7
    cmp #7
    bne +
    lda #0
+
    sta.l native_edraw_r7
    lda #7
    sta.l native_edraw_k
native_edraw_big_loop:
    lda.l native_edraw_r7
    tax
    lda.l native_edraw_order,x
    and #255
    jsr native_enemy_big_body
    lda.l native_edraw_r7
    inc a
    cmp #7
    bcc +
    lda #0
+
    sta.l native_edraw_r7
    lda.l native_edraw_k
    dec a
    sta.l native_edraw_k
    bne native_edraw_big_loop
native_edraw_after_big:
    lda.l native_n_live+2
    and #255
    beq native_edraw_after_item
    lda.l native_edraw_rot
    and #7
    pha
    lda #8
    pha
    pea :en_item
    pea en_item+0
    jsl native_enemy_draw_small
    rep #$30
    tsa
    clc
    adc #8
    tas
native_edraw_after_item:
    lda.l native_n_live+1
    and #255
    beq native_edraw_after_bigs
    lda #2
    jsr native_enemy_big_body
    lda #3
    jsr native_enemy_big_body
native_edraw_after_bigs:
    lda #0
    sta.l en_prof_draw
native_edraw_done:
    ply
    plx
    plp
    rtl
native_edraw_order:
    .db 0,1,4,5,6,7,8

    .dl native_enemy_draw_small_slow,native_enemy_draw_big_slow
.ENDS

.BASE $C0
.SECTION "native_fill" SUPERFREE
; Bank-contained C buffers, arbitrary byte value/count, including odd sizes.
; Eight word stores replace the SDK's byte-at-a-time clearing loop.
native_memset:
    php
    phb
    phx
    phy
    rep #$30
    lda 14,s
    and #255
    sta.b tcc__r2
    xba
    ora.b tcc__r2
    sta.b tcc__r2
    lda 10,s
    tax
    lda 16,s
    tay
    sep #$20
    lda 12,s
    pha
    plb
    rep #$20
native_fill_blocks:
    cpy #16
    bcc native_fill_words
    lda.b tcc__r2
    sta.w 0,x
    sta.w 2,x
    sta.w 4,x
    sta.w 6,x
    sta.w 8,x
    sta.w 10,x
    sta.w 12,x
    sta.w 14,x
    txa
    clc
    adc #16
    tax
    tya
    sec
    sbc #16
    tay
    bra native_fill_blocks
native_fill_words:
    cpy #2
    bcc native_fill_odd
    lda.b tcc__r2
    sta.w 0,x
    inx
    inx
    dey
    dey
    bra native_fill_words
native_fill_odd:
    cpy #0
    beq native_fill_return
    lda.b tcc__r2
    sep #$20
    sta.w 0,x
    rep #$20
native_fill_return:
    lda 10,s
    sta.b tcc__r0
    lda 12,s
    sta.b tcc__r0h
    ply
    plx
    plb
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_bg_entry" SUPERFREE
native_bg_entry:
    php
    phx
    phy
    rep #$30
    lda.l native_bg_frame_fallback
    bne native_bg_entry_fallback
    lda 9,s
    and #127
    sec
    sbc.l native_zone_rect
    bcc native_bg_entry_outside
    cmp.l native_zone_rect+4
    bcs native_bg_entry_outside
    sta.b tcc__r0
    lda 11,s
    and #127
    sec
    sbc.l native_zone_rect+2
    bcc native_bg_entry_outside
    cmp.l native_zone_rect+6
    bcs native_bg_entry_outside
    sta.b tcc__r2
    lda.l native_zone_rect+4
    sep #$20
    sta.l $004202
    lda.b tcc__r2
    sta.l $004203
    rep #$20
    ; Far-pointer loads provide more than the multiplier's eight-cycle delay.
    lda.l native_zone_map
    sta.b tcc__r1
    lda.l native_zone_map+2
    sta.b tcc__r1h
    lda.l $004216
    clc
    adc.b tcc__r0
    asl a
    tay
    lda [tcc__r1],y
    bra native_bg_entry_return
native_bg_entry_outside:
    lda #$ffff
native_bg_entry_return:
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
native_bg_entry_fallback:
    ply
    plx
    plp
    jml native_bg_entry_slow
    .dl native_bg_entry_slow
.ENDS

.BASE $C0
.SECTION "native_bg_slot" SUPERFREE
; Strict first-wins LRU, including stamp wrap and all-currently-pinned cases.
; Bit 15 tags a newly assigned slot; the C loader queues its ROM pattern.
native_bg_slot:
    php
    phx
    phy
    rep #$30
    lda 9,s
    cmp #1024
    bcc +
    brl native_bg_slot_none
+
    sta.b tcc__r0
    tax
    lda.l native_meta_slot,x
    and #255
    beq native_bg_slot_miss
    dec a
    asl a
    tax
    lda.l native_bg_stamp
    sta.l native_bg_used,x
    txa
    lsr a
    brl native_bg_slot_return
native_bg_slot_miss:
    sep #$20
    lda.l native_bg_native_mode
    rep #$20
    beq native_bg_slot_lru
    lda.l native_bg_stamp
    sta.b tcc__r3
    lda.l native_bg_next_slot
    and #$fffe             ; even word index into the 47-slot tables
    cmp #94
    bcc +
    lda #0                 ; uninitialised or stale: restart the scan
+   tax
    lda #47
    sta.b tcc__r1
native_bg_slot_free_scan:
    lda.l native_bg_vis_count,x
    beq native_bg_slot_free_found
    inx
    inx
    cpx #94
    bcc +
    ldx #0
+
    dec.b tcc__r1
    bne native_bg_slot_free_scan
    lda #$ffff
    brl native_bg_slot_return
native_bg_slot_free_found:
    stx.b tcc__r2
    bra native_bg_slot_selected
native_bg_slot_lru:
    lda.l native_bg_stamp
    sta.b tcc__r3
    lda #0
    sta.b tcc__r1
    sta.b tcc__r2
    ldx #0
native_bg_slot_scan:
    lda.l native_bg_vis_count,x
    beq +
    bra native_bg_slot_next
+
    lda.l native_bg_keys,x
    cmp #$ffff
    beq native_bg_slot_empty
    lda.b tcc__r3
    sec
    sbc.l native_bg_used,x
    bra native_bg_slot_age
native_bg_slot_empty:
    lda #$ffff
native_bg_slot_age:
    cmp.b tcc__r1
    bcc native_bg_slot_next
    beq native_bg_slot_next
    sta.b tcc__r1
    stx.b tcc__r2
    cmp #$ffff
    beq native_bg_slot_selected
native_bg_slot_next:
    inx
    inx
    cpx #94
    bcc native_bg_slot_scan
    lda.b tcc__r1
    beq native_bg_slot_none
native_bg_slot_selected:
    lda.b tcc__r1
    beq native_bg_slot_none
    ldx.b tcc__r2
    lda.l native_bg_keys,x
    cmp #$ffff
    beq native_bg_slot_assign
    tax
    sep #$20
    lda #0
    sta.l native_meta_slot,x
    rep #$20
native_bg_slot_assign:
    ldx.b tcc__r2
    lda.b tcc__r0
    sta.l native_bg_keys,x
    lda.b tcc__r3
    sta.l native_bg_used,x
    txa
    lsr a
    inc a
    ldx.b tcc__r0
    sep #$20
    sta.l native_meta_slot,x
    rep #$20
    ldx.b tcc__r2
    inx
    inx
    cpx #94
    bcc +
    ldx #0
+
    txa
    sta.l native_bg_next_slot
    lda.l native_bg_misses
    inc a
    sta.l native_bg_misses
    lda.b tcc__r2
    lsr a
    ora #$8000
    bra native_bg_slot_return
native_bg_slot_none:
    lda #$ffff
native_bg_slot_return:
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_enemy_show" SUPERFREE
; Resolve only display/GOTO steps. Native behaviours, kill and malformed
; control chains remain with the original dispatcher, without partial writes.
native_enemy_show:
    php
    phx
    phy
    rep #$30
    lda 9,s
    sta.b tcc__r1
    lda 11,s
    sta.b tcc__r1h
    lda 13,s
    sta.b tcc__r2
    lda #32
    sta.b tcc__r3
native_enemy_show_find:
    lda.b tcc__r2
    asl a
    sta.b tcc__r0
    asl a
    clc
    adc.b tcc__r0
    clc
    adc #en_mot
    sta.b tcc__r4
    lda #:en_mot
    sta.b tcc__r4h
    ldy #0
    lda [tcc__r4],y
    sta.b tcc__r5
    and #255
    bne native_enemy_show_load
    lda.b tcc__r5
    and #$ff00
    bne native_enemy_show_control
    ldy #4
    lda [tcc__r4],y
    sta.b tcc__r2
    dec.b tcc__r3
    bne native_enemy_show_find
native_enemy_show_control:
    lda #0
    bra native_enemy_show_return
native_enemy_show_load:
    ldy #4
    lda [tcc__r4],y
    ldy #12
    sta [tcc__r1],y
    ldy #2
    lda [tcc__r4],y
    ldy #8
    sta [tcc__r1],y
    lda.b tcc__r5
    ldy #10
    sta [tcc__r1],y
    lda.b tcc__r2
    inc a
    ldy #14
    sta [tcc__r1],y
    sep #$20
    lda #1
    sta.l native_enemy_cont
    rep #$20
    lda #1
native_enemy_show_return:
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_world_collision" SUPERFREE
terrain_solid:
    php
    phx
    phy
    rep #$30
    lda 9,s
    cmp #4096
    bcs native_world_empty
    sta.b tcc__r1
    lda 11,s
    cmp #4096
    bcs native_world_empty
    and #$ff0
    asl a
    sta.b tcc__r0h
    lda.b tcc__r1
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    clc
    adc.b tcc__r0h
    tax
    lda.l terrain,x
    and #255
    sta.b tcc__r0h
    lda.b tcc__r1
    lsr a
    lsr a
    lsr a
    lsr a
    and #7
    tax
    lda.l native_terrain_bits,x
    and #255
    and.b tcc__r0h
    beq native_world_empty
    lda #1
    bra native_world_done
native_world_empty:
    lda #0
native_world_done:
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
    .dl native_terrain_solid_slow
.ENDS

.BASE $C0
.SECTION "native_boss_contacts_state" SUPERFREE
; Called immediately before each boss/projectile update. These routines can
; remove vulnerability during their loop, but never grant it to an immune
; player; the actual contact helper still rechecks every player at the hit.
native_boss_contact_snapshot:
    php
    rep #$30
    lda.l players
    cmp #1
    bne native_boss_contacts_p2
    lda.l players+23
    and #255
    beq native_boss_contacts_yes
native_boss_contacts_p2:
    lda.l players+284
    cmp #1
    bne native_boss_contacts_no
    lda.l players+307
    and #255
    beq native_boss_contacts_yes
native_boss_contacts_no:
    lda #0
    bra native_boss_contacts_store
native_boss_contacts_yes:
    lda #1
native_boss_contacts_store:
    sta.l native_boss_contact_possible
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_players_update" SUPERFREE
; Fast path for players_update(): both pads with no queued test command, no
; combined robot, no weapon owned/selected, both players alive and free of
; terrain collisions (or off). Any other case tail-calls the C reference.
; Scratch: r4 = player offset, r5 = player id during prechecks.
native_players_update:
    php
    phb
    phx
    phy
    rep #$30
    lda.l dbg_player_cmd
    beq +
    brl native_pu_fallback
+   lda.l combined
    and #255
    beq +
    brl native_pu_fallback
+    ldx #0
    ldy #0
    jsr native_pu_check
    bcc +
    brl native_pu_fallback
+   ldx #284
    ldy #1
    jsr native_pu_check
    bcc +
    brl native_pu_fallback
+    ; weapon_select() for an armed-less player with no weapons only clears
    ; the pending X/Y/Z request.
    lda.l players+234
    and #255
    bne +
    brl native_pu_no_req0
+
    sep #$20
    lda #0
    sta.l pad_weapon_req
    rep #$20
native_pu_no_req0:
    lda.l players+518
    and #255
    bne +
    brl native_pu_no_req1
+
    sep #$20
    lda #0
    sta.l pad_weapon_req+1
    rep #$20
native_pu_no_req1:
    ldx #0
    ldy #0
    jsr native_pu_step
    ldx #284
    ldy #1
    jsr native_pu_step
    sep #$20
    lda #0
    sta.l crushed
    rep #$20
    lda.l pad
    and #255
    sep #$20
    sta.l players+236
    rep #$20
    lda.l pad+2
    and #255
    sep #$20
    sta.l players+520
    rep #$20
    ply
    plx
    plb
    plp
    rtl
native_pu_fallback:
    ply
    plx
    plb
    plp
    jml native_update_all_slow

; X = player offset (0 or 284), Y = player id (0 or 1). Carry set = use C.
native_pu_check:
    stx.b tcc__r4
    sty.b tcc__r5
    lda.l players+234,x
    and #255
    bne +
    brl native_pu_not_inplay
+
    lda.l players+15,x
    and #255
    beq +
    brl native_pu_check_fail
+
    lda.l players+17,x
    and #255
    beq +
    brl native_pu_check_fail
+
    lda.l players+18,x
    and #255
    beq +
    brl native_pu_check_fail
+
    lda.l players+19,x
    and #255
    beq +
    brl native_pu_check_fail
+
    lda.l players+20,x
    and #255
    beq +
    brl native_pu_check_fail
+
    lda.l players+21,x
    and #255
    beq +
    brl native_pu_check_fail
+
native_pu_not_inplay:
    lda.l players,x
    bne +
    brl native_pu_check_ok
+
    cmp #1
    beq +
    brl native_pu_check_fail
+
    lda.l players+24,x
    and #255
    beq +
    brl native_pu_check_fail
+
    lda.l players+15,x
    and #255
    beq +
    brl native_pu_check_fail
+
    lda.l players+14,x
    and #255
    bne +
    brl native_pu_check_fail
+
    cmp #4
    bcc +
    brl native_pu_check_fail
+
    dec a
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.b tcc__r1
    ldy.b tcc__r5
    bne +
    brl native_pu_pad1
+
    lda.l pad+2
    brl native_pu_pad_done
native_pu_pad1:
    lda.l pad
native_pu_pad_done:
    and #255
    and #15
    asl a
    clc
    adc.b tcc__r1
    tay
    lda #MOVE_TABLE
    sta.b tcc__r2
    lda #:MOVE_TABLE
    sta.b tcc__r2h
    lda [tcc__r2],y
    sta.b tcc__r0
    lda.b tcc__r0
    and #$00ff
    sta.b tcc__r1
    and #$0080
    bne +
    brl native_pu_dy_pos
+
    lda.b tcc__r1
    ora #$ff00
    sta.b tcc__r1
native_pu_dy_pos:
    lda.b tcc__r0
    xba
    and #$00ff
    sta.b tcc__r2
    and #$0080
    bne +
    brl native_pu_dx_pos
+
    lda.b tcc__r2
    ora #$ff00
    sta.b tcc__r2
native_pu_dx_pos:
    ldx.b tcc__r4
    lda.l players+6,x
    clc
    adc.b tcc__r1
    bpl +
    brl native_pu_ny_min
+
    cmp #16
    bcs +
    brl native_pu_ny_min
+
    cmp #177
    bcc +
    brl native_pu_ny_max
+
    brl native_pu_ny_ok
native_pu_ny_min:
    lda #16
    brl native_pu_ny_ok
native_pu_ny_max:
    lda #176
native_pu_ny_ok:
    sta.b tcc__r3
    lda.l players+4,x
    clc
    adc.b tcc__r2
    bpl +
    brl native_pu_nx_min
+
    cmp #32
    bcs +
    brl native_pu_nx_min
+
    cmp #257
    bcc +
    brl native_pu_nx_max
+
    brl native_pu_nx_ok
native_pu_nx_min:
    lda #32
    brl native_pu_nx_ok
native_pu_nx_max:
    lda #256
native_pu_nx_ok:
    sta.b tcc__r0
    lda.b tcc__r5
    asl a
    tax
    lda.b tcc__r0
    sta.l native_pu_nx,x
    lda.b tcc__r3
    sta.l native_pu_ny,x
    lda.l level+4
    clc
    adc.b tcc__r0
    clc
    adc #112
    sta.b tcc__r1
    lda.l level+6
    clc
    adc.b tcc__r3
    clc
    adc #32
    sta.b tcc__r2
    lda.b tcc__r1
    cmp #4096
    bcc +
    brl native_pu_check_empty
+
    lda.b tcc__r2
    cmp #4096
    bcc +
    brl native_pu_check_empty
+
    and #$ff0
    asl a
    sta.b tcc__r0h
    lda.b tcc__r1
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    clc
    adc.b tcc__r0h
    tax
    lda.l terrain,x
    and #255
    sta.b tcc__r0h
    lda.b tcc__r1
    lsr a
    lsr a
    lsr a
    lsr a
    and #7
    tax
    lda.l native_terrain_bits,x
    and #255
    and.b tcc__r0h
    beq +
    brl native_pu_check_fail
+
native_pu_check_empty:
native_pu_check_ok:
    clc
    rts
native_pu_check_fail:
    sec
    rts

; X = player offset, Y = player id. Both players are eligible (state 0 or 1).
native_pu_step:
    txa
    sta.l native_pu_cur
    lda.l players,x
    bne +
    brl native_pu_step_done
+
    tya
    bne +
    brl native_pu_step_pad1
+
    lda.l pad+2
    brl native_pu_step_pad_done
native_pu_step_pad1:
    lda.l pad
native_pu_step_pad_done:
    and #255
    sta.b tcc__r3
    tya
    asl a
    tax
    lda.l native_pu_nx,x
    sta.b tcc__r0
    lda.l native_pu_ny,x
    sta.b tcc__r1
    lda.l native_pu_cur
    tax
    lda.l players+4,x
    sta.l players+8,x
    lda.l players+6,x
    sta.l players+10,x
    lda.b tcc__r0
    sta.l players+4,x
    lda.b tcc__r1
    sta.l players+6,x
    lda.l players+12,x
    and #255
    bne +
    brl native_pu_face_right
+
    lda #$20
    brl native_pu_body_done
native_pu_face_right:
    lda #$22
native_pu_body_done:
    sta.l players+238,x
    lda.l players+23,x
    and #255
    bne +
    brl native_pu_clear_blink
+
    dec a
    sep #$20
    sta.l players+23,x
    rep #$20
    and #255
    bne +
    brl native_pu_clear_blink
+
    brl native_pu_inv_done
native_pu_clear_blink:
    sep #$20
    lda #0
    sta.l players+281,x
    rep #$20
native_pu_inv_done:
    lda.l level+4
    clc
    adc #120
    sta.l native_probe_x
    lda.l level+6
    clc
    adc #24
    sta.l native_probe_y
    lda.b tcc__r3
    and #$30
    beq +
    brl native_pu_has_fire
+
    sep #$20
    lda #0
    sta.l players+28,x
    rep #$20
    brl native_pu_no_press
native_pu_has_fire:
    lda.l players+28,x
    and #255
    beq +
    brl native_pu_no_press
+
    sep #$20
    lda #1
    sta.l players+28,x
    rep #$20
    lda.b tcc__r3
    and #$10
    bne +
    brl native_pu_press_right
+
    sep #$20
    lda #1
    sta.l players+12,x
    rep #$20
    lda #$20
    brl native_pu_press_body
native_pu_press_right:
    sep #$20
    lda #0
    sta.l players+12,x
    rep #$20
    lda #$22
native_pu_press_body:
    sta.l players+238,x
    lda.l native_pu_cur
    clc
    adc #36
    tax
    ldy #4
native_pu_scan_slot:
    lda.l players+8,x
    and #255
    bne +
    brl native_pu_slot_found
+
    txa
    clc
    adc #22
    tax
    dey
    beq +
    brl native_pu_scan_slot
+
    brl native_pu_fire_done
native_pu_slot_found:
    stx.b tcc__r2
    lda #SR_NORMAL
    sta.b tcc__r1
    lda #:SR_NORMAL
    sta.b tcc__r1h
    lda.l native_pu_cur
    tax
    lda.l players+12,x
    and #255
    beq +
    brl native_pu_rec_left
+
    lda.b tcc__r1
    clc
    adc #10
    sta.b tcc__r1
native_pu_rec_left:
    ldy #4
    lda [tcc__r1],y
    and #$00ff
    sta.b tcc__r3
    and #$0080
    bne +
    brl native_pu_rec_dx
+
    lda.b tcc__r3
    ora #$ff00
    sta.b tcc__r3
native_pu_rec_dx:
    ldy #3
    lda [tcc__r1],y
    and #$00ff
    sta.b tcc__r4
    and #$0080
    bne +
    brl native_pu_rec_dy
+
    lda.b tcc__r4
    ora #$ff00
    sta.b tcc__r4
native_pu_rec_dy:
    lda.l players+4,x
    clc
    adc.b tcc__r3
    sta.b tcc__r5
    lda.l players+6,x
    clc
    adc.b tcc__r4
    sta.b tcc__r0
    ldx.b tcc__r2
    lda.b tcc__r5
    sta.l players,x
    lda.b tcc__r0
    sta.l players+2,x
    ldy #6
    lda [tcc__r1],y
    and #$00ff
    sta.b tcc__r3
    and #$0080
    bne +
    brl native_pu_rec_vx
+
    lda.b tcc__r3
    ora #$ff00
    sta.b tcc__r3
native_pu_rec_vx:
    lda.b tcc__r3
    sta.l players+4,x
    ldy #5
    lda [tcc__r1],y
    and #$00ff
    sta.b tcc__r3
    and #$0080
    bne +
    brl native_pu_rec_vy
+
    lda.b tcc__r3
    ora #$ff00
    sta.b tcc__r3
native_pu_rec_vy:
    lda.b tcc__r3
    sta.l players+6,x
    ldy #7
    lda [tcc__r1],y
    sta.l players+12,x
    ldy #0
    lda [tcc__r1],y
    sta.l players+16,x
    ldy #2
    lda [tcc__r1],y
    sep #$20
    sta.l players+18,x
    rep #$20
    lda #1
    sta.l players+8,x
    lda #$0100
    sta.l players+10,x
    lda #0
    sta.l players+14,x
    sep #$20
    sta.l players+19,x
    sta.l players+20,x
    sta.l players+21,x
    lda #5
    sta.l players+25,x
    sta.l fire_flash
    lda #1
    pha
    rep #$20
    jsl sound_play
    rep #$30
    tsa
    clc
    adc #1
    tas
native_pu_fire_done:
native_pu_no_press:
    sep #$20
    lda #4
    pha
    rep #$20
    pea :players
    lda.l native_pu_cur
    clc
    adc #players
    pha
    jsl native_weapon_linear
    rep #$30
    tsa
    clc
    adc #5
    tas
    lda.l native_pu_cur
    tax
    lda.l players+25,x
    and #255
    bne +
    brl native_pu_no_fire_pose
+
    dec a
    sep #$20
    sta.l players+25,x
    rep #$20
    lda.l players+238,x
    clc
    adc #4
    sta.l players+238,x
native_pu_no_fire_pose:
    lda.l players+6,x
    sta.l players+242,x
    lda.l players+4,x
    clc
    adc #16
    sta.l players+240,x
native_pu_step_done:
    rts
.ENDS

.BASE $C0
.SECTION "native_players_flow" SUPERFREE
; Common gameplay path for players_flow(): game active, each player either
; PS_PLAYING (still in play) or PS_IDLE (P2 not joined, Start not pressed),
; not both idle. Updates best scores and hi_score; anything else uses C.
native_players_flow:
    php
    phb
    phx
    phy
    rep #$30
    lda.l native_game_active
    and #255
    bne +
    brl native_pf_fallback
+   lda.l native_pf
    sta.b tcc__r0
    lda.l native_pf+20
    sta.b tcc__r1
    lda.b tcc__r0
    bne +
    lda.b tcc__r1
    bne +
    brl native_pf_fallback
+
+   lda.b tcc__r0
    beq native_pf_p0_idle
    cmp #3
    beq +
    brl native_pf_fallback
+
    lda.l players+234
    and #255
    bne native_pf_p0_ok
    lda.l players
    bne +
    brl native_pf_fallback
+
    bra native_pf_p0_ok
native_pf_p0_idle:
    lda.l pad+1
    and #$80
    beq +
    brl native_pf_fallback
+
native_pf_p0_ok:
    lda.l native_pf+20
    beq native_pf_p1_idle
    cmp #3
    beq +
    brl native_pf_fallback
+
    lda.l players+518
    and #255
    bne native_pf_p1_ok
    lda.l players+284
    bne +
    brl native_pf_fallback
+
    bra native_pf_p1_ok
native_pf_p1_idle:
    lda.l pad+3
    and #$80
    beq +
    brl native_pf_fallback
+
native_pf_p1_ok:
    lda.l native_pf
    cmp #3
    bne native_pf_p0_best_done
    lda.l players+34
    cmp.l native_pf+18
    bcc native_pf_p0_best_done
    bne native_pf_p0_best_set
    lda.l players+32
    cmp.l native_pf+16
    bcc native_pf_p0_best_done
    beq native_pf_p0_best_done
native_pf_p0_best_set:
    lda.l players+32
    sta.l native_pf+16
    lda.l players+34
    sta.l native_pf+18
native_pf_p0_best_done:
    lda.l native_pf+20
    cmp #3
    bne native_pf_p1_best_done
    lda.l players+318
    cmp.l native_pf+38
    bcc native_pf_p1_best_done
    bne native_pf_p1_best_set
    lda.l players+316
    cmp.l native_pf+36
    bcc native_pf_p1_best_done
    beq native_pf_p1_best_done
native_pf_p1_best_set:
    lda.l players+316
    sta.l native_pf+36
    lda.l players+318
    sta.l native_pf+38
native_pf_p1_best_done:
    ; hi_score = max(hi_score, players[0].score, players[1].score)
    lda.l players+34
    cmp.l hi_score+2
    bcc native_pf_hi0_done
    bne native_pf_hi0_set
    lda.l players+32
    cmp.l hi_score
    bcc native_pf_hi0_done
    beq native_pf_hi0_done
native_pf_hi0_set:
    lda.l players+32
    sta.l hi_score
    lda.l players+34
    sta.l hi_score+2
native_pf_hi0_done:
    lda.l players+318
    cmp.l hi_score+2
    bcc native_pf_hi1_done
    bne native_pf_hi1_set
    lda.l players+316
    cmp.l hi_score
    bcc native_pf_hi1_done
    beq native_pf_hi1_done
native_pf_hi1_set:
    lda.l players+316
    sta.l hi_score
    lda.l players+318
    sta.l hi_score+2
native_pf_hi1_done:
    ply
    plx
    plb
    plp
    rtl
native_pf_fallback:
    ply
    plx
    plb
    plp
    jml native_players_flow_slow
.ENDS

.BASE $C0
.SECTION "native_sboss_draw" SUPERFREE
; Draw the eight 32x32 blocks of a sprite boss from its struct b: on +0,
; type +1, y +2, x +4, colour +9 (asserted by the generated layout).
native_sboss_draw:
    php
    phb
    phx
    phy
    rep #$30
    lda 10,s
    sta.b tcc__r4
    lda 12,s
    sta.b tcc__r4h
    ldy #1
    lda [tcc__r4],y
    and #255
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc #$04a0
    sta.l native_draw_tmp
    ldy #9
    lda [tcc__r4],y
    and #255
    sta.l native_draw_tmp+2
    ldy #4
    lda [tcc__r4],y
    sec
    sbc #96
    sec
    sbc.l boss_shift
    sta.l native_draw_tmp+4
    ldy #2
    lda [tcc__r4],y
    sec
    sbc #16
    sta.l native_draw_tmp+6
    lda #0
    sta.l native_draw_tmp+8
native_sboss_draw_loop:
    lda.l native_draw_tmp+8
    cmp #8
    bcc +
    brl native_sboss_draw_done
+   lda.l native_draw_tmp+8
    lsr a
    lsr a
    sta.b tcc__r0
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc.l native_draw_tmp+6
    sta.b tcc__r3
    lda.l native_draw_tmp+8
    and #3
    sta.b tcc__r1
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc.l native_draw_tmp+4
    sta.b tcc__r2
    lda.b tcc__r0
    asl a
    asl a
    asl a
    asl a
    sta.b tcc__r0
    lda.b tcc__r1
    asl a
    clc
    adc.b tcc__r0
    clc
    adc.l native_draw_tmp
    sta.b tcc__r0
    sep #$20
    lda #0
    pha
    rep #$20
    lda.b tcc__r3
    pha
    lda.b tcc__r2
    pha
    sep #$20
    lda.l native_draw_tmp+2
    pha
    rep #$20
    lda.b tcc__r0
    pha
    jsl spr_32
    rep #$30
    tsa
    clc
    adc #8
    tas
    lda.l native_draw_tmp+8
    inc a
    sta.l native_draw_tmp+8
    brl native_sboss_draw_loop
native_sboss_draw_done:
    ply
    plx
    plb
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_players_draw" SUPERFREE
; Fast path for players_draw(): no merge/split sequence, no combined robot,
; both players off or alive. Handles shots, orbiters, launcher and body.
players_draw:
    php
    phb
    phx
    phy
    rep #$30
    lda.l native_combine_seq
    beq +
    brl native_players_draw_slow_entry
+
    lda.l combined
    and #255
    beq +
    brl native_players_draw_slow_entry
+
    lda.l players
    cmp #2
    bcc +
    brl native_players_draw_slow_entry
+
    lda.l players+284
    cmp #2
    bcc +
    brl native_players_draw_slow_entry
+
    ldx #0
    ldy #0
    jsr native_pd_player
    ldx #284
    ldy #1
    jsr native_pd_player
    ply
    plx
    plb
    plp
    rtl
native_players_draw_slow_entry:
    ply
    plx
    plb
    plp
    jml native_players_draw_slow

; X = player offset (0 or 284), Y = id (0 or 1).
native_pd_player:
    txa
    sta.l native_pd_off
    tya
    sta.l native_pd_id
    lda.l players,x
    bne +
    brl native_pd_player_done
+
    pea :players
    lda.l native_pd_off
    clc
    adc #players
    pha
    jsl native_weapon_shots
    rep #$30
    tsa
    clc
    adc #4
    tas
    lda.l native_pd_off
    tax
    lda.l players+15,x
    and #255
    cmp #1
    bne +
    brl native_pd_bit
+
    cmp #3
    bne +
    brl native_pd_mbl
+
    brl native_pd_body
native_pd_mbl:
    lda.l players+274,x
    and #255
    bne +
    brl native_pd_body
+
    lda.l players+272,x
    sta.b tcc__r2
    lda.l players+268,x
    sta.b tcc__r1
    lda.l players+270,x
    sta.b tcc__r0
    lda.l native_pd_id
    bne +
    brl native_pd_mbl_p1
+
    lda.b tcc__r2
    clc
    adc #$80
    sta.b tcc__r2
    lda #4
    sta.b tcc__r3
    brl native_pd_mbl_go
native_pd_mbl_p1:
    lda #0
    sta.b tcc__r3
native_pd_mbl_go:
    sep #$20
    lda #0
    pha
    rep #$20
    lda.b tcc__r0
    pha
    lda.b tcc__r1
    pha
    sep #$20
    lda.b tcc__r3
    pha
    rep #$20
    lda.b tcc__r2
    pha
    jsl spr_16
    rep #$30
    tsa
    clc
    adc #8
    tas
    brl native_pd_body
native_pd_bit:
    lda.l players+266,x
    and #255
    bne +
    brl native_pd_body
+
    lda.l players+17,x
    and #255
    bne +
    brl native_pd_body
+
    cmp #3
    bcc +
    lda #3
+   sta.l native_pd_k
    lda #0
    sta.l native_pd_k+2
native_pd_bit_loop:
    lda.l native_pd_k+2
    cmp.l native_pd_k
    bcc +
    brl native_pd_body
+
    lda.l native_pd_k+2
    asl a
    clc
    adc.l native_pd_off
    tax
    lda.l players+260,x
    sta.b tcc__r2
    lda.l players+248,x
    sta.b tcc__r1
    lda.l players+254,x
    sta.b tcc__r0
    sep #$20
    lda #0
    pha
    rep #$20
    lda.b tcc__r0
    pha
    lda.b tcc__r1
    pha
    sep #$20
    lda #3
    pha
    rep #$20
    lda.b tcc__r2
    pha
    jsl spr_16
    rep #$30
    tsa
    clc
    adc #8
    tas
    lda.l native_pd_k+2
    inc a
    sta.l native_pd_k+2
    brl native_pd_bit_loop
native_pd_body:
    lda.l native_pd_off
    tax
    lda.l players+24,x
    and #255
    bne +
    brl native_pd_draw_body
+
    and #1
    beq +
    brl native_pd_draw_body
+
    cmp #80
    bcc +
    brl native_pd_draw_body
+
    brl native_pd_player_done
native_pd_draw_body:
    lda.l players+281,x
    and #255
    bne +
    brl native_pd_draw_body2
+
    lda.l players+23,x
    and #4
    beq +
    brl native_pd_player_done
+
native_pd_draw_body2:
    lda.l players+6,x
    sta.b tcc__r0
    lda.l players+4,x
    sta.b tcc__r1
    lda.l native_pd_id
    bne +
    brl native_pd_body_p1
+
    lda.l players+238,x
    clc
    adc #$80
    sta.b tcc__r2
    lda #4
    sta.b tcc__r3
    brl native_pd_body_go
native_pd_body_p1:
    lda.l players+238,x
    sta.b tcc__r2
    lda #0
    sta.b tcc__r3
native_pd_body_go:
    sep #$20
    lda #0
    pha
    rep #$20
    lda.b tcc__r0
    pha
    lda.b tcc__r1
    pha
    sep #$20
    lda.b tcc__r3
    pha
    rep #$20
    lda.b tcc__r2
    pha
    jsl spr_32
    rep #$30
    tsa
    clc
    adc #8
    tas
native_pd_player_done:
    rts
.ENDS

.BASE $C0
.SECTION "native_game_panel_fast" SUPERFREE
; Common gameplay panel path: simple player states, panel_valid, unchanged hi
; and boss bars. Probe the HUD snapshot; unchanged frames return without the C
; wrappers, changed frames let hud_panel() do its normal update.
native_game_panel_fast:
    php
    phb
    phx
    phy
    rep #$30
    lda.l native_game_active
    and #255
    bne +
    brl native_gp_not_fast
+
    lda.l native_pf
    sta.b tcc__r1
    lda.l native_pf+20
    sta.b tcc__r2
    lda.b tcc__r1
    beq +
    cmp #3
    beq +
    brl native_gp_not_fast
+
+   lda.b tcc__r2
    beq +
    cmp #3
    beq +
    brl native_gp_not_fast
+
+   lda.b tcc__r1
    and #255
    sta.b tcc__r3
    lda.l native_panel_st
    and #255
    cmp.b tcc__r3
    beq +
    brl native_gp_not_fast
+
    lda.b tcc__r2
    and #255
    sta.b tcc__r3
    lda.l native_panel_st
    xba
    and #255
    cmp.b tcc__r3
    beq +
    brl native_gp_not_fast
+
    lda.l native_panel_valid
    and #255
    bne +
    brl native_gp_not_fast
+
    lda.l native_panel_hp+4
    cmp.l hi_score
    beq +
    brl native_gp_not_fast
+
    lda.l native_panel_hp+6
    cmp.l hi_score+2
    beq +
    brl native_gp_not_fast
+
    lda.l boss_hud
    and #255
    bne +
    brl native_gp_no_bars
+
    lda.l boss_hud+1
    and #255
    brl native_gp_bars_ready
native_gp_no_bars:
    lda #0
native_gp_bars_ready:
    sta.b tcc__r3
    lda.l native_panel_hp+8
    and #255
    cmp.b tcc__r3
    beq +
    brl native_gp_not_fast
+
    ; hud_panel() runs native_panel_probe itself; probing here first would
    ; consume the change (the probe refreshes its snapshot) and the score
    ; and other panel updates would never be drawn.
    pea :native_panel_hp
    lda #native_panel_hp
    pha
    jsl hud_panel
    rep #$30
    tsa
    clc
    adc #4
    tas
native_gp_handled:
    lda #1
    sta.b tcc__r0
    ply
    plx
    plb
    plp
    rtl
native_gp_not_fast:
    lda #0
    sta.b tcc__r0
    ply
    plx
    plb
    plp
    rtl
.ENDS

.BASE $C0
.SECTION "native_enemies_update" SUPERFREE
; Fast path for enemies_update(): scroll delta, periodic target pick, shot
; snapshot, native pools, fx_update and the 3-frame RNG step. DBG spawn and
; frozen world retain the C wrapper.
enemies_update:
    lda.l native_combine_seq
    beq +
    rtl
+   lda.l en_dbg_spawn
    beq +
    jml native_enemies_update_slow
+   php
    phb
    phx
    phy
    rep #$30
    lda.l level+4
    sec
    sbc.l native_en_last_sx
    and #$0fff
    sta.b tcc__r0
    cmp #$0800
    bcc +
    sec
    sbc #$1000
    sta.b tcc__r0
+   lda.l level+6
    sec
    sbc.l native_en_last_sy
    and #$0fff
    sta.b tcc__r1
    cmp #$0800
    bcc +
    sec
    sbc #$1000
    sta.b tcc__r1
+   lda.b tcc__r0
    inc a
    cmp #3
    bcs native_eu_jump
    lda.b tcc__r1
    inc a
    cmp #3
    bcs native_eu_jump
    sep #$20
    lda.b tcc__r0
    sta.l en_scroll_dx
    lda.b tcc__r1
    sta.l en_scroll_dy
    rep #$20
    bra native_eu_scroll_done
native_eu_jump:
    lda.l frame
    and #1
    beq native_eu_jump_zero
    sep #$20
    lda.l native_en_last_dir_x
    sta.l en_scroll_dx
    lda.l native_en_last_dir_y
    sta.l en_scroll_dy
    rep #$20
    bra native_eu_scroll_done
native_eu_jump_zero:
    sep #$20
    lda #0
    sta.l en_scroll_dx
    sta.l en_scroll_dy
    rep #$20
native_eu_scroll_done:
    lda.l level+4
    sta.l native_en_last_sx
    lda.l level+6
    sta.l native_en_last_sy
    sep #$20
    lda.l level+8
    sta.l native_en_last_dir_x
    lda.l level+9
    sta.l native_en_last_dir_y
    rep #$20
    lda.l en_target_tick
    and #255
    inc a
    sta.b tcc__r0
    sep #$20
    lda.b tcc__r0
    sta.l en_target_tick
    rep #$20
    lda.b tcc__r0
    and #7
    bne native_eu_target_done
    jsl native_choose_target_due
    rep #$30
native_eu_target_done:
    jsl native_collect_shots
    rep #$30
    lda.l native_n_live
    and #255
    beq native_eu_after_small
    sep #$20
    lda #0
    pha
    rep #$20
    lda #16
    pha
    pea :en_small
    lda #en_small
    pha
    jsl native_enemy_pool
    rep #$30
    tsa
    clc
    adc #7
    tas
native_eu_after_small:
    lda.l native_n_live+1
    and #255
    beq native_eu_after_big
    sep #$20
    lda #1
    pha
    rep #$20
    lda #9
    pha
    pea :en_big
    lda #en_big
    pha
    jsl native_enemy_pool
    rep #$30
    tsa
    clc
    adc #7
    tas
native_eu_after_big:
    lda.l native_n_live+2
    and #255
    beq native_eu_after_item
    sep #$20
    lda #0
    pha
    rep #$20
    lda #8
    pha
    pea :en_item
    lda #en_item
    pha
    jsl native_enemy_pool
    rep #$30
    tsa
    clc
    adc #7
    tas
native_eu_after_item:
    lda.l native_fx_live
    beq native_eu_after_fx
    jsl fx_update
    rep #$30
native_eu_after_fx:
    lda.l en_rng_div
    and #255
    inc a
    sta.b tcc__r0
    sep #$20
    lda.b tcc__r0
    sta.l en_rng_div
    rep #$20
    lda.b tcc__r0
    cmp #3
    bcs native_eu_rng_run
    brl native_eu_done
native_eu_rng_run:
    sep #$20
    lda #0
    sta.l en_rng_div
    lda.l en_rng
    inc a
    sta.l en_rng
    rep #$20
    lda #1
    sta.b tcc__r0
    ldx #0
native_eu_rng_loop:
    lda.l en_rnd,x
    and #255
    clc
    adc.l native_eu_add,x
    and #255
    clc
    adc.b tcc__r0
    and #255
    sta.b tcc__r0
    sep #$20
    lda.b tcc__r0
    sta.l en_rnd,x
    rep #$20
    inx
    cpx #7
    bcc native_eu_rng_loop
native_eu_done:
    ply
    plx
    plb
    plp
    rtl
native_eu_add:
    .db 3,5,7,11,13,17,19,0
.ENDS

.BASE $00
.RAMSECTION "native_bg_scratch" BANK $7f SLOT 3 KEEP
native_bg_arg_x0 dsb 2
native_bg_arg_y0 dsb 2
native_bg_arg_lx dsb 2
native_bg_arg_ly dsb 2
native_bg_arg_full dsb 2
native_bg_pin_x dsb 2
native_bg_pin_y dsb 2
native_bg_pin_xend dsb 2
native_bg_pin_yend dsb 2
native_bg_cx dsb 2
native_bg_cy dsb 2
native_bg_ce dsb 2
native_bg_cmeta dsb 2
native_bg_cslot dsb 2
native_bg_ctmpl_l dsb 2
native_bg_ctmpl_h dsb 2
native_bg_cindex dsb 2
native_bg_q_src dsb 2
native_bg_q_bank dsb 2
native_bg_q_dest dsb 2
native_bg_q_bytes dsb 2
native_bg_q_vmain dsb 2
native_bg_w_x dsb 2
native_bg_w_y dsb 2
native_bg_w_xend dsb 2
native_bg_w_yend dsb 2
native_bg_w_px0 dsb 2
native_bg_w_py0 dsb 2
native_bg_w_row dsb 2
native_bg_w_py dsb 2
native_bg_w_px dsb 2
native_bg_w_rem dsb 2
native_bg_w_len dsb 2
native_bg_w_off dsb 2
native_bg_w_avail dsb 2
native_bg_w_idx dsb 2
native_bg_w_col dsb 2
native_bg_w_halfbase dsb 2
native_bg_w_coloff dsb 2
native_bg_w_tmp_off dsb 2
native_bg_row_y dsb 2
native_bg_col_x dsb 2
native_bg_t2 dsb 2
native_bg_t3 dsb 2
native_bg_save_valid dsb 2
native_bg_cell_mapx dsb 2
native_bg_row_base dsb 2
native_bg_row_off dsb 2
native_bg_row_valid dsb 2
native_bg_col_off dsb 2
native_bg_col_valid dsb 2
native_bg_col_mapbase dsb 2
native_bg_rem_x dsb 2
native_bg_rem_y dsb 2
native_ai_e_low dsb 2
native_ai_e_hi dsb 2
native_ai_v dsb 2
native_ai_tx dsb 2
native_boss_pf_count dsb 2
native_sprite_src dsb 4
native_sprite_t dsb 2
native_sprite_slot dsb 2
native_sprite_key dsb 2
native_sprite_bslot dsb 2
native_sp_ev0 dsb 2
native_sp_kind dsb 2
native_sp_count dsb 2
native_sp_first dsb 2
native_sp_arg dsb 2
native_sp_i dsb 2
native_sp_j dsb 2
native_sp_align dsb 2
native_sp_ref dsb 2
native_sp_pool dsb 2
native_sp_init_low dsb 2
native_sp_init_high dsb 2
native_sp_e_low dsb 2
native_sp_e_high dsb 2
native_edraw_rot dsb 2
native_edraw_r7 dsb 2
native_edraw_k dsb 2
native_bg_save_flip dsb 2
native_bg_save_block dsb 2
native_bg_next_slot dsb 2
native_bg_full_pybase dsb 2
native_bg_full_row_off dsb 2
native_bg_full_row_valid dsb 2
.ENDS

.BASE $C0
.SECTION "native_bg_render" SUPERFREE
; Native renderer for the plain stage zone (no animation frames or home
; variant). Keeps the existing map shadow and expands metatiles in place.
native_bg_render_fast:
    php
    phb
    phx
    phy
    rep #$30
    pea $7e7e
    plb
    plb
    sep #$20
    lda #1
    sta.l native_bg_native_mode
    rep #$20
    lda.l native_bg_arg_full
    beq +
    brl native_bg_render_do_full
+
    ; partial update: new column first, then new row (skip shared corner).
    lda.l bg_partial_updates   ; keep the C counter valid for the fast path too
    inc a
    sta.l bg_partial_updates
    lda.l native_bg_arg_x0
    cmp.l native_bg_arg_lx
    beq native_bg_render_partial_row
    bcc native_bg_render_col_keep
    clc
    adc #8
native_bg_render_col_keep:
    sta.l native_bg_col_x
    jsr native_bg_unpin_col
    jsr native_bg_render_col_pass
    jsr native_bg_queue_col
native_bg_render_partial_row:
    lda.l native_bg_arg_y0
    cmp.l native_bg_arg_ly
    bne +
    brl native_bg_render_done
+
    bcc native_bg_render_row_keep
    clc
    adc #7
native_bg_render_row_keep:
    sta.l native_bg_row_y
    jsr native_bg_unpin_row
    jsr native_bg_render_row_pass
    jsr native_bg_queue_row
    brl native_bg_render_done

native_bg_render_do_full:
    ldx #0
    lda #0
-
    sta.l native_bg_vis_count,x
    inx
    inx
    cpx #94
    bcc -
    lda.l native_bg_arg_y0
    sta.l native_bg_w_y
    clc
    adc #8
    sta.l native_bg_w_yend
native_bg_render_full_y:
    ; Map row base for this cell row: (((cy*4)&31)*64).
    lda.l native_bg_w_y
    asl a
    asl a
    and #31
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.l native_bg_full_pybase
    ; Zone row offset: ((y&127)-zone_y0)*zone_w.
    lda.l native_bg_w_y
    and #127
    sec
    sbc.l native_zone_rect+2
    bcs +
    lda #0
    sta.l native_bg_full_row_valid
    bra native_bg_full_row_ready
+
    cmp.l native_zone_rect+6
    bcs +
    sta.b tcc__r3
    lda.l native_zone_rect+4
    sep #$20
    sta.l $004202
    lda.b tcc__r3
    sta.l $004203
    rep #$20
    lda.l $004216          ; entry index; doubled once after adding x below
    sta.l native_bg_full_row_off
    lda #1
    sta.l native_bg_full_row_valid
    bra native_bg_full_row_ready
+
    lda #0
    sta.l native_bg_full_row_valid
native_bg_full_row_ready:
    lda.l native_bg_arg_x0
    sta.l native_bg_w_x
    clc
    adc #9
    sta.l native_bg_w_xend
native_bg_render_full_x:
    ; Map byte offset for cell (w_x,w_y).
    lda.l native_bg_w_x
    asl a
    asl a
    and #63
    sta.b tcc__r4
    and #32
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc.l native_bg_full_pybase
    sta.b tcc__r0
    lda.b tcc__r4
    and #31
    asl a
    clc
    adc.b tcc__r0
    sta.l native_bg_cell_mapx
    ; Look up zone entry with the precomputed row offset.
    lda.l native_bg_full_row_valid
    beq native_bg_full_blank
    lda.l native_bg_w_x
    and #127
    sec
    sbc.l native_zone_rect
    bcc native_bg_full_blank
    cmp.l native_zone_rect+4
    bcs native_bg_full_blank
    clc
    adc.l native_bg_full_row_off
    asl a
    tay
    lda.l native_zone_map
    sta.b tcc__r1
    lda.l native_zone_map+2
    sta.b tcc__r1h
    lda [tcc__r1],y
    sta.b tcc__r4
    bra native_bg_full_cell
native_bg_full_blank:
    lda #$ffff
    sta.b tcc__r4
native_bg_full_cell:
    jsr native_bg_cell_from_entry
    lda.l native_bg_w_x
    inc a
    sta.l native_bg_w_x
    cmp.l native_bg_w_xend
    bcs +
    brl native_bg_render_full_x
+
    lda.l native_bg_w_y
    inc a
    sta.l native_bg_w_y
    cmp.l native_bg_w_yend
    bcs +
    brl native_bg_render_full_y
+
    ; Refresh the whole shadow map in the same two halves as native_copy.
    lda #native_bg_map
    sta.l native_bg_q_src
    lda #:native_bg_map
    ora #$8000
    sta.l native_bg_q_vmain
    lda #$3800
    sta.l native_bg_q_dest
    lda #2048
    sta.l native_bg_q_bytes
    jsr native_bg_enqueue
    lda #(native_bg_map+2048)
    sta.l native_bg_q_src
    lda #$3c00
    sta.l native_bg_q_dest
    lda #2048
    sta.l native_bg_q_bytes
    jsr native_bg_enqueue
native_bg_render_done:
    ply
    plx
    plb
    plp
    rtl

; Pin currently visible metatiles so LRU eviction keeps them resident.
native_bg_pin_range:
    lda.l native_bg_arg_x0
    clc
    adc #9
    sta.b tcc__r2
    lda.l native_bg_stamp
    sta.b tcc__r5
    lda.l native_bg_arg_y0
    sta.l native_bg_pin_y
    clc
    adc #8
    sta.l native_bg_pin_yend
    lda.l native_zone_map
    sta.b tcc__r1
    lda.l native_zone_map+2
    sta.b tcc__r1h
native_bg_pin_row:
    lda.l native_bg_pin_y
    and #127
    sec
    sbc.l native_zone_rect+2
    bcc native_bg_pin_row_next
    cmp.l native_zone_rect+6
    bcs native_bg_pin_row_next
    sta.b tcc__r3
    lda.l native_zone_rect+4
    sep #$20
    sta.l $004202
    lda.b tcc__r3
    sta.l $004203
    rep #$20
    lda.l $004216
    sta.b tcc__r3
    lda.l native_bg_arg_x0
    sta.b tcc__r4
native_bg_pin_col:
    lda.b tcc__r4
    and #127
    sec
    sbc.l native_zone_rect
    bcc native_bg_pin_col_next
    cmp.l native_zone_rect+4
    bcs native_bg_pin_col_next
    clc
    adc.b tcc__r3
    asl a
    tay
    lda [tcc__r1],y
    and #$0fff
    cmp #1024
    bcs native_bg_pin_col_next
    tax
    lda.l native_meta_slot,x
    and #255
    beq native_bg_pin_col_next
    dec a
    asl a
    tax
    lda.b tcc__r5
    sta.l native_bg_used,x
native_bg_pin_col_next:
    inc.b tcc__r4
    lda.b tcc__r4
    cmp.b tcc__r2
    bcs +
    brl native_bg_pin_col
+
native_bg_pin_row_next:
    lda.l native_bg_pin_y
    inc a
    sta.l native_bg_pin_y
    cmp.l native_bg_pin_yend
    bcs +
    brl native_bg_pin_row
+
    rts

; Lookup one world cell. Inputs r4=x, r5=y; result r0.
native_bg_lookup:
    lda.b tcc__r4
    and #127
    sec
    sbc.l native_zone_rect
    bcc native_bg_lookup_out
    cmp.l native_zone_rect+4
    bcs native_bg_lookup_out
    sta.b tcc__r3
    lda.b tcc__r5
    and #127
    sec
    sbc.l native_zone_rect+2
    bcc native_bg_lookup_out
    cmp.l native_zone_rect+6
    bcs native_bg_lookup_out
    sta.b tcc__r2
    lda.l native_zone_rect+4
    sep #$20
    sta.l $004202
    lda.b tcc__r2
    sta.l $004203
    rep #$20
    lda.l native_zone_map
    sta.b tcc__r1
    lda.l native_zone_map+2
    sta.b tcc__r1h
    lda.l $004216
    clc
    adc.b tcc__r3
    asl a
    tay
    lda [tcc__r1],y
    sta.b tcc__r0
    rts
native_bg_lookup_out:
    lda #$ffff
    sta.b tcc__r0
    rts

; Render cell (native_bg_cx, native_bg_cy) into native_bg_map.
; One canonical expanded 4x4 block is cached per slot; copy applies flips.
native_bg_render_cell:
    jsr native_bg_cell_map_x
    txa
    sta.l native_bg_cell_mapx
    lda.l native_bg_cx
    sta.b tcc__r4
    lda.l native_bg_cy
    sta.b tcc__r5
    jsr native_bg_lookup
    lda.b tcc__r0
    sta.b tcc__r4
; Entry in r4; destination map byte offset in native_bg_cell_mapx.
native_bg_cell_from_entry:
    lda.b tcc__r4
    cmp #$ffff
    bne +
    brl native_bg_cell_null_map
+
    lda.b tcc__r4
    and #$0fff
    sta.b tcc__r5
    cmp #1024
    bcc +
    brl native_bg_cell_null_map
+
    ldx.b tcc__r5
    lda.l native_meta_slot,x
    and #255
    beq native_bg_cell_slot_miss
    dec a
    asl a
    tax
    lda.l native_bg_stamp
    sta.l native_bg_used,x
    txa
    lsr a
    sta.b tcc__r5
    brl native_bg_cell_have_slot
native_bg_cell_slot_miss:
    lda.b tcc__r5
    sta.l native_bg_cmeta
    lda.b tcc__r4
    sta.l native_bg_ce
    lda.b tcc__r5
    pha
    jsl native_bg_slot
    rep #$30
    tsa
    clc
    adc #2
    tas
    lda.b tcc__r0
    cmp #$ffff
    bne +
    brl native_bg_cell_null_map
+
    bit #$8000
    bne native_bg_cell_newslot
    sta.b tcc__r5
    lda.l native_bg_ce
    sta.b tcc__r4
    brl native_bg_cell_have_slot
native_bg_cell_newslot:
    and #$7fff
    sta.l native_bg_cslot
    tax
    sep #$20
    lda #0
    sta.l native_bg_block_valid,x
    rep #$20
    lda.l native_bg_cmeta
    cmp.l native_zone_rect+8
    bcc +
    brl native_bg_cell_null_map
+
    lda.l native_bg_cmeta
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    sta.b tcc__r2
    lda.l native_bg_cmeta
    and #$007f
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.b tcc__r3
    lda.l native_bg_zone_tiles
    clc
    adc.b tcc__r3
    sta.l native_bg_q_src
    lda.l native_bg_zone_tiles+2
    adc.b tcc__r2
    sta.b tcc__r0
    lda #512
    pha
    lda.l native_bg_cslot
    inc a
    xba
    and #$ff00
    pha
    lda.b tcc__r0
    pha
    lda.l native_bg_q_src
    pha
    jsl native_copy
    rep #$30
    tsa
    clc
    adc #8
    tas
    lda.l native_bg_cslot
    sta.b tcc__r5
    lda.l native_bg_ce
    sta.b tcc__r4
native_bg_cell_have_slot:
    ; r4 = entry, r5 = slot
    lda.b tcc__r5
    asl a
    tax
    lda.l native_bg_vis_count,x
    inc a
    sta.l native_bg_vis_count,x
    lda #0
    sta.b tcc__r3
    lda.b tcc__r4
    bit #$4000
    beq +
    lda #3
    sta.b tcc__r3
+
    lda.b tcc__r4
    bit #$8000
    beq +
    lda.b tcc__r3
    ora #12
    sta.b tcc__r3
+
    lda.b tcc__r5
    sta.b tcc__r0
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.b tcc__r5
    ldx.b tcc__r0
    lda.l native_bg_block_valid,x
    and #255
    beq native_bg_cell_block_miss
    lda.l native_bg_cell_mapx
    tay
    lda.b tcc__r5
    tax
    brl native_bg_cell_copy_block
native_bg_cell_block_miss:
    lda.b tcc__r0
    sta.l native_bg_save_valid
    lda.b tcc__r3
    sta.l native_bg_save_flip
    lda.b tcc__r5
    sta.l native_bg_save_block
    ; template pointer from entry meta
    lda.b tcc__r4
    and #$0fff
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.b tcc__r0
    lda.l native_bg_zone_tmpl
    clc
    adc.b tcc__r0
    sta.b tcc__r1
    lda.l native_bg_zone_tmpl+2
    adc #0
    sta.b tcc__r1h
    ; clean base r2 from slot (saved valid index)
    lda.l native_bg_save_valid
    asl a
    asl a
    asl a
    asl a
    clc
    adc #$3010
    sta.b tcc__r2
    lda.b tcc__r5
    tax
    lda #0
    sta.b tcc__r4
    lda #4
    sta.b tcc__r3
native_bg_cell_expand_row:
    lda.b tcc__r4
    sta.b tcc__r5
    asl a
    tay
    lda [tcc__r1],y
    bne +
    lda #0
    bra ++
+
    and #$2000
    lsr a
    lsr a
    lsr a
    ora.b tcc__r2
    ora.b tcc__r5
++
    sta.l native_bg_blocks,x
    inx
    inx
    iny
    iny
    inc.b tcc__r5
    lda [tcc__r1],y
    bne +
    lda #0
    bra ++
+
    and #$2000
    lsr a
    lsr a
    lsr a
    ora.b tcc__r2
    ora.b tcc__r5
++
    sta.l native_bg_blocks,x
    inx
    inx
    iny
    iny
    inc.b tcc__r5
    lda [tcc__r1],y
    bne +
    lda #0
    bra ++
+
    and #$2000
    lsr a
    lsr a
    lsr a
    ora.b tcc__r2
    ora.b tcc__r5
++
    sta.l native_bg_blocks,x
    inx
    inx
    iny
    iny
    inc.b tcc__r5
    lda [tcc__r1],y
    bne +
    lda #0
    bra ++
+
    and #$2000
    lsr a
    lsr a
    lsr a
    ora.b tcc__r2
    ora.b tcc__r5
++
    sta.l native_bg_blocks,x
    inx
    inx
    lda.b tcc__r4
    clc
    adc #4
    sta.b tcc__r4
    lda.b tcc__r3
    dec a
    sta.b tcc__r3
    beq +
    brl native_bg_cell_expand_row
+
    lda.l native_bg_save_valid
    tax
    sep #$20
    lda #1
    sta.l native_bg_block_valid,x
    rep #$20
    lda.l native_bg_save_flip
    sta.b tcc__r3
    lda.l native_bg_save_block
    sta.b tcc__r5
    lda.l native_bg_cell_mapx
    tay
    lda.b tcc__r5
    tax
native_bg_cell_copy_block:
    lda.b tcc__r3
    bne +
    brl native_bg_cell_copy_nf
+
    cmp #3
    bne +
    brl native_bg_cell_copy_hf
+
    cmp #12
    bne +
    brl native_bg_cell_copy_vf
+
    brl native_bg_cell_copy_hv
native_bg_cell_copy_nf:
    lda.w native_bg_blocks+0,x
    sta.w native_bg_map+0,y
    lda.w native_bg_blocks+2,x
    sta.w native_bg_map+2,y
    lda.w native_bg_blocks+4,x
    sta.w native_bg_map+4,y
    lda.w native_bg_blocks+6,x
    sta.w native_bg_map+6,y
    lda.w native_bg_blocks+8,x
    sta.w native_bg_map+64,y
    lda.w native_bg_blocks+10,x
    sta.w native_bg_map+66,y
    lda.w native_bg_blocks+12,x
    sta.w native_bg_map+68,y
    lda.w native_bg_blocks+14,x
    sta.w native_bg_map+70,y
    lda.w native_bg_blocks+16,x
    sta.w native_bg_map+128,y
    lda.w native_bg_blocks+18,x
    sta.w native_bg_map+130,y
    lda.w native_bg_blocks+20,x
    sta.w native_bg_map+132,y
    lda.w native_bg_blocks+22,x
    sta.w native_bg_map+134,y
    lda.w native_bg_blocks+24,x
    sta.w native_bg_map+192,y
    lda.w native_bg_blocks+26,x
    sta.w native_bg_map+194,y
    lda.w native_bg_blocks+28,x
    sta.w native_bg_map+196,y
    lda.w native_bg_blocks+30,x
    sta.w native_bg_map+198,y
    rts
native_bg_cell_copy_hf:
    lda.w native_bg_blocks+6,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+0,y
    lda.w native_bg_blocks+4,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+2,y
    lda.w native_bg_blocks+2,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+4,y
    lda.w native_bg_blocks+0,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+6,y
    lda.w native_bg_blocks+14,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+64,y
    lda.w native_bg_blocks+12,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+66,y
    lda.w native_bg_blocks+10,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+68,y
    lda.w native_bg_blocks+8,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+70,y
    lda.w native_bg_blocks+22,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+128,y
    lda.w native_bg_blocks+20,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+130,y
    lda.w native_bg_blocks+18,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+132,y
    lda.w native_bg_blocks+16,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+134,y
    lda.w native_bg_blocks+30,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+192,y
    lda.w native_bg_blocks+28,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+194,y
    lda.w native_bg_blocks+26,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+196,y
    lda.w native_bg_blocks+24,x
    beq +
    ora #$4000
+
    sta.w native_bg_map+198,y
    rts
native_bg_cell_copy_vf:
    lda.w native_bg_blocks+24,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+0,y
    lda.w native_bg_blocks+26,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+2,y
    lda.w native_bg_blocks+28,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+4,y
    lda.w native_bg_blocks+30,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+6,y
    lda.w native_bg_blocks+16,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+64,y
    lda.w native_bg_blocks+18,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+66,y
    lda.w native_bg_blocks+20,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+68,y
    lda.w native_bg_blocks+22,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+70,y
    lda.w native_bg_blocks+8,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+128,y
    lda.w native_bg_blocks+10,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+130,y
    lda.w native_bg_blocks+12,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+132,y
    lda.w native_bg_blocks+14,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+134,y
    lda.w native_bg_blocks+0,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+192,y
    lda.w native_bg_blocks+2,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+194,y
    lda.w native_bg_blocks+4,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+196,y
    lda.w native_bg_blocks+6,x
    beq +
    ora #$8000
+
    sta.w native_bg_map+198,y
    rts
native_bg_cell_copy_hv:
    lda.w native_bg_blocks+30,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+0,y
    lda.w native_bg_blocks+28,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+2,y
    lda.w native_bg_blocks+26,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+4,y
    lda.w native_bg_blocks+24,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+6,y
    lda.w native_bg_blocks+22,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+64,y
    lda.w native_bg_blocks+20,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+66,y
    lda.w native_bg_blocks+18,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+68,y
    lda.w native_bg_blocks+16,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+70,y
    lda.w native_bg_blocks+14,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+128,y
    lda.w native_bg_blocks+12,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+130,y
    lda.w native_bg_blocks+10,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+132,y
    lda.w native_bg_blocks+8,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+134,y
    lda.w native_bg_blocks+6,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+192,y
    lda.w native_bg_blocks+4,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+194,y
    lda.w native_bg_blocks+2,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+196,y
    lda.w native_bg_blocks+0,x
    beq +
    ora #$c000
+
    sta.w native_bg_map+198,y
    rts
native_bg_cell_null_map:
    lda.l native_bg_cell_mapx
    tax
    lda #0
    ldy #4
-
    sta.l native_bg_map,x
    inx
    inx
    sta.l native_bg_map,x
    inx
    inx
    sta.l native_bg_map,x
    inx
    inx
    sta.l native_bg_map,x
    inx
    inx
    txa
    clc
    adc #56
    tax
    dey
    bne -
    rts
; Set X to the byte offset of cell (native_bg_cx, native_bg_cy) in native_bg_map.
native_bg_cell_map_x:
    lda.l native_bg_cx
    asl a
    asl a
    and #63
    sta.b tcc__r4
    lda.l native_bg_cy
    asl a
    asl a
    and #31
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.b tcc__r0
    lda.b tcc__r4
    and #32
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc.b tcc__r0
    sta.b tcc__r0
    lda.b tcc__r4
    and #31
    clc
    adc.b tcc__r0
    asl a
    tax
    rts

; Queue one direct descriptor. Workspace holds source, bank|VMAIN, dest, bytes.
native_bg_enqueue:
    rep #$30
    lda.l queue_count
    cmp #512
    bcs native_bg_enqueue_overflow
    lda.l queue_total
    clc
    adc.l native_bg_q_bytes
    cmp #30001
    bcs native_bg_enqueue_overflow
    sta.l queue_total
    lda.l queue_count
    asl a
    tax
    lda.l native_bg_q_src
    sta.l queue_off,x
    lda.l native_bg_q_vmain
    sta.l queue_bank,x
    lda.l native_bg_q_dest
    sta.l queue_dest,x
    lda.l native_bg_q_bytes
    sta.l queue_size,x
    lda.l queue_count
    inc a
    sta.l queue_count
    rts
native_bg_enqueue_overflow:
    lda.l native_dma_overflow
    inc a
    sta.l native_dma_overflow
    rts

; Decrement the visible reference count of the slot at world cell (r4,r5).
native_bg_unpin_cell:
    jsr native_bg_lookup
    lda.b tcc__r0
    and #$0fff
    cmp #1024
    bcs native_bg_unpin_done
    tax
    lda.l native_meta_slot,x
    and #255
    beq native_bg_unpin_done
    dec a
    asl a
    tax
    lda.l native_bg_vis_count,x
    beq native_bg_unpin_done
    dec a
    sta.l native_bg_vis_count,x
native_bg_unpin_done:
    rts

native_bg_unpin_col:
    lda.l native_bg_arg_x0
    cmp.l native_bg_arg_lx
    bcc +
    lda.l native_bg_arg_lx
    bra ++
+
    lda.l native_bg_arg_lx
    clc
    adc #8
++
    sta.l native_bg_rem_x
    lda.l native_bg_arg_y0
    cmp.l native_bg_arg_ly
    beq native_bg_unpin_col_yes
    brl native_bg_unpin_col_yes
native_bg_unpin_col_yes:
    lda.l native_bg_arg_ly
    sta.l native_bg_w_y
    clc
    adc #8
    sta.l native_bg_w_yend
native_bg_unpin_col_loop:
    lda.l native_bg_rem_x
    sta.b tcc__r4
    lda.l native_bg_w_y
    sta.b tcc__r5
    jsr native_bg_unpin_cell
    lda.l native_bg_w_y
    inc a
    sta.l native_bg_w_y
    cmp.l native_bg_w_yend
    bcc native_bg_unpin_col_loop
    rts

native_bg_unpin_row:
    lda.l native_bg_arg_y0
    cmp.l native_bg_arg_ly
    bcc +
    lda.l native_bg_arg_ly
    bra ++
+
    lda.l native_bg_arg_ly
    clc
    adc #8
++
    sta.l native_bg_rem_y
    lda.l native_bg_arg_lx
    sta.l native_bg_w_x
    clc
    adc #9
    sta.l native_bg_w_xend
native_bg_unpin_row_loop:
    lda.l native_bg_arg_x0
    cmp.l native_bg_arg_lx
    beq native_bg_unpin_row_do
    lda.l native_bg_w_x
    cmp.l native_bg_rem_x
    beq native_bg_unpin_row_next
native_bg_unpin_row_do:
    lda.l native_bg_w_x
    sta.b tcc__r4
    lda.l native_bg_rem_y
    sta.b tcc__r5
    jsr native_bg_unpin_cell
native_bg_unpin_row_next:
    lda.l native_bg_w_x
    inc a
    sta.l native_bg_w_x
    cmp.l native_bg_w_xend
    bcc native_bg_unpin_row_loop
    rts

; Render a full partial-update row of cells with shared lookup state.
native_bg_render_row_pass:
    lda.l native_bg_row_y
    asl a
    asl a
    and #31
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.l native_bg_row_base
    lda.l native_bg_row_y
    and #127
    sec
    sbc.l native_zone_rect+2
    bcc native_bg_row_outside
    cmp.l native_zone_rect+6
    bcs native_bg_row_outside
    sta.b tcc__r4
    lda.l native_zone_rect+4
    sep #$20
    sta.l $004202
    lda.b tcc__r4
    sta.l $004203
    rep #$20
    lda.l $004216
    sta.l native_bg_row_off
    lda #1
    sta.l native_bg_row_valid
    bra native_bg_row_init
native_bg_row_outside:
    lda #0
    sta.l native_bg_row_valid
native_bg_row_init:
    lda.l native_bg_arg_x0
    sta.l native_bg_w_x
    clc
    adc #9
    sta.l native_bg_w_xend
native_bg_row_loop:
    lda.l native_bg_arg_x0
    cmp.l native_bg_arg_lx
    beq native_bg_row_do
    lda.l native_bg_w_x
    cmp.l native_bg_col_x
    beq native_bg_row_next
native_bg_row_do:
    lda.l native_bg_w_x
    asl a
    asl a
    and #63
    sta.b tcc__r0
    and #32
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc.l native_bg_row_base
    sta.b tcc__r3
    lda.b tcc__r0
    and #31
    clc
    adc.b tcc__r3
    asl a
    sta.l native_bg_cell_mapx
    lda.l native_bg_row_valid
    beq native_bg_row_blank
    lda.l native_bg_w_x
    and #127
    sec
    sbc.l native_zone_rect
    bcc native_bg_row_blank
    cmp.l native_zone_rect+4
    bcs native_bg_row_blank
    clc
    adc.l native_bg_row_off
    asl a
    tay
    lda.l native_zone_map
    sta.b tcc__r1
    lda.l native_zone_map+2
    sta.b tcc__r1h
    lda [tcc__r1],y
    sta.b tcc__r4
    bra native_bg_row_cell
native_bg_row_blank:
    lda #$ffff
    sta.b tcc__r4
native_bg_row_cell:
    jsr native_bg_cell_from_entry
native_bg_row_next:
    lda.l native_bg_w_x
    inc a
    sta.l native_bg_w_x
    cmp.l native_bg_w_xend
    bcs +
    brl native_bg_row_loop
+
    rts

; Render a full partial-update column of cells with shared lookup state.
native_bg_render_col_pass:
    lda.l native_bg_col_x
    and #127
    sec
    sbc.l native_zone_rect
    bcc native_bg_col_outside
    cmp.l native_zone_rect+4
    bcs native_bg_col_outside
    sta.l native_bg_col_off
    lda #1
    sta.l native_bg_col_valid
    bra native_bg_col_ready
native_bg_col_outside:
    lda #0
    sta.l native_bg_col_valid
native_bg_col_ready:
    lda.l native_bg_col_x
    asl a
    asl a
    and #63
    sta.b tcc__r0
    and #32
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.b tcc__r3
    lda.b tcc__r0
    and #31
    clc
    adc.b tcc__r3
    asl a
    sta.l native_bg_col_mapbase
    lda.l native_bg_arg_y0
    sta.l native_bg_w_y
    clc
    adc #8
    sta.l native_bg_w_yend
native_bg_col_loop:
    lda.l native_bg_w_y
    asl a
    asl a
    and #31
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc.l native_bg_col_mapbase
    sta.l native_bg_cell_mapx
    lda.l native_bg_col_valid
    beq native_bg_col_blank
    lda.l native_bg_w_y
    and #127
    sec
    sbc.l native_zone_rect+2
    bcc native_bg_col_blank
    cmp.l native_zone_rect+6
    bcs native_bg_col_blank
    sta.b tcc__r0
    lda.l native_zone_rect+4
    sep #$20
    sta.l $004202
    lda.b tcc__r0
    sta.l $004203
    rep #$20
    lda.l $004216
    clc
    adc.l native_bg_col_off
    asl a
    tay
    lda.l native_zone_map
    sta.b tcc__r1
    lda.l native_zone_map+2
    sta.b tcc__r1h
    lda [tcc__r1],y
    sta.b tcc__r4
    bra native_bg_col_cell
native_bg_col_blank:
    lda #$ffff
    sta.b tcc__r4
native_bg_col_cell:
    jsr native_bg_cell_from_entry
    lda.l native_bg_w_y
    inc a
    sta.l native_bg_w_y
    cmp.l native_bg_w_yend
    bcs +
    brl native_bg_col_loop
+
    rts

; Queue the 4x32 map strip written by a vertical scroll column update.
; One VMAIN step-32 transfer per tile column (all 32 map rows).
native_bg_queue_col:
    phb
    sep #$20
    lda #$7e
    pha
    plb
    rep #$20
    lda.l native_bg_col_x
    asl a
    asl a
    and #63
    sta.l native_bg_w_px0
    lda #0
    sta.l native_bg_w_col
native_bg_qcol_loop:
    lda.l native_bg_w_px0
    and #32
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.l native_bg_w_halfbase
    lda.l native_bg_w_px0
    and #31
    clc
    adc.l native_bg_w_col
    sta.l native_bg_w_coloff
    lda.l native_bg_w_col
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    sta.l native_bg_w_tmp_off
    lda.l native_bg_w_halfbase
    clc
    adc.l native_bg_w_coloff
    asl a
    tay
    lda.l native_bg_w_tmp_off
    tax
    lda.w native_bg_map+0,y
    sta.w native_bg_tmp+0,x
    lda.w native_bg_map+64,y
    sta.w native_bg_tmp+2,x
    lda.w native_bg_map+128,y
    sta.w native_bg_tmp+4,x
    lda.w native_bg_map+192,y
    sta.w native_bg_tmp+6,x
    lda.w native_bg_map+256,y
    sta.w native_bg_tmp+8,x
    lda.w native_bg_map+320,y
    sta.w native_bg_tmp+10,x
    lda.w native_bg_map+384,y
    sta.w native_bg_tmp+12,x
    lda.w native_bg_map+448,y
    sta.w native_bg_tmp+14,x
    lda.w native_bg_map+512,y
    sta.w native_bg_tmp+16,x
    lda.w native_bg_map+576,y
    sta.w native_bg_tmp+18,x
    lda.w native_bg_map+640,y
    sta.w native_bg_tmp+20,x
    lda.w native_bg_map+704,y
    sta.w native_bg_tmp+22,x
    lda.w native_bg_map+768,y
    sta.w native_bg_tmp+24,x
    lda.w native_bg_map+832,y
    sta.w native_bg_tmp+26,x
    lda.w native_bg_map+896,y
    sta.w native_bg_tmp+28,x
    lda.w native_bg_map+960,y
    sta.w native_bg_tmp+30,x
    lda.w native_bg_map+1024,y
    sta.w native_bg_tmp+32,x
    lda.w native_bg_map+1088,y
    sta.w native_bg_tmp+34,x
    lda.w native_bg_map+1152,y
    sta.w native_bg_tmp+36,x
    lda.w native_bg_map+1216,y
    sta.w native_bg_tmp+38,x
    lda.w native_bg_map+1280,y
    sta.w native_bg_tmp+40,x
    lda.w native_bg_map+1344,y
    sta.w native_bg_tmp+42,x
    lda.w native_bg_map+1408,y
    sta.w native_bg_tmp+44,x
    lda.w native_bg_map+1472,y
    sta.w native_bg_tmp+46,x
    lda.w native_bg_map+1536,y
    sta.w native_bg_tmp+48,x
    lda.w native_bg_map+1600,y
    sta.w native_bg_tmp+50,x
    lda.w native_bg_map+1664,y
    sta.w native_bg_tmp+52,x
    lda.w native_bg_map+1728,y
    sta.w native_bg_tmp+54,x
    lda.w native_bg_map+1792,y
    sta.w native_bg_tmp+56,x
    lda.w native_bg_map+1856,y
    sta.w native_bg_tmp+58,x
    lda.w native_bg_map+1920,y
    sta.w native_bg_tmp+60,x
    lda.w native_bg_map+1984,y
    sta.w native_bg_tmp+62,x
    lda.l native_bg_w_tmp_off
    clc
    adc #native_bg_tmp
    sta.l native_bg_q_src
    lda #:native_bg_tmp
    ora #$8100
    sta.l native_bg_q_vmain
    lda.l native_bg_w_halfbase
    clc
    adc.l native_bg_w_coloff
    clc
    adc #$3800
    sta.l native_bg_q_dest
    lda #64
    sta.l native_bg_q_bytes
    jsr native_bg_enqueue
    lda.l native_bg_w_col
    inc a
    sta.l native_bg_w_col
    cmp #4
    bcs +
    brl native_bg_qcol_loop
+
    plb
    rts

; Queue the 4x36 map strip written by a horizontal scroll row update.
; Copy the four complete map rows of both screens from the shadow map.
native_bg_queue_row:
    lda.l native_bg_row_y
    asl a
    asl a
    and #31
    sta.l native_bg_w_py0
    lda #:native_bg_map
    ora #$8000
    sta.l native_bg_q_vmain
    lda #256
    sta.l native_bg_q_bytes
    ; left screen rows
    lda.l native_bg_w_py0
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc #native_bg_map
    sta.l native_bg_q_src
    lda.l native_bg_w_py0
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc #$3800
    sta.l native_bg_q_dest
    jsr native_bg_enqueue
    ; right screen rows
    lda.l native_bg_w_py0
    asl a
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc #(native_bg_map+2048)
    sta.l native_bg_q_src
    lda.l native_bg_w_py0
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc #$3c00
    sta.l native_bg_q_dest
    jsr native_bg_enqueue
    rts

.ENDS

.BASE $C0
.SECTION "native_enemy_control" SUPERFREE
; Native dispatch for the common homing/pod control steps. Returns r0:
;   0 = fallback to C update, 1 = handled and return, 2 = handled and continue move.
native_enemy_control:
    lda.b tcc__r4
    sta.l native_ai_e_low
    lda.b tcc__r4h
    sta.l native_ai_e_hi
    ldy #14
    lda [tcc__r4],y
    sta.b tcc__r0
    asl a
    sta.b tcc__r2
    asl a
    clc
    adc.b tcc__r2
    clc
    adc #en_mot
    sta.b tcc__r1
    lda #:en_mot
    sta.b tcc__r1h
    ldy #0
    lda [tcc__r1],y
    and #255
    bne native_ai_ctl_fail
    lda [tcc__r1],y
    xba
    and #255
    cmp #1
    beq native_ai_ctl_kill
    cmp #2
    beq native_ai_ctl_native
native_ai_ctl_fail:
    lda #0
    sta.b tcc__r0
    rtl
native_ai_ctl_kill:
    pei (tcc__r4h)
    pei (tcc__r4)
    jsl en_remove
    pla
    pla
    lda #1
    sta.b tcc__r0
    rtl
native_ai_ctl_native:
    ldy #4
    lda [tcc__r1],y
    and #255
    cmp #11
    bne +
    brl ai_drum_enter
+
    cmp #104
    bne +
    brl ai_drum_steer
+
    cmp #105
    bne +
    brl ai_drum_steer_keep
+
    cmp #106
    bne +
    brl ai_drum_leave
+
    cmp #107
    bne +
    brl ai_drum_fire
+
    cmp #14
    bne +
    brl ai_jet_enter
+
    cmp #96
    bne +
    brl ai_jet_steer
+
    cmp #97
    bne +
    brl ai_jet_steer_keep
+
    cmp #98
    bne +
    brl ai_jet_leave
+
    cmp #99
    bne +
    brl ai_jet_fire
+
    cmp #101
    bne +
    brl ai_podv_sweep_right
+
    cmp #102
    bne +
    brl ai_podv_sweep_right2
+
    cmp #103
    bne +
    brl ai_podv_sweep_left
+
    cmp #21
    bne +
    brl ai_podv_up
+
    cmp #22
    bne +
    brl ai_podv_down
+
    cmp #13
    bne +
    brl ai_podcol_enter
+
    cmp #100
    bne +
    brl ai_podcol_spin
+
    cmp #24
    bne +
    brl ai_snake_a_step
+
    lda #0
    sta.b tcc__r0
    rtl
ai_snake_a_step:
    ; AI 24: snake_chain_a control step (body and head native; tail with
    ; bullet spawning stays with the C reference).
    ldy #23
    lda [tcc__r4],y
    and #255
    cmp #0x4d
    bne +
    brl ai_snake_a_body
+
    cmp #0x54
    bne +
    brl ai_snake_a_tail
+
    cmp #0x48
    bne +
    brl ai_snake_a_head
+
    lda #0
    sta.b tcc__r0
    rtl
ai_snake_a_tail:
    ; heading = prev_heading (without touching e yet, so C fallback can redo)
    lda.b tcc__r4
    cmp #en_small
    beq ai_snake_tail_own
    bcc ai_snake_tail_own
    sec
    sbc #40
    sta.b tcc__r0
    lda.b tcc__r4h
    sta.b tcc__r0h
    ldy #22
    lda [tcc__r0],y
    and #255
    bra ai_snake_tail_h
ai_snake_tail_own:
    ldy #22
    lda [tcc__r4],y
    and #255
ai_snake_tail_h:
    sta.l native_ai_v
    jsr native_ai_aim
    and #255
    clc
    adc #$10
    and #$1e
    sta.b tcc__r1
    lda.l native_ai_v
    cmp.b tcc__r1
    beq ai_snake_tail_maybefire
    lda.b tcc__r1
    sec
    sbc #2
    and #$1e
    cmp.l native_ai_v
    beq ai_snake_tail_maybefire
ai_snake_tail_motion:
    sep #$20
    ldy #16
    lda #250
    sta [tcc__r4],y
    lda.l native_ai_v
    ldy #22
    sta [tcc__r4],y
    rep #$20
    lda.l native_ai_v
    and #$1e
    lsr a
    asl a
    tax
    lda.l MOTTAB_57DE_16,x
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_snake_tail_maybefire:
    jsl game_rank_offset
    rep #$30
    lda.l native_ai_e_low
    sta.b tcc__r4
    lda.l native_ai_e_hi
    sta.b tcc__r4h
    lda.l level+14
    and #255
    clc
    adc.b tcc__r0
    sta.b tcc__r1
    lda.l native_bullets_live
    and #255
    sta.b tcc__r0
    lda.b tcc__r1
    sec
    sbc.b tcc__r0
    bvc +
    eor #$8000
+   bpl +
    brl ai_snake_tail_motion
+
    lda #0
    sta.b tcc__r0
    rtl
ai_snake_a_body:
    sep #$20
    ldy #16
    lda #250
    sta [tcc__r4],y
    rep #$20
    ; heading = e[-1].r[0] when a previous slot exists, else own r[0]
    lda.b tcc__r4
    cmp #en_small
    beq ai_snake_a_body_own
    bcc ai_snake_a_body_own
    sec
    sbc #40
    sta.b tcc__r0
    lda.b tcc__r4h
    sta.b tcc__r0h
    ldy #22
    lda [tcc__r0],y
    and #255
    bra ai_snake_a_body_h
ai_snake_a_body_own:
    ldy #22
    lda [tcc__r4],y
    and #255
ai_snake_a_body_h:
    ldy #22
    sep #$20
    sta [tcc__r4],y
    rep #$20
    and #$1e
    lsr a
    asl a
    tax
    lda.l MOTTAB_57BE_16,x
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_snake_a_head:
    ldy #24
    sep #$20
    lda [tcc__r4],y
    beq ai_snake_a_head_noflash
    dec a
    sta [tcc__r4],y
    bne ai_snake_a_head_noflash
    ldy #16
    lda #1
    sta [tcc__r4],y
ai_snake_a_head_noflash:
    rep #$20
    ldy #6
    lda [tcc__r4],y
    clc
    adc #16
    and #255
    sta.b tcc__r0
    ldy #29
    lda [tcc__r4],y
    and #255
    sta.b tcc__r1
    lda.l en_target_y
    and #255
    sta.l native_ai_v
    lda.l en_target_x2
    and #255
    sta.l native_ai_tx
    ; target box y $48..$A7, x/2 $40..$B7 else screen centre
    lda.b tcc__r0
    cmp #$48
    bcc ai_snake_head_center
    cmp #$a8
    bcs ai_snake_head_center
    lda.b tcc__r1
    cmp #$40
    bcc ai_snake_head_center
    cmp #$b8
    bcs ai_snake_head_center
    bra ai_snake_head_aim
ai_snake_head_center:
    lda #$78
    sep #$20
    sta.l en_target_y
    lda #$80
    sta.l en_target_x2
    rep #$20
    bra ai_snake_head_doaim
ai_snake_head_aim:
    lda.l native_ai_v
    sta.l en_target_y
    lda.l native_ai_tx
    sta.l en_target_x2
ai_snake_head_doaim:
    jsr native_ai_aim
    lda.l native_ai_v
    sta.l en_target_y
    lda.l native_ai_tx
    sta.l en_target_x2
    ldy #28
    lda [tcc__r4],y
    and #255
    and #$fe
    sta.b tcc__r1
    ldy #28
    sep #$20
    lda.b tcc__r1
    sta [tcc__r4],y
    rep #$20
    ldy #22
    lda [tcc__r4],y
    and #255
    cmp.b tcc__r1
    beq ai_snake_head_h
    sec
    sbc.b tcc__r1
    and #$1e
    cmp #$10
    bcc ai_snake_head_less
    lda [tcc__r4],y
    and #255
    clc
    adc #2
    bra ai_snake_head_norm
ai_snake_head_less:
    lda [tcc__r4],y
    and #255
    sec
    sbc #2
ai_snake_head_norm:
    and #$1e
    ldy #22
    sep #$20
    sta [tcc__r4],y
    rep #$20
ai_snake_head_h:
    ldy #22
    lda [tcc__r4],y
    and #255
    sta.b tcc__r1
    and #$1e
    lsr a
    asl a
    tax
    ldy #24
    lda [tcc__r4],y
    and #255
    beq +
    lda.l MOTTAB_577E_16,x
    bra ai_snake_head_motion
+   lda.l MOTTAB_579E_16,x
ai_snake_head_motion:
    jsr native_ai_set_motion
    brl native_ai_ctl_continue

native_ai_ctl_continue:
    lda #2
    sta.b tcc__r0
    rtl

; A = direction value; r1/r1h = limits, r2/r2h = steps, r3 = n; returns step in A.
native_ai_pick:
    sta.b tcc__r0
    ldy #0
native_ai_pick_loop:
    lda [tcc__r1],y
    and #255
    sta.b tcc__r5
    lda.b tcc__r0
    cmp.b tcc__r5
    bcc native_ai_pick_found
    iny
    tya
    cmp.b tcc__r3
    bcc native_ai_pick_loop
    tya
    bra native_ai_pick_fetch
native_ai_pick_found:
    tya
native_ai_pick_fetch:
    asl a
    tay
    lda [tcc__r2],y
    rts

; A = step index. Writes the show step to e and sets cont=1.
native_ai_set_motion:
    sta.b tcc__r0
    asl a
    sta.b tcc__r2
    asl a
    clc
    adc.b tcc__r2
    clc
    adc #en_mot
    sta.b tcc__r1
    lda #:en_mot
    sta.b tcc__r1h
    ldy #0
    lda [tcc__r1],y
    ldy #10
    sta [tcc__r4],y
    ldy #2
    lda [tcc__r1],y
    ldy #8
    sta [tcc__r4],y
    ldy #4
    lda [tcc__r1],y
    ldy #12
    sta [tcc__r4],y
    lda.b tcc__r0
    inc a
    ldy #14
    sta [tcc__r4],y
    sep #$20
    lda #1
    sta.l native_enemy_cont
    rep #$20
    rts

; Native en_aim(e): returns direction in low byte and stores e->r[6].
native_ai_aim:
    ldy #6
    lda [tcc__r4],y
    clc
    adc #16
    and #255
    sta.b tcc__r0
    ldy #29
    lda [tcc__r4],y
    and #255
    sta.b tcc__r1
    lda.l en_target_y
    and #255
    sta.b tcc__r2
    lda.l en_target_x2
    and #255
    sta.b tcc__r3
    lda.b tcc__r2
    cmp.b tcc__r0
    bcc native_aim_ty_less
    sec
    sbc.b tcc__r0
    sta.b tcc__r0h
    lda #0
    sta.b tcc__r1h
    bra native_aim_y_done
native_aim_ty_less:
    lda.b tcc__r0
    sec
    sbc.b tcc__r2
    sta.b tcc__r0h
    lda #4
    sta.b tcc__r1h
native_aim_y_done:
    lda.b tcc__r3
    cmp.b tcc__r1
    bcc native_aim_x_less
    sec
    sbc.b tcc__r1
    sta.b tcc__r2h
    bra native_aim_x_done
native_aim_x_less:
    lda.b tcc__r1
    sec
    sbc.b tcc__r3
    sta.b tcc__r2h
    lda.b tcc__r1h
    inc a
    inc a
    sta.b tcc__r1h
native_aim_x_done:
    lda.b tcc__r2h
    cmp.b tcc__r0h
    bcs native_aim_no_swap
    lda.b tcc__r2h
    sta.b tcc__r2
    lda.b tcc__r0h
    sta.b tcc__r2h
    lda.b tcc__r2
    sta.b tcc__r0h
    lda.b tcc__r1h
    beq native_aim_inc_c
    cmp #4
    bne native_aim_after_swap
native_aim_inc_c:
    lda.b tcc__r1h
    inc a
    sta.b tcc__r1h
    bra native_aim_after_swap
native_aim_no_swap:
    lda.b tcc__r1h
    cmp #2
    beq native_aim_inc_c2
    cmp #6
    bne native_aim_after_swap
native_aim_inc_c2:
    lda.b tcc__r1h
    inc a
    sta.b tcc__r1h
native_aim_after_swap:
    lda.b tcc__r2h
    lsr a
    lsr a
    lsr a
    and #31
    sta.b tcc__r5
    sta.b tcc__r2
    lda #0
    sta.b tcc__r5h
    lda.b tcc__r2
    cmp.b tcc__r0h
    bcs native_aim_table
    lda.b tcc__r5
    asl a
    clc
    adc.b tcc__r2
    sta.b tcc__r2
    lda #1
    sta.b tcc__r5h
    lda.b tcc__r2
    cmp.b tcc__r0h
    bcs native_aim_table
    lda.b tcc__r5
    asl a
    clc
    adc.b tcc__r2
    sta.b tcc__r2
    lda #2
    sta.b tcc__r5h
    lda.b tcc__r2
    cmp.b tcc__r0h
    bcs native_aim_table
    lda.b tcc__r5
    asl a
    clc
    adc.b tcc__r2
    sta.b tcc__r2
    lda #3
    sta.b tcc__r5h
    lda.b tcc__r2
    cmp.b tcc__r0h
    bcs native_aim_table
    lda #4
    sta.b tcc__r5h
native_aim_table:
    lda.b tcc__r1h
    asl a
    asl a
    asl a
    ora.b tcc__r5h
    tax
    lda.l en_aim_table,x
    and #255
    sep #$20
    ldy #28
    sta [tcc__r4],y
    rep #$20
    rts

native_ai_fire:
    lda.b tcc__r4
    sta.l native_ai_e_low
    lda.b tcc__r4h
    sta.l native_ai_e_hi
    pei (tcc__r4h)
    pei (tcc__r4)
    jsl en_fire_aimed
    pla
    pla
    lda.l native_ai_e_low
    sta.b tcc__r4
    lda.l native_ai_e_hi
    sta.b tcc__r4h
    rts

ai_drum_enter:
    jsr native_ai_aim
    sta.l native_ai_v
    lda #native_ai_entry_lim
    sta.b tcc__r1
    lda #:native_ai_entry_lim
    sta.b tcc__r1h
    lda #native_ai_drum_entry
    sta.b tcc__r2
    lda #:native_ai_drum_entry
    sta.b tcc__r2h
    lda #4
    sta.b tcc__r3
    lda.l native_ai_v
    jsr native_ai_pick
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_drum_steer:
    jsr native_ai_aim
    sep #$20
    ldy #22
    sta [tcc__r4],y
    rep #$20
    jsr ai_drum_steer_keep_core
    brl native_ai_ctl_continue
ai_drum_steer_keep:
    jsr ai_drum_steer_keep_core
    brl native_ai_ctl_continue
ai_drum_steer_keep_core:
    ldy #29
    lda [tcc__r4],y
    and #255
    sta.b tcc__r0
    lda.l en_target_x2
    and #255
    cmp.b tcc__r0
    bcs ai_drum_uturn
    lda #native_ai_steer_lim
    sta.b tcc__r1
    lda #:native_ai_steer_lim
    sta.b tcc__r1h
    lda #native_ai_drum_steer
    sta.b tcc__r2
    lda #:native_ai_drum_steer
    sta.b tcc__r2h
    bra ai_drum_steer_pick
ai_drum_uturn:
    lda #native_ai_steer_lim
    sta.b tcc__r1
    lda #:native_ai_steer_lim
    sta.b tcc__r1h
    lda #native_ai_drum_uturn
    sta.b tcc__r2
    lda #:native_ai_drum_uturn
    sta.b tcc__r2h
ai_drum_steer_pick:
    lda #8
    sta.b tcc__r3
    ldy #22
    lda [tcc__r4],y
    and #255
    jsr native_ai_pick
    jsr native_ai_set_motion
    rts
ai_drum_leave:
    lda #1545
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_drum_fire:
    jsr native_ai_fire
    lda #1547
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_jet_enter:
    jsr native_ai_aim
    sta.l native_ai_v
    lda #native_ai_entry_lim
    sta.b tcc__r1
    lda #:native_ai_entry_lim
    sta.b tcc__r1h
    lda #native_ai_jet_entry
    sta.b tcc__r2
    lda #:native_ai_jet_entry
    sta.b tcc__r2h
    lda #4
    sta.b tcc__r3
    lda.l native_ai_v
    jsr native_ai_pick
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_jet_steer:
    jsr native_ai_aim
    sep #$20
    ldy #22
    sta [tcc__r4],y
    rep #$20
    jsr ai_jet_steer_keep_core
    brl native_ai_ctl_continue
ai_jet_steer_keep:
    jsr ai_jet_steer_keep_core
    brl native_ai_ctl_continue
ai_jet_steer_keep_core:
    ldy #29
    lda [tcc__r4],y
    and #255
    sta.b tcc__r0
    lda.l en_target_x2
    and #255
    cmp.b tcc__r0
    bcs ai_jet_uturn
    lda #native_ai_steer_lim
    sta.b tcc__r1
    lda #:native_ai_steer_lim
    sta.b tcc__r1h
    lda #native_ai_jet_steer
    sta.b tcc__r2
    lda #:native_ai_jet_steer
    sta.b tcc__r2h
    bra ai_jet_steer_pick
ai_jet_uturn:
    lda #native_ai_steer_lim
    sta.b tcc__r1
    lda #:native_ai_steer_lim
    sta.b tcc__r1h
    lda #native_ai_jet_uturn
    sta.b tcc__r2
    lda #:native_ai_jet_uturn
    sta.b tcc__r2h
ai_jet_steer_pick:
    lda #8
    sta.b tcc__r3
    ldy #22
    lda [tcc__r4],y
    and #255
    jsr native_ai_pick
    jsr native_ai_set_motion
    rts
ai_jet_leave:
    lda #1323
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_jet_fire:
    jsr native_ai_fire
    lda #1325
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_podv_sweep_right:
    ldy #29
    lda [tcc__r4],y
    and #255
    cmp #0xB4
    bcs +
    lda #1366
    bra ++
+
    lda #1368
++
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_podv_sweep_right2:
    ldy #29
    lda [tcc__r4],y
    and #255
    cmp #0xB4
    bcs +
    lda #1382
    bra ++
+
    lda #1384
++
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_podv_sweep_left:
    ldy #29
    lda [tcc__r4],y
    and #255
    cmp #0x4C
    bcc +
    lda #1393
    bra ++
+
    lda #1395
++
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_podv_turn_core:
    lda.l en_target_x2
    and #255
    cmp #0xA0
    bcs +
    lda #1361
    bra ++
+
    lda #1377
++
    jsr native_ai_set_motion
    rts
ai_podv_up:
    ldy #6
    lda [tcc__r4],y
    clc
    adc #16
    and #255
    sta.b tcc__r0
    lda.l en_target_y
    and #255
    cmp.b tcc__r0
    bcc +
    jsr ai_podv_turn_core
    brl native_ai_ctl_continue
+
    jsr native_ai_fire
    lda #165
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_podv_down:
    ldy #6
    lda [tcc__r4],y
    clc
    adc #16
    and #255
    sta.b tcc__r0
    lda.l en_target_y
    and #255
    cmp.b tcc__r0
    bcs +
    jsr ai_podv_turn_core
    brl native_ai_ctl_continue
+
    jsr native_ai_fire
    lda #174
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_podcol_enter:
    lda.l en_target_x2
    and #255
    sta.b tcc__r0
    lda #0xE0
    sec
    sbc.b tcc__r0
    and #255
    cmp #0x30
    bcs +
    lda #1345
    bra ++
+
    lda #1327
++
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
ai_podcol_spin:
    ldy #22
    sep #$20
    lda [tcc__r4],y
    inc a
    sta [tcc__r4],y
    cmp #8
    bcc +
    rep #$20
    lda #1340
    bra ++
+
    rep #$20
    jsr native_ai_fire
    lda #1331
++
    jsr native_ai_set_motion
    brl native_ai_ctl_continue
native_ai_entry_lim:
    .db $0D,$0F,$12,$14
native_ai_steer_lim:
    .db $09,$0B,$0D,$0F,$12,$14,$16,$18
native_ai_drum_entry:
    .dw 1440,1431,1422,1413,1404
native_ai_drum_steer:
    .dw 1512,1503,1494,1485,1476,1467,1458,1449,1449
native_ai_drum_uturn:
    .dw 1539,1539,1533,1533,1533,1521,1521,1527,1521
native_ai_jet_entry:
    .dw 1218,1209,1200,1191,1182
native_ai_jet_steer:
    .dw 1290,1281,1272,1263,1254,1245,1236,1227,1236
native_ai_jet_uturn:
    .dw 1317,1317,1311,1311,1311,1299,1299,1305,1299
.ENDS

.BASE $C0
.SECTION "native_enemy_spawn" SUPERFREE
; Fast path for common spawn events (SPK_SEQ, SPK_LETTER, SPK_GROUP).
; Returns TRUE in tcc__r0 when handled; unsupported kinds fall back to C.
native_spawn_event_fast:
    php
    phx
    phy
    rep #$30
    lda 9,s
    cmp #10
    bcc +
    lda #1
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
+
    asl a
    asl a
    asl a
    clc
    adc #en_spawn_sections
    sta.b tcc__r1
    lda #:en_spawn_sections
    sta.b tcc__r1h
    ldy #0
    lda [tcc__r1],y
    sta.b tcc__r2
    lda 11,s
    cmp.b tcc__r2
    bcc +
    lda #1
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
+
    ldy #4
    lda [tcc__r1],y
    sta.b tcc__r2
    ldy #6
    lda [tcc__r1],y
    sta.b tcc__r2h
    lda 11,s
    asl a
    sta.b tcc__r3
    asl a
    clc
    adc.b tcc__r3
    clc
    adc.b tcc__r2
    sta.b tcc__r1
    lda.b tcc__r2h
    adc #0
    sta.b tcc__r1h
    ldy #0
    lda [tcc__r1],y
    sta.l native_sp_ev0
    ldy #2
    lda [tcc__r1],y
    sta.l native_sp_first
    ldy #4
    lda [tcc__r1],y
    sta.l native_sp_arg
    lda.l native_sp_ev0
    and #255
    sta.l native_sp_kind
    lda.l native_sp_ev0
    xba
    and #255
    sta.l native_sp_count
    lda.l native_sp_kind
    bne +
    brl native_sp_handled_true
+
    cmp #1
    bne +
    brl native_sp_kind_seq
+
    cmp #2
    bne +
    brl native_sp_kind_letter
+
    cmp #3
    bne +
    brl native_sp_kind_group
+
    lda #0
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
native_sp_handled_true:
    lda #1
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
native_sp_kind_letter:
    lda.l native_sp_arg
    sep #$20
    sta.l native_pending_letter
    rep #$20
    brl native_sp_handled_true
native_sp_kind_seq:
    lda #0
    sta.l native_sp_i
native_sp_seq_loop:
    lda.l native_sp_i
    cmp.l native_sp_count
    bcc +
    brl native_sp_handled_true
+
    clc
    adc.l native_sp_first
    asl a
    tax
    lda.l en_spawn_objs,x
    sta.l native_sp_ref
    jsr native_sp_prepare_init
    lda.l native_sp_pool
    cmp #0
    beq native_sp_seq_pool0
    cmp #1
    beq native_sp_seq_pool1
    cmp #2
    beq native_sp_seq_pool2
    lda #0
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
native_sp_seq_pool0:
    lda #en_small
    sta.b tcc__r4
    lda #:en_small
    sta.b tcc__r4h
    lda #16
    sta.b tcc__r5
    bra native_sp_seq_find
native_sp_seq_pool1:
    lda #en_big
    sta.b tcc__r4
    lda #:en_big
    sta.b tcc__r4h
    lda #9
    sta.b tcc__r5
    bra native_sp_seq_find
native_sp_seq_pool2:
    lda #en_item
    sta.b tcc__r4
    lda #:en_item
    sta.b tcc__r4h
    lda #8
    sta.b tcc__r5
native_sp_seq_find:
    ldy #0
native_sp_seq_find_loop:
    lda [tcc__r4],y
    and #255
    beq native_sp_seq_found
    tya
    clc
    adc #40
    tay
    dec.b tcc__r5
    bne native_sp_seq_find_loop
    lda.l native_sp_count
    sec
    sbc.l native_sp_i
    clc
    adc.l enemy_dropped
    sta.l enemy_dropped
    brl native_sp_handled_true
native_sp_seq_found:
    tya
    clc
    adc.b tcc__r4
    sta.l native_sp_e_low
    lda.b tcc__r4h
    adc #0
    sta.l native_sp_e_high
    jsr native_sp_place_init
    lda.l native_sp_i
    inc a
    sta.l native_sp_i
    brl native_sp_seq_loop
native_sp_kind_group:
    lda.l native_sp_arg
    and #255
    bne +
    lda #0
    sta.b tcc__r0
    ply
    plx
    plp
    rtl
+
    sta.l native_sp_align
    lda #0
    sta.l native_sp_i
native_sp_grp_scan:
    lda.l native_sp_i
    clc
    adc.l native_sp_count
    cmp #17
    bcc native_sp_grp_check_start
    brl native_sp_grp_none
native_sp_grp_check_start:
    lda.l native_sp_i
    sta.b tcc__r0
    asl a
    asl a
    asl a
    sta.b tcc__r3
    lda.b tcc__r0
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc.b tcc__r3
    tay
    lda #en_small
    sta.b tcc__r4
    lda #:en_small
    sta.b tcc__r4h
    lda #0
    sta.l native_sp_j
native_sp_grp_check:
    lda.l native_sp_j
    cmp.l native_sp_count
    bcs native_sp_grp_found
    lda [tcc__r4],y
    and #255
    bne native_sp_grp_next_i
    tya
    clc
    adc #40
    tay
    lda.l native_sp_j
    inc a
    sta.l native_sp_j
    bra native_sp_grp_check
native_sp_grp_next_i:
    lda.l native_sp_i
    clc
    adc.l native_sp_align
    sta.l native_sp_i
    bra native_sp_grp_scan
native_sp_grp_none:
    lda.l native_sp_count
    clc
    adc.l enemy_dropped
    sta.l enemy_dropped
    brl native_sp_handled_true
native_sp_grp_found:
    lda.l native_sp_i
    sta.b tcc__r0
    asl a
    asl a
    asl a
    sta.b tcc__r3
    lda.b tcc__r0
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc.b tcc__r3
    clc
    adc #en_small
    sta.l native_sp_e_low
    lda #:en_small
    adc #0
    sta.l native_sp_e_high
    lda #0
    sta.l native_sp_i
native_sp_grp_place:
    lda.l native_sp_i
    cmp.l native_sp_count
    bcc +
    brl native_sp_handled_true
+
    clc
    adc.l native_sp_first
    asl a
    tax
    lda.l en_spawn_objs,x
    sta.l native_sp_ref
    jsr native_sp_prepare_init
    lda #0
    sta.l native_sp_pool
    jsr native_sp_place_init
    lda.l native_sp_e_low
    clc
    adc #40
    sta.l native_sp_e_low
    lda.l native_sp_e_high
    adc #0
    sta.l native_sp_e_high
    lda.l native_sp_i
    inc a
    sta.l native_sp_i
    brl native_sp_grp_place

; Compute init pointer (r1/r1h plus workspace) and init pool from native_sp_ref.
native_sp_prepare_init:
    lda.l native_sp_ref
    and #$3fff
    sta.b tcc__r2
    asl a
    sta.b tcc__r3
    asl a
    asl a
    asl a
    asl a
    clc
    adc.b tcc__r3
    clc
    adc #enemy_inits
    sta.l native_sp_init_low
    lda #:enemy_inits
    adc #0
    sta.l native_sp_init_high
    lda.l native_sp_init_low
    sta.b tcc__r1
    lda.l native_sp_init_high
    sta.b tcc__r1h
    ldy #28
    lda [tcc__r1],y
    and #255
    sta.l native_sp_pool
    rts

native_sp_place_init:
    lda.l native_sp_e_low
    sta.b tcc__r4
    lda.l native_sp_e_high
    sta.b tcc__r4h
    lda.l native_sp_init_low
    sta.b tcc__r1
    lda.l native_sp_init_high
    sta.b tcc__r1h
    sep #$20
    ldy #0
    lda #1
    sta [tcc__r4],y
    lda.l native_sp_pool
    ldy #1
    sta [tcc__r4],y
    rep #$20
    ldy #10
    lda [tcc__r1],y
    xba
    ldy #2
    sta [tcc__r4],y
    ldy #0
    lda [tcc__r1],y
    ldy #12
    sta [tcc__r4],y
    ldy #2
    lda [tcc__r1],y
    xba
    ldy #10
    sta [tcc__r4],y
    ldy #4
    lda [tcc__r1],y
    ldy #4
    sta [tcc__r4],y
    ldy #6
    lda [tcc__r1],y
    ldy #6
    sta [tcc__r4],y
    ldy #8
    lda [tcc__r1],y
    ldy #8
    sta [tcc__r4],y
    ldy #12
    lda [tcc__r1],y
    xba
    ldy #16
    sta [tcc__r4],y
    ldy #14
    lda [tcc__r1],y
    ldy #18
    sta [tcc__r4],y
    ldy #16
    lda [tcc__r1],y
    ldy #20
    sta [tcc__r4],y
    ldy #18
    lda [tcc__r1],y
    ldy #22
    sta [tcc__r4],y
    ldy #20
    lda [tcc__r1],y
    ldy #24
    sta [tcc__r4],y
    ldy #22
    lda [tcc__r1],y
    ldy #26
    sta [tcc__r4],y
    ldy #24
    lda [tcc__r1],y
    ldy #28
    sta [tcc__r4],y
    ldy #26
    lda [tcc__r1],y
    ldy #30
    sta [tcc__r4],y
    ldy #30
    lda [tcc__r1],y
    ldy #34
    sta [tcc__r4],y
    ldy #32
    lda [tcc__r1],y
    ldy #14
    sta [tcc__r4],y
    ldy #29                ; EnemyInit.wall (28 is .pool)
    sep #$20
    lda [tcc__r1],y
    ldy #32
    sta [tcc__r4],y
    rep #$20
    ldy #4
    lda [tcc__r1],y
    clc
    adc #112
    ldy #36
    sta [tcc__r4],y
    ldy #6
    lda [tcc__r1],y
    clc
    adc #16
    and #255
    sep #$20
    ldy #33
    sta [tcc__r4],y
    rep #$20
    ldy #10
    lda [tcc__r1],y
    and #255
    bne native_sp_not_bullet
    sep #$20
    lda.l native_bullets_live
    inc a
    sta.l native_bullets_live
    rep #$20
native_sp_not_bullet:
    lda.l native_sp_pool
    tax
    sep #$20
    lda.l native_n_live,x
    inc a
    sta.l native_n_live,x
    rep #$20
    lda.l enemy_spawned
    inc a
    sta.l enemy_spawned
    lda.l native_sp_ref
    and #$4000
    beq native_sp_no_sets_p
    sep #$20
    lda #$50
    sta.l native_pending_letter
    rep #$20
native_sp_no_sets_p:
    lda.l native_sp_ref
    and #$8000
    beq native_sp_place_done
    sep #$20
    lda.l native_pending_letter
    beq native_sp_place_done_rep
    ldy #30
    sta [tcc__r4],y
    lda #0
    sta.l native_pending_letter
native_sp_place_done_rep:
    rep #$20
native_sp_place_done:
    rts
.ENDS
