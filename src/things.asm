; ===========================================================================
;  THINGS - the monsters and items in the 3D view
; ===========================================================================
; What is shown: the nearest monster straight ahead, and the nearest one and
; the nearest items to the left, straight ahead and to the right, up to 3
; squares away. Each gets a slot; then the slots are drawn, far to near, into the
; hidden picture's six bitplanes. zbuf has the height of the wall in each
; column of the view (cast.asm), so a column of a picture is left out where
; the wall is nearer. As in C, for each 8 pixels across:
;   for (b = 0; b < 8; b++)
;       if (zbuf[x + b] <= height of a wall at the thing's distance)
;           seen |= 0x80 >> b;
;   for (each line)
;       m = mask[line] & seen;
;       for (each plane) screen = (screen & ~m) | (picture & m);
; All pictures start at a multiple of 8 pixels, so nothing has to be shifted.
; They come from tools\build65.py. This code uses window 2 (see c65.inc).

        .cpu "4510"
NSLOT   = 15                    ; 0-2 monsters: ahead, left, right. 3-5 items:
                                ; left, ahead, right, 6-8 the second of a pile;
                                ; at a chest 6-14 are up to 3 items before it

draw_things
        jsr clear_slots
        sta monvis
        jsr find_monsters
        jsr find_items
draw_slots
        lda #3                  ; far to near
        sta th_d
_d      ldy #NSLOT-1
_s      ldx s_ord,y
        lda s_d,x
        cmp th_d
        bne +
        sty th_s
        jsr draw_slot
        ldy th_s
+       dey
        bpl _s
        dec th_d
        bpl _d
        rts
clear_slots
        lda #$ff
        ldx #NSLOT-1
-       sta s_d,x               ; empty
        stz s_dy,x
        dex
        bpl -
        rts
th_add  .byte 0                 ; glide.asm: the middle is so many strips further on
; at the same distance, front to back: monsters, items, chests
s_ord   .byte 0, 1, 2, 12, 13, 14, 9, 10, 11, 6, 7, 8, 3, 4, 5

; ---------------------------------------------------------------------------
find_monsters
        lda #1
        sta th_col              ; straight ahead
        jsr mon_column
        bcc _sides
        stx monvis
        lda th_d
        cmp #1                  ; attacking: its attack picture, and a lunge,
        bne _sides              ; 3 lines nearer the party
        lda atk_t
        beq _sides
        cpx atk_m
        bne _sides
        inc s_pic
        lda #3
        sta s_dy
_sides  stz th_col
        jsr mon_column
        lda #2
        sta th_col
        ; (runs on)

; the nearest monster in column th_col, 1-3 ahead: C=1, X = monster, th_d
mon_column
        lda p_x
        sta tx
        lda p_y
        sta ty
        lda th_col              ; one to the left or right
        cmp #1
        beq _go
        bcs _right
        lda tx
        sec
        sbc rx
        sta tx
        lda ty
        sec
        sbc ry
        sta ty
        bra _go
_right  lda tx                  ; (C = 1 here)
        clc
        adc rx
        sta tx
        lda ty
        clc
        adc ry
        sta ty
_go     stz th_d
_d      inc th_d
        lda th_d
        cmp #4
        bcs _none
        cmp light
        beq +
        bcs _none               ; beyond the light
+       lda tx
        clc
        adc fx
        sta tx
        lda ty
        clc
        adc fy
        sta ty
        lda th_col
        cmp #1
        bne +
        ldx th_d                ; straight ahead a wall ends it
        lda vgcenter,x
        tax
        lda vg,x
        and #$0f
        tax
        lda solidtab,x
        bne _none
+       jsr mon_at
        bcc _d
        stx th_i
        jsr th_place
        jsr th_seen             ; all behind a wall: look further
        bcc _d
        ldy th_col
        ldx mon_slot,y
        lda th_d
        sta s_d,x
        lda th_x
        sta s_x,x
        phx
        ldx th_i
        lda m_flash,x
        plx
        sta s_fl,x
        ldy th_i
        lda m_type,y            ; picture: type * 4 + 0 near, 2, 3
        dec a
        asl a
        asl a
        ldy th_d
        clc
        adc mon_view,y
        sta s_pic,x
        ldx th_i
        sec
        rts
_none   clc
        rts
mon_slot .byte 1, 0, 2
mon_view .byte 0, 0, 2, 3
vgcenter .byte 5, 16, 27, 38

; th_x = the middle of a thing th_d ahead in column th_col
th_place
        lda th_col
        asl a
        asl a
        ora th_d
        tay
        lda th_mid,y
        sta th_x
        rts
th_mid  .byte 96, 32, 64, 72    ; (multiples of 8)
        .byte 96, 96, 96, 96
        .byte 96, 160, 128, 120
th_base .byte 113, 96, 80, 75   ; the floor there: 64 + 32 / distance
th_wall .byte 64, 32, 16, 10    ; half the height of a wall there

; C=1 if a thing at th_x, th_d can be seen (its middle or either side)
th_seen ldy th_d
        lda th_x
        sec
        sbc th_side,y
        tax
        lda th_wall,y
        cmp zbuf,x
        bcs _yes
        ldx th_x
        cmp zbuf,x
        bcs _yes
        txa
        adc th_side,y           ; (C = 0)
        tax
        lda th_wall,y
        cmp zbuf,x
_yes    rts
th_side .byte 10, 10, 6, 4

; ---------------------------------------------------------------------------
; the nearest item in each column, 0-3 ahead, and if there are more on its
; square one of them too, or with a chest up to 3. The chest itself always
; ends up in slots 3-5.
find_items
        lda #4
        sta ibest
        sta ibest+1
        sta ibest+2
        ldx #NOBJ-1
_obj    lda o_type,x
        beq _next0
        lda o_lvl,x
        cmp p_lvl
        beq +
_next0  jmp _next
+       lda o_x,x
        sec
        sbc p_x
        sta idx
        lda o_y,x
        sec
        sbc p_y
        sta idy
        ; rotate into (depth -> tmp0, lateral -> tmp1) for the facing
        lda p_dir
        beq _n
        cmp #1
        beq _e
        cmp #2
        beq _s
        lda #0                  ; west: d = -dx, i = -dy
        sec
        sbc idx
        sta tmp0
        lda #0
        sec
        sbc idy
        sta tmp1
        bra _rot
_n      lda #0                  ; north: d = -dy, i = dx
        sec
        sbc idy
        sta tmp0
        lda idx
        sta tmp1
        bra _rot
_e      lda idx                 ; east: d = dx, i = dy
        sta tmp0
        lda idy
        sta tmp1
        bra _rot
_s      lda idy                 ; south: d = dy, i = -dx
        sta tmp0
        lda #0
        sec
        sbc idx
        sta tmp1
_rot    lda tmp0
        cmp #4
        bcs _next               ; behind or too far
        cmp light               ; beyond the light?
        beq +
        bcs _next
+       lda tmp1
        inc a
        cmp #3
        bcs _next
        sta th_col
        tay
        lda tmp0
        bne +
        cpy #1                  ; beside the party: not in view
        bne _next
+       cmp ibest,y
        beq _pile
        bcs _next               ; already have a nearer one
        sta th_d
        stx th_i
        jsr th_place
        jsr th_seen
        ldx th_i
        bcc _next
        ldy th_col
        jsr pile_new
        bra _next
_pile   jsr pile_add
_next   dex
        cpx #$ff
        beq +
        jmp _obj
+
        ; (runs on)

; the pictures and places of what pile_new and pile_add have found
item_slots
        ldx #2                  ; the slots
_col    lda ibest,x
        cmp #4
        beq _nextc
        sta s_d+3,x
        stz s_fl+3,x
        tay                     ; size: 0 own square, 1-3
        lda s_pic+6,x
        beq _one
        lda s_pic+3,x
        jsr is_chest
        beq _chest
        lda ibest,x             ; two: a size smaller, side by side
        sta s_d+6,x
        stz s_fl+6,x
        lda s_x+3,x
        clc
        adc pile_dx,y
        sta s_x+6,x
        lda s_x+3,x
        sec
        sbc pile_dx,y
        sta s_x+3,x
        cpy #3
        beq +
        iny
+       lda s_pic+6,x
        jsr _pic
        sta s_pic+6,x
_one    lda s_pic+3,x
        jsr _pic
        sta s_pic+3,x
_nextc  dex
        bmi +
        jmp _col
+       rts

; a chest: it keeps its size and place, with the items in a heap before it
_chest  sty th_d
        stx th_col
        lda s_x+3,x
        sta th_x
        ldy #0                  ; place in the heap: 0 left, 1 right, 2 middle
        lda s_pic+9,x
        bne +
        ldy #3                  ; or 3: the only one
+       sty th_i
_heap   lda s_pic+6,x
        beq _done
        lda th_d
        sta s_d+6,x
        stz s_fl+6,x
        lda th_i
        asl a
        asl a
        ora th_d
        tay
        lda th_x
        clc
        adc heap_dx,y
        sta s_x+6,x
        lda heap_dy,y
        sta s_dy+6,x
        ldy th_d                ; a size smaller
        cpy #3
        beq +
        iny
+       lda s_pic+6,x
        jsr _pic
        sta s_pic+6,x
        inc th_i
        inx
        inx
        inx
        cpx #9
        bcc _heap
_done   ldx th_col
        ldy th_d
        bra _one
_pic    dec a                   ; item A, size Y -> its picture
        asl a
        asl a
        sty tmp0
        adc tmp0                ; (C = 0)
        adc #PIC_ITEM
        rts
pile_dx .byte 16, 8, 8, 8
heap_dx .char -16, -8, -8, -8   ; own square, 1-3 away
        .char 16, 8, 8, 8
        .char 0, 0, 0, 0
        .char 0, 0, 0, 0
heap_dy .byte 8, 5, 2, 2        ; this much nearer than the chest
        .byte 8, 5, 2, 2
        .byte 13, 8, 4, 3
        .byte 10, 6, 3, 2

; item X is the first in column Y, th_d away with its middle at th_x
pile_new
        lda th_d
        sta ibest,y
        lda o_type,x
        sta s_pic+3,y           ; (the item, for now)
        lda #0
        sta s_pic+6,y
        sta s_pic+9,y
        sta s_pic+12,y
        lda th_x
        sta s_x+3,y
        rts
; one more in front, the others move up
pile_add
        lda s_pic+9,y
        sta s_pic+12,y
        lda s_pic+6,y
        sta s_pic+9,y
        lda o_type,x
        sta s_pic+6,y
        jsr is_chest
        bne +
        lda s_pic+3,y           ; a chest: change places with the first
        sta s_pic+6,y
        lda o_type,x
        sta s_pic+3,y
+       rts

is_chest                        ; Z = 1 if item A is a chest
        cmp #IT_CHEST
        beq +
        cmp #IT_OPENCH
+       rts


; ---------------------------------------------------------------------------
; slot X, th_d squares away
dstp    = $30                   ; the hidden picture
picp    = $32                   ; the picture's next strip
pl_p    = $34                   ; the plane's bytes in it
p4_p    = $36                   ; plane 4's: its brighter colours
b_seen  = $40
b_cnt   = $41                   ; lines
b_all   = $42                   ; the same, before the bottom of the view cut them off
b_top   = $43
b_x     = $44                   ; strip of the view
b_w     = $5b
b_pl    = $5c

draw_slot
        lda s_fl,x
        sta th_fl
        lda s_x,x
        lsr a
        lsr a
        lsr a
        clc
        adc th_add
        sta b_x
        jsr boss_check          ; Y = picture (boss.asm)
        clc
        lda b_x
        adc pic_x,y             ; left edge
        sta b_x
        lda th_y                ; top edge: from the floor
        sec
        sbc pic_t,y
        clc
        adc s_dy,x
        sta b_top
        lda pic_w,y
        sta b_w
        lda pic_lo,y
        sta picp
        lda pic_hi,y
        sta picp+1
        lda pic_bank,y
        jsr set_win2
_strip  ldy #1
        lda (picp),y
        sta b_all
        sta b_cnt
        beq _next
        lda b_x                 ; left or right of the view?
        cmp #24
        bcs _next
        asl a                   ; which of its columns are in front of the wall
        asl a
        asl a
        tax
        lda th_lim
        ldy #8
-       cmp zbuf,x              ; C = 1: seen
        rol b_seen
        inx
        dey
        bne -
        lda b_seen
        beq _next
        jsr strip
_next   lda b_all               ; the next one: 2 + 6 * lines
        asl a
        adc b_all               ; (C = 0)
        ldx #0
        asl a
        bcc +
        inx
        clc
+       adc #2
        bcc +
        inx
        clc
+       adc picp
        sta picp
        txa
        adc picp+1
        sta picp+1
        inc b_x
        dec b_w
        bne _strip
        lda #0
        jsr set_win2
        lda #MAIN_BANK
        jmp setbank

strip   lda (picp),z            ; its first line
        clc
        adc b_top
        cmp #128
        bcc +
        rts
+       tax
        clc                     ; not below the view
        adc b_cnt
        bcs _cut
        cmp #129
        bcc +
_cut    txa
        eor #$ff
        sec
        adc #128                ; 128 - first line
        sta b_cnt
+       txa                     ; its place: row * 192 + strip * 8, line in Z
        lsr a
        lsr a
        lsr a
        tay
        lda b_x
        asl a
        asl a
        asl a
        clc
        adc r192_lo,y
        sta st_lo
        lda r192_hi,y
        adc #$a0
        sta st_hi
        txa
        and #7
        sta st_z
        lda picp                ; the mask
        clc
        adc #2
        sta pl_p
        lda picp+1
        adc #0
        sta pl_p+1
        ldy b_cnt
        dey
-       lda (pl_p),y
        and b_seen
        sta MB,y
        dey
        bpl -
        lda pl_p                ; plane 4 comes last: + 5 * lines
        sta p4_p
        lda pl_p+1
        sta p4_p+1
        ldx #5
-       lda p4_p
        clc
        adc b_all
        sta p4_p
        bcc +
        inc p4_p+1
+       dex
        bne -
        lda #BACK_BANK
        jsr setbank16
        lda #0
        sta b_pl
_plane  jsr pl_next
        ldx #0
        lda th_fl
        bne _flash
-       lda (dstp),z            ; x ^ ((x ^ picture) & mask)
        eor (pl_p),y
        and MB,y
        eor (dstp),z
        sta (dstp),z
        iny
        cpy b_cnt
        beq _done
        inz
        cpz #8
        bne -
        jsr nextrow
        bra -
_flash
-       lda (pl_p),y            ; just hit: the brighter half of the colours white
        ora (p4_p),y
        eor (dstp),z
        and MB,y
        eor (dstp),z
        sta (dstp),z
        iny
        cpy b_cnt
        beq _done
        inz
        cpz #8
        bne -
        jsr nextrow
        bra -
_done   inc b_pl
        lda b_pl
        cmp #4
        bcc _plane
        bne _five
        ldz #0
        lda #BACK_BANK + 1      ; planes 4 and 5 are further on
        jsr setbank16
        lda st_hi
        sec
        sbc #$20
        sta st_hi
        bra _plane
_five   cmp #6
        beq _end
        jsr pl_next             ; plane 5: the mask
-       lda (dstp),z
        ora MB,y
        sta (dstp),z
        iny
        cpy b_cnt
        beq _done
        inz
        cpz #8
        bne -
        jsr nextrow
        bra -
_end    ldz #0
        rts

; dstp = the strip in plane b_pl, pl_p = the picture's next plane, Y = 0, Z = line
pl_next lda pl_p
        clc
        adc b_all
        sta pl_p
        bcc +
        inc pl_p+1
+       lda st_lo
        sta dstp
        ldx b_pl
        lda pl_off,x
        clc
        adc st_hi
        sta dstp+1
        ldy #0
        ldz st_z
        rts
pl_off  .byte range(6) * >VPLANE

nextrow ldz #0
        lda dstp
        clc
        adc #192
        sta dstp
        bcc +
        inc dstp+1
+       rts
st_lo   .byte 0
st_hi   .byte 0
st_z    .byte 0
th_y    .byte 0
        .cerror draw_slot < $4000, "the pictures' code must not lie in window 2"
