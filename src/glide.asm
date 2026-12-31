; ===========================================================================
;  GLIDE - the pictures on the way from square to square
; ===========================================================================
; After a step or a quarter turn the view does not jump to the new place: two pictures
; from places in between come first. There are only 6 such places (tools\glide65.py),
; so where their rays go, their floor and where things stand is worked out in advance.
; A step back is one forward, seen from the old square, with the places in reverse; the same
; with left and right. As in C:
;   render() {
;       if (the party is one step or turn away from the last still picture && gliding is on)
;           list of places = places[kind of move];
;       if (there is another place in the list) {
;           draw what is seen from it; redraw = 1; return;      // the game goes on meanwhile
;       }
;       draw the still picture as always;
;   }
; These pictures are coarser: rays 2 pixels wide, and lines in twos:
;   copy the place's floor and ceiling to the hidden picture;
;   for (c = 0; c < 96; c++) follow ray c to its wall;
;   pits, plates and teleporters, in plain colours;
;   for (s = 0; s < 24; s++) {                              // strips of 4 rays
;       texels of rays 0 and 1, 2 and 3 -> 64 bytes each, two in a byte;
;       those -> 4 bitplanes, by table;
;       an open door over them;
;   }
;   monsters and items, far to near (things.asm)
; This code uses window 2, so it must not lie there.

        .cpu "4510"
; zero page
g_c     = $5b                   ; ray 0-95
g_row   = $5c                   ; row 0-63 of 2 lines
g_v     = $40                   ; what goes into the 4 planes
g_m     = $44                   ; and where
g_lo    = $bc                   ; the strip's rows: the first with a wall, with only wall,
g_a     = $bd
g_b     = $be                   ; the end of these, and of all
g_e     = $bf
g_t     = $c1                   ; the ray's texture, size, column
g_q     = $c2
g_x     = $c3
g_n     = $c4

; one picture's data, in buffers
g_sq    = PB                    ; the place's squares, while filling the grid
g_buf   = PB                    ; the texels: rays 0 and 1, + 64: 2 and 3
gr_t    = VIEWBUF               ; where each ray ends: texture,
gr_q    = VIEWBUF + 96          ; size,
gr_x    = VIEWBUF + 192         ; column of the texture
gd_q    = VIEWBUF + 288         ; the first open door on the way, 0: none
gd_x    = VIEWBUF + 384
g_grid  = VIEWBUF + 480         ; what is on each square
g_mo    = VIEWBUF + 528         ; where things can stand
g_near  = VIEWBUF + 656         ; items near the party
NNEAR   = 32
GROWS   = $3000                 ; in GTAB_BANK: rows of the textures for each size (gv_*)

gl_off  .byte 0                 ; 1: no gliding (key P)
gl_on   .byte 0                 ; 1: on the way
gl_i    .byte 0                 ; place in gl_places
gl_x    .byte 0                 ; the last still picture's place
gl_y    .byte 0
gl_d    .byte 0
gl_l    .byte 0
gb_x    .byte 0                 ; the base square: the places are relative to it
gb_y    .byte 0
gb_d    .byte 0
; moves: 0 forward, 1 right, 2 back, 3 left, 4 turn right, 5 turn left
gl_places .byte 0, 1, 2, 3, 1, 0, 3, 2, 4, 5, 5, 4
gl_new  .byte 1, 1, 0, 0, 0, 1  ; 1: the base is the new place, 0: the old one
        .if TEST
gl_hold .byte 0                 ; n: stay at picture n of a move (test key)
        .endif

; C = 1: a picture on the way has been drawn. C = 0: draw the still one
glide   lda fullscreen          ; (behind a full page)
        bne _still
        lda gl_on
        bne _on
        lda gl_off
        bne _still
        jsr gl_which
        bcc _still
        inc gl_on
        .if TEST
        lda gl_hold
        beq _draw
        dec a
        clc
        adc gl_i
        sta gl_i
        jsr gl_draw
        stz redraw
        sec
        rts
        .endif
_draw   jsr gl_draw
        lda #1
        sta redraw
        sec
        rts
_on     .if TEST
        lda gl_hold
        bne _held
        .endif
        inc gl_i
        lda gl_i                ; the second one, or that was it
        lsr a
        bcs _draw
_still  lda p_x
        sta gl_x
        lda p_y
        sta gl_y
        lda p_dir
        sta gl_d
        lda p_lvl
        sta gl_l
        stz gl_on
        clc
        rts
        .if TEST
_held   sec
        rts
        .endif

; C = 1: the party has just made a step or a turn. gl_i = its first place, gb_* = the base
gl_which
        lda p_lvl
        cmp gl_l
        bne _no
        lda p_x
        sec
        sbc gl_x
        sta tmp0
        lda p_y
        sec
        sbc gl_y
        sta tmp1
        lda p_dir
        sec
        sbc gl_d
        and #3
        beq _step
        ldx #4
        cmp #1
        beq +
        inx
        cmp #3
        bne _no
+       lda tmp0
        ora tmp1
        beq _yes
_no     clc
        rts
_step   ldx #3
-       lda dir_dx,x
        cmp tmp0
        bne +
        lda dir_dy,x
        cmp tmp1
        beq _is
+       dex
        bpl -
        bra _no
_is     txa
        sec
        sbc p_dir
        and #3
        tax
_yes    txa
        asl a
        sta gl_i
        lda gl_new,x
        beq _old
        lda p_x
        sta gb_x
        lda p_y
        sta gb_y
        lda p_dir
        sta gb_d
        sec
        rts
_old    lda gl_x
        sta gb_x
        lda gl_y
        sta gb_y
        lda gl_d
        sta gb_d
        sec
        rts

; ---------------------------------------------------------------------------
gl_draw
        ldx gl_i
        ldy gl_places,x
        sty g_n
        ; the place's lists
        lda gp_bank,y
        jsr set_win2
        lda gp_sq_lo,y
        sta rp
        lda gp_sq_hi,y
        sta rp+1
        lda gp_mo_lo,y
        sta vtp
        lda gp_mo_hi,y
        sta vtp+1
        ldy #127
-       lda (rp),y
        sta g_sq,y
        lda (vtp),y
        sta g_mo,y
        dey
        bpl -
        lda #0
        jsr set_win2

        ; what is on its squares
        ldx #0
_sq     stx g_c
        txa
        asl a
        tax
        lda g_sq+2,x            ; how far away: beyond the light?
        cmp light
        beq +
        lda #$ff
        bcs _put
+       lda g_sq+1,x
        jsr gl_xy
        ldx tx
        ldy ty
        jsr cellat
        jsr cell_kind
_put    ldx g_c
        sta g_grid,x
        inx
        cpx g_sq
        bne _sq
        lda #$ff                ; the end of the rays: always dark
        sta g_grid,x
        ldy g_n
        lda gp_bank,y
        jsr set_win2

        ; the rays
        lda gp_ray_lo,y
        sta srcp2
        lda gp_ray_hi,y
        sta srcp2+1
        stz g_c
_ray    ldy g_c
        lda (srcp2),y
        sta rp
        tya
        tax
        clc
        adc #96
        tay
        lda (srcp2),y
        sta rp+1
        ldy #0
        tya
        sta gd_q,x
_walk   lda (rp),y              ; the next square on it
        tax
        lda g_grid,x
        bne _some
_pass   iny
        iny
        iny
        bra _walk
_some   bmi _hit
        cmp #5
        bne _pass
        iny                     ; open door: where its picture has no opening it is a wall
        lda (rp),y
        tax
        iny
        lda (rp),y
        cpx #GFAR + 1
        bcs +
        and #31
        tax
        lda open32,x
        bra _o
+       and #63
        tax
        lda open64,x
_o      beq _solid
        ldx g_c                 ; elsewhere it is drawn later
        lda gd_q,x
        bne +
        lda (rp),y
        sta gd_x,x
        dey
        lda (rp),y
        sta gd_q,x
        iny
+       iny
        bra _walk
_solid  dey
        dey
        lda #$80 + OPEN_TEX
_hit    and #$7f
        ldx g_c
        sta gr_t,x
        iny
        lda (rp),y
        sta gr_q,x
        pha
        iny
        lda (rp),y
        sta gr_x,x
        ply
        lda gv_h,y              ; for the monsters
        asl a
        tay
        txa
        asl a
        tax
        tya
        sta zbuf,x
        sta zbuf+1,x
        ldx g_c
        inx
        stx g_c
        cpx #96
        bne _ray
        tmark 0

        lda #0                  ; (lv_pal lies in window 2)
        jsr set_win2
        jsr view_wait
        lda lv_pal
        ora dark
        sta pal_new
        ; floor and ceiling: planes 0, 1, 3 without two rows of characters at the horizon;
        ; 2 is the same as 1. Those two rows are always the same (BGP)
        stz dl
        lda #<1344
        sta dl_n
        lda #>1344
        sta dl_n+1
        lda g_n
        clc
        adc #GFLOOR_BANK
        ldx #7
        jsr gl_floor
        lda #<384
        sta dl_n
        lda #>384
        sta dl_n+1
        lda #BGP_BANK
        ldx #11
        jsr gl_floor
        jsr clear45

        ldy g_n
        lda gp_bank,y
        jsr set_win2
        lda #BACK_BANK
        jsr setbank16
        jsr gl_flat
        jsr gl_walls
        lda #0
        jsr set_win2
        lda #MAIN_BANK
        jsr setbank
        tmark 1
        jsr gl_things
        tmark 3
        jmp gfx_commit
srcp2   = vtp

; pieces X, X-1 ... of the floor (4 or 8) by DMA from block A
gl_floor
        pha
        lsr a
        lsr a
        lsr a
        sta dl_sb
        lda #`(BACK_PG * 256)
        sta dl_db
        pla
        and #7
        asl a
        asl a
        asl a
        asl a
        asl a
        sta tmp0
        lda _last-7,x
        sta tmp1
-       lda _s_lo,x
        sta dl_s
        lda _s_hi,x
        clc
        adc tmp0
        sta dl_s+1
        lda _d_lo,x
        sta dl_d
        lda _d_hi,x
        sta dl_d+1
        jsr dma
        dex
        cpx tmp1
        bne -
        rts
_last   .byte $ff, 0, 0, 0, 7
_src    = [0, 1344, 2688, 4032, 2688, 4032, 5376, 6720, 1344, 1344 + VPLANE, 1344 + VPLANE * 2, 1344 + VPLANE * 3]
_dst    = [0, 1728, VPLANE, VPLANE + 1728, VPLANE * 2, VPLANE * 2 + 1728, VPLANE * 3, VPLANE * 3 + 1728, 1344, 1344 + VPLANE, 1344 + VPLANE * 2, 1344 + VPLANE * 3]
_s_lo   .byte <_src
_s_hi   .byte >_src
_d_lo   .byte <_dst
_d_hi   .byte >((BACK_PG * 256 & $ffff) + _dst)

; tx, ty = the square with key A: (ahead + 4) * 16 + to the right + 8, from the base
gl_xy   pha
        and #15
        sec
        sbc #8
        sta tmp0
        pla
        lsr a
        lsr a
        lsr a
        lsr a
        sec
        sbc #4
        tay                     ; north: x + right, y - ahead
        ldx gb_d
        lda tmp0
        cpx #1
        beq +
        cpx #3
        bne ++
+       tya                     ; east: x + ahead, y + right
        ldy tmp0
+       cpx #2                  ; south and west: the opposite
        bcc +
        neg a
+       clc
        adc gb_x
        sta tx
        tya
        cpx #0
        beq +
        cpx #3
        bne ++
+       neg a
+       clc
        adc gb_y
        sta ty
        rts

; ---------------------------------------------------------------------------
; d0-d3 = row A (of 2 lines) of strip cstrip, Z = its line there
gl_dst  pha
        lsr a
        lsr a
        tay
        lda cstrip
        asl a
        asl a
        asl a
        clc
        adc r192_lo,y
        sta d0
        sta d1
        sta d2
        sta d3
        lda r192_hi,y
        adc #$a0
        sta d0+1
        clc
        adc #>VPLANE
        sta d1+1
        adc #>VPLANE
        sta d2+1
        adc #>VPLANE
        sta d3+1
        pla
        and #3
        asl a
        taz
        rts

; both lines of a row: g_v goes into the planes where g_m has 1s
gl_put  lda g_m
        cmp #$ff
        beq _all
        .for p in d0, d1, d2, d3
        lda (p),z
        eor g_v+(p-d0)/2
        and g_m
        eor (p),z
        sta (p),z
        inz
        lda (p),z
        eor g_v+(p-d0)/2
        and g_m
        eor (p),z
        sta (p),z
        dez
        .next
        bra gl_next
_all    .for p in d0, d1, d2, d3
        lda g_v+(p-d0)/2
        sta (p),z
        inz
        sta (p),z
        dez
        .next
        ; and on to the next row
gl_next inc g_row
        inz
        inz
        cpz #8
        bne +
        ldz #0
        jmp nextrow4
+       rts

; ---------------------------------------------------------------------------
; pits, plates and teleporters: for each strip the rows of its left and right half
gl_flat ldy g_n
        lda gp_fl_lo,y
        sta rp
        lda gp_fl_hi,y
        sta rp+1
_thing  ldz #0
        lda (rp),z
        cmp #$ff
        beq _r
        tax
        ldy #1
        lda (rp),y
        sta cstrip
        iny
        lda (rp),y
        sta g_c
        lda g_grid,x
        beq _skip
        cmp #5
        bcs _skip
        sta g_t
        lda #3
        jsr _add
_strip  ldy #0
        lda (rp),y              ; the first row of either
        sta g_lo
        ldy #2
        cmp (rp),y
        bcc +
        lda (rp),y
+       sta g_row
        ldy #1                  ; and the last
        lda (rp),y
        ldy #3
        cmp (rp),y
        bcs +
        lda (rp),y
+       sta g_e
        sec
        sbc g_row
        lsr a
        lsr a
        adc g_row
        sta g_a                 ; the first quarter is another colour
        lda g_row
        jsr gl_dst
        ldx g_t
        lda flat_far-1,x
        jsr _colour
_row    lda g_row
        cmp g_a
        bne +
        ldx g_t
        lda flat_col-1,x
        jsr _colour
+       lda #0
        sta g_m
        ldy #0
        lda #$f0
        jsr _half
        ldy #2
        lda #$0f
        jsr _half
        jsr gl_put
        lda g_row
        cmp g_e
        bcc _row
        ldz #0
        lda #4
        jsr _add
        inc cstrip
        dec g_c
        bne _strip
        bra _thing
_skip   lda g_c
        asl a
        asl a
        adc #3
        jsr _add
        bra _thing
_r      rts
_half   tax
        lda g_row
        cmp (rp),y
        bcc _r
        iny
        cmp (rp),y
        bcs _r
        txa
        tsb g_m
        rts
_add    clc
        adc rp
        sta rp
        bcc _r
        inc rp+1
        rts
_colour ldx #0                  ; colour A -> g_v
-       lsr a
        ldy #0
        bcc +
        dey
+       sty g_v,x
        inx
        cpx #4
        bne -
        rts
flat_far .byte 6, 9, 15, 4      ; pit, plate, teleporter and its second picture
flat_col .byte 0, 8, 15, 15

; ---------------------------------------------------------------------------
; the walls, strip by strip
gl_walls
        lda #GTAB_BANK
        jsr set_win2
        stz cstrip
        stz g_c
_strip  ldx g_c
        ldy gr_q,x
        lda gv_h,y
        sta g_h
        ldy gr_q+1,x
        lda gv_h,y
        sta g_h+1
        ldy gr_q+2,x
        lda gv_h,y
        sta g_h+2
        ldy gr_q+3,x
        lda gv_h,y
        sta g_h+3
        jsr _range
        ldx g_c                 ; the texels
        lda #0
        jsr gl_pair
        lda g_c
        inc a
        inc a
        tax
        lda #64
        jsr gl_pair
        lda #BACK_BANK
        jsr setbank16
        jsr gl_tabs
        lda g_lo                ; rows where not all of the rays have their wall yet
        sta g_row
        jsr gl_dst
-       lda g_row
        cmp g_a
        beq +
        jsr _part
        bra -
+       jsr gl_full
-       lda g_row
        cmp g_e
        beq +
        jsr _part
        bra -
+       ldz #0

        ldx g_c                 ; an open door over them?
        lda gd_q,x
        ora gd_q+1,x
        ora gd_q+2,x
        ora gd_q+3,x
        beq +
        jsr gl_door
+       inc cstrip
        lda g_c
        clc
        adc #4
        sta g_c
        cmp #96
        bne _strip
        rts

; g_lo, g_a, g_b, g_e from the four heights
_range  lda g_h
        sta g_lo                ; (the tallest)
        sta g_a                 ; (and the lowest)
        ldx #3
-       lda g_h,x
        cmp g_lo
        bcc +
        sta g_lo
+       cmp g_a
        bcs +
        sta g_a
+       dex
        bne -
        lda g_a
        clc
        adc #32
        sta g_b
        lda #32
        sec
        sbc g_a
        sta g_a
        lda g_lo
        clc
        adc #32
        sta g_e
        lda #32
        sec
        sbc g_lo
        sta g_lo
        rts

; one row where only some rays have a wall
_part   lda g_row
        sec
        sbc #31
        beq +
        bcs ++
+       lda #32
        sec
        sbc g_row
+       sta g_m
        ldx #0
        ldy #0
-       lda g_h,x               ; C = 1: this one has
        cmp g_m
        tya
        rol a
        tay
        inx
        cpx #4
        bne -
        lda _mask,y
        sta g_m
        jsr gl_vals
        jmp gl_put
_mask   .byte 0, 3, 12, 15, 48, 51, 60, 63, 192, 195, 204, 207, 240, 243, 252, 255

; row g_row of g_buf -> 4 planes
gl_vals ldy g_row
        ldx g_buf,y
        lda g_buf+64,y
        tay
gl_vt   .for p := 0, p < 4, p += 1
        lda $2000 + p * 256,x   ; (gl_tabs changes the addresses)
        ora $2400 + p * 256,y
        sta g_v+p
        .next
        rts

; rows g_row to g_b - 1: all wall
gl_full ldy g_row
        ldx g_buf,y
        lda g_buf+64,y
        tay
gl_ft   .for p := 0, p < 4, p += 1
        lda $2000 + p * 256,x
        ora $2400 + p * 256,y
        sta (d0+p*2),z
        inz
        sta (d0+p*2),z
        dez
        .next
        inc g_row
        inz
        inz
        cpz #8
        beq _cell
-       lda g_row
        cmp g_b
        bne gl_full
        rts
_cell   ldz #0
        jsr nextrow4
        bra -

; the tables gl_vals and gl_full use: g_bright, + 1 for the left and right two rays
gl_tabs lda g_bright
        asl a
        ora g_bright+1
        cmp _now
        beq _r
        sta _now
        ldx #3
-       txa
        ora #$20
        ldy g_bright
        beq +
        ora #$08
+       ldy _vals,x
        sta gl_vt+2,y
        ldy _full,x
        sta gl_ft+2,y
        txa
        ora #$24
        ldy g_bright+1
        beq +
        ora #$08
+       ldy _vals,x
        sta gl_vt+5,y
        ldy _full,x
        sta gl_ft+5,y
        dex
        bpl -
_r      rts
_now    .byte 0
_vals   .byte range(4) * 8
_full   .byte range(4) * 12

; ---------------------------------------------------------------------------
; the open door in the strip's rays: colour 0 is its opening
gl_door ldx #3
        ldy g_c
        iny
        iny
        iny
-       phy
        lda gd_q,y
        tay
        lda gv_h,y              ; (0 for none)
        sta g_h,x
        ply
        dey
        dex
        bpl -
        jsr gl_walls._range
        stz g_bright
        stz g_bright+1
        ldy g_lo
        lda #0
-       sta g_buf,y
        sta g_buf+64,y
        iny
        cpy g_e
        bne -
        ldx #0
_ray    stx g_k
        txa
        clc
        adc g_c
        tay
        lda gd_q,y
        beq _none
        sta g_q
        lda gd_x,y
        sta g_x
        lda #OPEN_TEX
        sta g_t
        txa
        and #1
        sta c_odd
        txa
        lsr a
        tay
        jsr gl_shade
        tya
        lsr a
        ror a
        lsr a                   ; 0 or 64
        jsr gl_one
_none   ldx g_k
        inx
        cpx #4
        bne _ray
        lda #BACK_BANK
        jsr setbank16
        jsr gl_tabs
        lda g_lo
        sta g_row
        jsr gl_dst
_row    jsr gl_vals
        lda g_v
        ora g_v+1
        ora g_v+2
        ora g_v+3
        sta g_m
        beq _open
        jsr gl_put
        bra _next
_open   jsr gl_next
_next   lda g_row
        cmp g_e
        bne _row
        ldz #0
        rts

; the brightest shade is made from the next one's texture: g_bright,y = 1 for size g_q, column g_x
gl_shade
        lda g_q
        cmp #GFAR + 1
        bcc +
        lda g_x
        and #64
        bne +
        lda #1
        sta g_bright,y
+       rts

; ---------------------------------------------------------------------------
; rays X and X+1 -> g_buf + A (0 or 64), the first in the high halves
gl_pair sta g_to
        stx g_k
        ldy #0
        cmp #0
        beq +
        iny
+       lda #0
        sta g_bright,y
        lda gr_q+1,x
        sta g_q
        lda gr_x+1,x
        sta g_x
        lda gr_t+1,x
        sta g_t
        cmp #$7f
        beq +
        jsr gl_shade
+       lda gr_t,x
        cmp #$7f
        beq _apart
        lda gr_q,x
        cmp #GFAR + 1
        bcc +
        lda gr_x,x
        and #64
        bne +
        lda #1
        sta g_bright,y
+       lda gr_t,x              ; the same texture in nearly the same size: both at once
        cmp g_t
        bne _apart
        lda gr_q,x
        cmp #GFAR + 1
        rol ct0
        lda g_q
        cmp #GFAR + 1
        rol a
        eor ct0
        and #1
        bne _apart
        lda gr_q,x
        sec
        sbc g_q
        beq _both
        bcs +
        inc a
        beq _both
        bra _apart
+       dec a
        beq _taller
_apart  jmp _two
_taller ldy gr_q,x              ; the taller one's rows for both
        bra +
_both   ldy g_q
+       jsr gl_rows
        sta _rows+1
        stx _rows+2
        jsr gl_tex              ; the second ray
        lda srcp
        sta _t1+1
        lda srcp+1
        sta _t1+2
        ldx g_k
        lda gr_x,x              ; and the first (in the same block)
        sta g_x
        lda gr_q,x
        sta g_q
        jsr gl_tex
        lda srcp
        sta _t0+1
        lda srcp+1
        sta _t0+2
        lda c_low
        cmp _low
        beq +
        sta _low
        asl a                   ; how to get each one's half (wfetch: 4 bytes of code)
        asl a
        asl a
        tax
        ldy #0
-       lda wfetch,x
        sta _o0,y
        lda wfetch+4,x
        sta _o1,y
        inx
        iny
        cpy #4
        bne -
+       lda g_to
        sta _to+1
        lda g_n
        clc
        adc #32
        sta _end+1
        lda #32
        sec
        sbc g_n
        tay
_rows   ldx $ffff,y
_t0     lda $ffff,x
_o0     and #$f0
        nop
        nop
        sta ct0
_t1     lda $ffff,x
_o1     lsr a
        lsr a
        lsr a
        lsr a
        ora ct0
_to     sta g_buf,y
        iny
_end    cpy #0
        bne _rows
        rts
_low    .byte 0

_two    lda g_to                ; one after the other
        sta _clr+1
        ldy g_lo
        lda #0
_clr    sta g_buf,y
        iny
        cpy g_e
        bne _clr
        lda #1
        sta c_odd
        lda g_to
        jsr gl_one
        ldx g_k
        lda gr_t,x
        sta g_t
        lda gr_q,x
        sta g_q
        lda gr_x,x
        sta g_x
        stz c_odd
        lda g_to
        ; (runs on)

; ray g_t, g_q, g_x into the c_odd (0 high, 1 low) halves of g_buf + A, which are 0
gl_one  sta _from+1
        sta _to+1
        lda g_t
        cmp #$7f                ; darkness
        beq _r
        ldy g_q
        jsr gl_rows
        sta _rows+1
        stx _rows+2
        jsr gl_tex
        lda srcp
        sta _tx+1
        lda srcp+1
        sta _tx+2
        lda c_low
        asl a
        ora c_odd
        asl a
        asl a
        tax
        ldy #0
-       lda wfetch,x
        sta _op,y
        inx
        iny
        cpy #4
        bne -
        lda g_n
        clc
        adc #32
        sta _end+1
        lda #32
        sec
        sbc g_n
        tay
_rows   ldx $ffff,y
_tx     lda $ffff,x
_op     and #$f0
        nop
        nop
_from   ora g_buf,y
_to     sta g_buf,y
        iny
_end    cpy #0
        bne _rows
_r      rts

; size Y: XA = its table of rows, g_n = rows above and below the middle
gl_rows lda gv_h,y
        sta g_n
        lda gv_lo,y
        ldx gv_hi,y
        rts

; srcp = column g_x of texture g_t for size g_q, in window 1, c_low = its half of the bytes
; (packed like that for the still picture: tex_at in cast.asm)
gl_tex  stz srcp
        lda g_t
        ldy #0
        lsr a
        bcc +
        iny
+       sty c_low
        ldy g_q
        cpy #GFAR + 1
        bcs _near
        lsr a                   ; far: 32 texels a column
        pha
        lda g_x
        bcc +
        ora #$80
+       lsr a
        ror srcp
        lsr a
        ror srcp
        lsr a
        ror srcp
        ora #$a0
        sta srcp+1
        pla
        clc
        adc #MIP_BANK
        bra _set
_near   lsr a                   ; 64
        pha
        lda g_x
        and #63
        bcc +
        ora #64
+       lsr a
        ror srcp
        lsr a
        ror srcp
        ora #$a0
        sta srcp+1
        pla
        clc
        adc #TEX_BANK
_set    cmp bank
        beq +
        jmp setbank
+       rts

; ---------------------------------------------------------------------------
; monsters and items: g_mo has the places far to near
gl_things
        ldy #0                  ; the items near the party
        ldx #NOBJ-1
_obj    lda o_type,x
        beq _next
        lda o_lvl,x
        cmp p_lvl
        bne _next
        lda o_x,x
        sec
        sbc gb_x
        clc
        adc #4
        cmp #9
        bcs _next
        lda o_y,x
        sec
        sbc gb_y
        clc
        adc #4
        cmp #9
        bcs _next
        txa
        sta g_near,y
        iny
        cpy #NNEAR
        beq +
_next   dex
        cpx #$ff
        bne _obj
+       sty g_nn
        ldx #0
_place  stx g_k
        lda g_mo,x              ; square, distance, strip, floor, wall, size
        cmp #$ff
        beq _r
        ldy g_mo+1,x
        cpy light
        beq +
        bcs _nextp
+       jsr gl_xy
        ldx g_k
        lda g_mo+2,x
        sec
        sbc #12
        sta th_add
        lda g_mo+3,x
        sta g_y
        lda g_mo+4,x
        sta g_lim
        lda g_mo+5,x
        sta g_size
        jsr clear_slots
        lda #4
        sta ibest
        sta ibest+1
        sta ibest+2
        ldy #0
_item   cpy g_nn
        beq _items
        ldx g_near,y
        lda o_x,x
        cmp tx
        bne _nexti
        lda o_y,x
        cmp ty
        bne _nexti
        phy
        ldy #1                  ; (the middle one of the still picture's columns)
        lda ibest,y
        cmp #4
        bne +
        lda g_size
        sta th_d
        lda #96
        sta th_x
        jsr pile_new
        bra ++
+       jsr pile_add
+       ply
_nexti  iny
        bra _item
_items  jsr mon_at
        bcc +
        lda g_size
        sta s_d
        tay
        lda #96
        sta s_x
        lda m_flash,x
        sta s_fl
        lda m_type,x
        dec a
        asl a
        asl a
        clc
        adc mon_view,y
        sta s_pic
+       lda ibest+1             ; (a chest and its heap)
        cmp #4
        beq +
        jsr item_slots
+       jsr draw_slots
        stz th_add
_nextp  lda g_k
        clc
        adc #6
        tax
        bra _place
_r      rts

g_h     .byte 0, 0, 0, 0        ; the strip's walls: rows above the middle
g_bright .byte 0, 0
g_k     .byte 0
g_to    .byte 0
g_nn    .byte 0
g_size  .byte 0
g_y     .byte 0                 ; line of the floor there
g_lim   .byte 0                 ; half the height of a wall there
        .cerror glide < $4000, "the glide's code must not lie in window 2"
