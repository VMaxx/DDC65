; ===========================================================================
;  CAST - the 3D view: textured walls, ray cast from the party's square
; ===========================================================================
; The method is the X16 version's, but this picture has bitplanes. So the view is made
; in strips 8 pixels wide. As in C:
;   copy the finished floor and ceiling to the hidden picture;
;   for (s = 0; s < 24; s++) {
;       for (each of the strip's 8 columns)
;           for (r = ray[c]; !solid(grid[r->square]); r++)
;               if (grid[r->square]) remember(r);       // pit, plate, open door...
;       lo, hi = the lines that are not just floor or ceiling;
;       for (each column)                               // into PB, 4 bits a pixel
;           floor and ceiling, wall, what was remembered, far to near;
;       turn lines lo to hi of PB into 4 bitplanes;
;   }
; That is slow, so it is only done for strips with something special in them (rays8). The
; others are copied: strip8 plain walls, face and arch what is one step ahead, floor pits,
; plates and teleporters.
; The rays, textures and tables are made by tools\build65.py. This code uses window
; 2, so it must not lie there itself.

        .cpu "4510"
cgp     = $30                   ; the map, while filling the grid
cgs     = $32                   ; start of its row
rp      = $30                   ; the column's ray
srcp    = $30                   ; column of the floor and ceiling, or of a texture
vtp     = $32                   ; line -> line of the texture
d0      = $34                   ; the planes
d1      = $36
d2      = $38
d3      = $3a
ccol    = $40                   ; column of the view
cstrip  = $bb
ck      = $bc                   ; column of the strip, 0-7
clo     = $bd                   ; first line to make
chi     = $be                   ; and the one after the last
cline   = $bf
ct0     = $c0
ct1     = $c1
ct2     = $c2
ct3     = $c3
cq      = $5b                   ; how a wall is scaled
cx      = $5c                   ; texture column
ctex    = $b3                   ; texture
cend    = $b4
csp     = $b5
cpn     = $c4                   ; new number of things remembered

cast_view
        jsr cast_grid
        jsr view_wait
        lda lv_pal              ; its colours: by level and torchlight
        ora dark
        sta pal_new
        lda #0
        sta anim_on
        sta dl                  ; floor and ceiling in planes 0-3
        sta dl_n
        sta dl_s
        sta dl_d
        lda #>(VPLANE * 4)
        sta dl_n+1
        lda #>(BGP_BANK * 32 * 256)
        sta dl_s+1
        lda #`(BGP_BANK * 32 * 256)
        sta dl_sb
        lda #>(BACK_PG * 256)
        sta dl_d+1
        lda #`(BACK_PG * 256)
        sta dl_db
        jsr dma
        jsr clear45
        lda #0
        sta nearw
        sta cstrip
        sta ccol
_strip  ldx #2                  ; the faces: strips 0-3, 4-19 and 20-23 look at different ones
        lda cstrip
-       cmp ng_strip,x
        beq _group
        dex
        bpl -
        bra +
_group  jsr group
+       ldx nearw
        beq _free
        bmi _door
        dex
        txa
        jsr face
        bra _next
_door   lda cstrip
        clc
        adc nearadd
        tax
        lda nd_solid,x
        cmp #$ff
        bne +
        lda #OPEN_TEX           ; no opening here
        jsr face
        bra _next
+       jsr strip8
        jsr arch
        bra _next
_free   jsr strip8
_next   lda ccol
        clc
        adc #8
        sta ccol
        inc cstrip
        lda cstrip
        cmp #24
        beq +
        jmp _strip
+       lda #0
        jsr set_win2
        lda #MAIN_BANK
        jmp setbank

; wait until the last picture has been shown. Behind a full page it will not be: then the
; new one takes its place
view_wait
-       lda gflip
        beq _r
        lda fullscreen
        beq -
        stz gflip
_r      rts

clear45 lda #3                  ; nothing in planes 4 and 5
        sta dl
        lda #0
        sta dl_n
        sta dl_s
        sta dl_d
        lda #>(VPLANE * 2)
        sta dl_n+1
        lda #>(BACK_PG * 256 + VPLANE * 4)
        sta dl_d+1
        jmp dma

; from strip ng_strip,x on: the wall one step ahead, or that to its left or right if the
; square beside the party is empty
group   ldy nearsq              ; the last one's open door is there again
        lda nearw
        bpl +
        lda #5
        sta cgrid,y
+       lda #0
        sta nearw
        lda ng_add,x
        sta nearadd
        ldy ng_sq,x
        sty nearsq
        cpx #1
        beq +
        lda cgrid-4,y           ; (0 beside 4, 2 beside 6)
        cmp #5                  ; (a pit there is below the picture)
        bcs _r
+       lda cgrid,y
        bpl _open
        cmp #$ff
        beq _r
        and #$7f
        tax
        lda tex_move,x
        tsb anim_on
        inx
        stx nearw               ; a wall: its texture + 1
_r      rts
_open   cmp #5
        bne _r
        lda #$ff                ; an open door: drawn over the rest
        sta nearw
        lda #0
        sta cgrid,y
        rts
ng_strip .byte 0, 4, 20
ng_sq   .byte 4, 5, 6
ng_add  .char 12, -4, -20       ; strip of the view -> strip of the face
nearw   .byte 0
nearadd .byte 0
nearsq  .byte 0

; ---------------------------------------------------------------------------
; one strip without what is on the square straight ahead. Where there are only plain walls,
; it is one of the ready-made ones: a tree of questions about the squares finds it
; (strips in tools\build65.py). As in C:
;   for (n = tree[s]; is_node(n); )
;       n = grid[n->square] == NOTHING ? n + 1 : grid[n->square] == WALL ? n->wall : n->dark;
LF_BANK = $a000                 ; for each: block, address, first row of characters
LF_LO   = $a100
LF_HI   = $a200
LF_TOP  = $a300
strip8  lda #0
        sta floors
        lda #STRIP_BANK
        jsr setbank
        ldx cstrip
        lda tree_lo,x
        sta srcp
        lda tree_hi,x
        sta srcp+1
_node   lda (srcp),z
        tax
        lda cgrid,x
        beq _empty
        cmp #5
        bcc _floor
        ldy #1
        cmp #$80
        beq +
        ldy #3
        cmp #$ff
        beq +
        jmp rays8               ; something special
+       lda (srcp),y
        tax
        iny
        lda (srcp),y
        beq _leaf
        stx srcp
        sta srcp+1
        bra _node
_floor  tax                     ; pit, plate, teleporter: drawn over the floor later
        lda kindbit,x
        tsb floors
_empty  lda srcp
        clc
        adc #5
        sta srcp
        bcc _node
        inc srcp+1
        bra _node
_leaf   lda LF_LO,x
        sta srcp
        lda LF_HI,x
        sta srcp+1
        ldy LF_TOP,x
        lda LF_BANK,x
        jsr set_win2
        lda #BACK_BANK
        jsr setbank16
        jsr plane_at
        tya                     ; rows: 16 - 2 * top
        asl a
        eor #$ff
        sec
        adc #16
        sta ct1
        ldx ccol                ; the walls' heights
        ldy #0
-       lda (srcp),y
        sta zbuf,x
        inx
        iny
        cpy #8
        bne -
        lda ct1
        beq _over
        ldx #4
_plane  lda d1
        sta d0
        lda d1+1
        sta d0+1
        lda ct1
        sta ct0
_row    ldz #0
        .rept 8
        lda (srcp),y
        iny
        sta (d0),z
        inz
        .endrept
        cpy #0
        bne +
        inc srcp+1
+       lda d0
        clc
        adc #192
        sta d0
        bcc +
        inc d0+1
+       dec ct0
        bne _row
        lda d1+1
        clc
        adc #>VPLANE
        sta d1+1
        dex
        bne _plane
        ldz #0
_over   lda floors
        beq _r
        jsr walk                ; where they are in each column
        ldx #4
-       lda kindbit,x
        and floors
        beq +
        jsr floor
+       dex
        bne -
_r      rts
floors  .byte 0
kindbit .byte 0, 1, 2, 4, 8

; all things of kind X in the strip: the lines from sp_far to sp_near below the middle of each
; column come from a picture that has one on every square. Keeps X. As in C:
;   for (each column c, each thing t of this kind in it)
;       flip[t->far] ^= 0x80 >> c, flip[t->near] ^= 0x80 >> c;
;   for (m = 0, y = 0; y < 64; y++)
;       m ^= flip[y], screen[y] = (screen[y] & ~m) | (picture[y] & m);
floor   stx fl_kind
        ldy #64
        lda #0
-       sta PB,y
        dey
        bpl -
        ldx #7                  ; the masks' edges
        lda #1
_col    sta ct0
        ldy ks_sp,x
_thing  tya
        cmp ks_sp+1,x
        beq _nextc
        lda sp_kind,y
        cmp fl_kind
        bne +
        phx
        ldx sp_far,y
        lda PB,x
        eor ct0
        sta PB,x
        ldx sp_near,y
        lda PB,x
        eor ct0
        sta PB,x
        plx
+       iny
        bra _thing
_nextc  lda ct0
        asl a
        dex
        bpl _col
        ldx fl_kind             ; the picture: page (kind - 1) * 24 + strip
        lda _page-1,x
        clc
        adc cstrip
        pha
        and #31
        ora #$20
        sta srcp+1
        lda #0
        sta srcp
        pla
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        clc
        adc #ALTP_BANK
        jsr set_win2
        lda #BACK_BANK
        jsr setbank16
        ldy #8
        jsr planes4
        sta ct0                 ; (A = 0)
_row    ldz #0
_line   lda ct0
        eor PB,y
        sta ct0
        beq _skip
        cmp #$ff
        beq _full
        lda (d0),z
        eor (srcp),y
        and ct0
        eor (d0),z
        sta (d0),z
        lda (d1),z
        eor (s1),y
        and ct0
        eor (d1),z
        sta (d1),z
        lda (d2),z
        eor (s2),y
        and ct0
        eor (d2),z
        sta (d2),z
        lda (d3),z
        eor (s3),y
        and ct0
        eor (d3),z
        sta (d3),z
        bra _skip
_full   lda (srcp),y
        sta (d0),z
        lda (s1),y
        sta (d1),z
        lda (s2),y
        sta (d2),z
        lda (s3),y
        sta (d3),z
_skip   iny
        inz
        cpz #8
        bne _line
        jsr nextrow4
        cpy #64
        bne _row
        ldz #0
        ldx fl_kind
        rts
_page   .byte 0, 24, 48, 72
fl_kind .byte 0

; for four planes at once: s1-s3 = the picture's others, 64 bytes each after srcp; d0-d3 =
; the strip from row Y on in the hidden picture. Returns A = Y = 0
planes4 jsr plane_at
        lda #64
        sta s1
        asl a
        sta s2
        lda #192
        sta s3
        lda srcp+1
        sta s1+1
        sta s2+1
        sta s3+1
        lda d1
        sta d0
        sta d2
        sta d3
        lda d1+1
        sta d0+1
        clc
        adc #>VPLANE
        sta d1+1
        adc #>VPLANE
        sta d2+1
        adc #>VPLANE
        sta d3+1
        lda #0
        tay
        rts
nextrow4
        lda d0
        clc
        adc #192
        sta d0
        sta d1
        sta d2
        sta d3
        bcc +
        inc d0+1
        inc d1+1
        inc d2+1
        inc d3+1
+       rts

; d1 = plane 0 of the strip, from row Y on. Keeps Y
plane_at
        lda cstrip
        asl a
        asl a
        asl a
        clc
        adc r192_lo,y
        sta d1
        lda r192_hi,y
        adc #$a0
        sta d1+1
        rts

; the strip of texture A straight ahead: all of it, each line twice
face    jsr face_at
        ldx ccol
        ldy #8
        lda #64
-       sta zbuf,x
        inx
        dey
        bne -
        ldx #3                  ; (which half of the byte)
-       ldy fc_at,x
        lda c_half
        sta fc_row+2,y
        dex
        bpl -
        ldy #0
        jsr plane_at
        lda #4
        sta ct1
fc_pl   lda d1
        sta d0
        lda d1+1
        sta d0+1
        lda #16
        sta ct0
fc_z    ldz #0
fc_row  .rept 4
        lda (srcp),y
        iny
        tax
        lda face_l,x
        sta (d0),z
        inz
        sta (d0),z
        inz
        .endrept
        lda d0
        clc
        adc #192
        sta d0
        bcc +
        inc d0+1
+       dec ct0
        bne fc_z
        lda d1+1
        clc
        adc #>VPLANE
        sta d1+1
        dec ct1
        bne fc_pl
        ldz #0
        rts
fc_at   .byte 4, 17, 30, 43     ; (+ 2: the high byte in lda face_l,x)

; srcp = the current strip of texture A as a face, in window 2, and c_half = the table for its
; half of the bytes; the hidden picture in window 1
face_at pha                     ; 2K each
        lsr a
        lsr a
        clc
        adc #FACE_BANK
        jsr set_win2
        ldy #>face_l
        lda cstrip
        clc
        adc nearadd
        lsr a
        bcc +
        iny
+       sty c_half
        sta srcp+1
        pla
        and #3
        asl a
        asl a
        asl a
        ora srcp+1
        ora #$20
        sta srcp+1
        lda #0
        sta srcp
        lda #BACK_BANK
        jmp setbank16
c_half  .byte 0

; the open door straight ahead, over what is behind it: colour 0 is its opening
arch    lda #OPEN_TEX
        jsr face_at
        lda c_half              ; its pixels, two wide, into PB
        sta _dbl+2
        ldy #0
-       lda (srcp),y
        tax
_dbl    lda face_l,x
        sta PB,y
        iny
        bne -
        lda #>PB
        sta srcp+1
        lda cstrip              ; columns without an opening hide everything
        clc
        adc nearadd
        tax
        lda nd_solid,x
        ldx ccol
        ldy #8
-       asl a
        bcc +
        pha
        lda #64
        sta zbuf,x
        pla
+       inx
        dey
        bne -
        ldy #0
        jsr planes4
_row    ldz #0
_line   lda (srcp),y
        ora (s1),y
        ora (s2),y
        ora (s3),y
        beq _skip
        eor #$ff
        beq _full
        sta ct0
        ldx #2
-       lda (d0),z
        and ct0
        ora (srcp),y
        sta (d0),z
        lda (d1),z
        and ct0
        ora (s1),y
        sta (d1),z
        lda (d2),z
        and ct0
        ora (s2),y
        sta (d2),z
        lda (d3),z
        and ct0
        ora (s3),y
        sta (d3),z
        inz
        dex
        bne -
        bra _nextl
_full   ldx #2
-       lda (srcp),y
        sta (d0),z
        lda (s1),y
        sta (d1),z
        lda (s2),y
        sta (d2),z
        lda (s3),y
        sta (d3),z
        inz
        dex
        bne -
        bra _nextl
_skip   inz
        inz
_nextl  iny
        cpz #8
        bne _line
        jsr nextrow4
        cpy #64
        bne _row
        ldz #0
        rts

; a strip with something special in it: ray by ray
rays8   ldx #0                  ; which half of the bytes has its floor
        lda cstrip
        cmp #12
        bcc +
        ldx #8
+       ldy #0
-       lda wfetch,x
        sta bg_even,y
        lda wfetch+4,x
        sta bg_odd,y
        inx
        iny
        cpy #4
        bne -
        jsr walk
        lda chi
        cmp clo
        beq _done               ; nothing but darkness
        lda #VT_BANK
        jsr set_win2
        ldx #0
-       stx ck
        jsr column
        ldx ck
        inx
        cpx #8
        bne -
        lda #TAB_BANK
        jsr set_win2
        lda #BACK_BANK
        jsr setbank16
        jmp to_planes
_done   rts

; ---------------------------------------------------------------------------
; follow the 8 rays from column ccol on: ks_* get the wall each one ends at, sp_* what
; is before it, clo and chi the lines
walk    lda #RAY_BANK
        jsr setbank
        lda #64
        sta clo
        sta chi
        ldx #0
        stx cpn
        stx ck
_col    ldx ck
        lda cpn
        sta ks_sp,x
        txa
        clc
        adc ccol
        tax
        lda ray_lo,x
        sta rp
        lda ray_hi,x
        sta rp+1
        ldy #0
_walk   lda (rp),y              ; the next square on the ray
        tax
        lda cgrid,x
        bne _some
_pass   iny
        iny
        iny
        bra _walk
_some   bmi _hit
        cmp #5
        beq _open
        ldx cpn                 ; something to draw later
        sta sp_kind,x
        cmp #3
        bcc +
        sta anim_on
+       iny
        lda (rp),y              ; where its square starts
        phy
        tay
        lda q_half,y
        sta sp_near,x
        clc
        adc #64
        cmp chi
        bcc +
        sta chi
+       ply
        iny
        iny
        iny
        lda (rp),y              ; and where the next one does
        phy
        tay
        lda q_half,y
        sta sp_far,x
        ply
        dey
        inc cpn
        bra _walk
_open   iny                     ; open door or gate: where its picture has no
        lda (rp),y              ; opening from top to bottom, it is a wall
        tax
        iny
        lda (rp),y
        cpx #NMIP + 1
        bcs +
        and #31
        tax
        lda open32,x
        bra _o
+       and #63
        tax
        lda open64,x
_o      beq _solid
        ldx cpn                 ; elsewhere: drawn later, over what is behind
        sta sp_kind,x           ; (5)
        lda (rp),y
        sta sp_far,x            ; its column and how it is scaled
        dey
        lda (rp),y
        sta sp_near,x
        inc cpn
        phy
        tay
        lda q_half,y
        jsr _taller
        ply
        iny
        iny
        bra _walk
_solid  dey
        dey
        lda #$80 + OPEN_TEX
_hit    and #$7f
        ldx ck
        sta ks_tex,x
        cmp #$7f                ; (the end of the light)
        beq +
        tax
        lda tex_move,x
        tsb anim_on
        ldx ck
+       iny
        lda (rp),y
        sta ks_q,x
        iny
        lda (rp),y
        sta ks_x,x
        ldy ks_q,x
        lda q_half,y
        sta ks_n,x
        pha
        txa
        clc
        adc ccol
        tax
        pla
        sta zbuf,x              ; for the monsters (things.asm)
        jsr _taller
        inc ck
        lda ck
        cmp #8
        beq +
        jmp _col
+       lda cpn
        sta ks_sp+8
        rts
_taller sta ct0                 ; A lines above and below the middle are needed
        lda #64
        sec
        sbc ct0
        cmp clo
        bcs +
        sta clo
+       lda ct0
        clc
        adc #64
        cmp chi
        bcc +
        sta chi
+       rts

; ---------------------------------------------------------------------------
; column ck of the strip into PB. Its even columns are stored first and have the high
; half of the bytes; the odd ones are added to them.
column  txa
        and #1
        sta c_odd
        txa                     ; pair ck / 2: 128 bytes each
        lsr a
        lsr a
        ora #>PB
        .cerror (>PB) & 1, "PB must start at a multiple of 512"
        sta c_pb+1
        lda #0
        ror a
        sta c_pb
        ldy ks_n,x
        sty c_n
        lda ks_q,x
        sta cq
        lda ks_x,x
        sta cx
        lda ks_tex,x
        sta ctex
        lda clo                 ; the wall fills the strip: no floor here
        clc
        adc c_n
        cmp #64
        bne _bg
        lda chi
        sec
        sbc c_n
        cmp #64
        beq _wall
_bg     txa                     ; floor and ceiling: 128 bytes a column
        clc
        adc ccol
        cmp #96                 ; (the left half; the right one is in the low bits)
        bcc +
        sbc #96
        clc
+       pha
        asl a
        rol a
        rol a
        and #3
        clc
        adc #BGC_BANK
        jsr setbank
        pla
        and #63
        lsr a
        ora #$a0
        sta srcp+1
        lda #0
        ror a
        sta srcp
        lda #64
        sec
        sbc c_n
        sta cend
        ldy clo
        jsr put_bg
        lda c_n
        clc
        adc #64
        tay
        lda chi
        sta cend
        jsr put_bg
_wall   lda cq
        beq _over               ; nothing but darkness
        lda ctex
        cmp #$7f
        beq _dark
        jsr tex_at
        jsr put_wall
        bra _over
_dark   lda c_odd               ; the end of the light: black
        bne _over
        lda c_pb
        sta _s+1
        lda c_pb+1
        sta _s+2
        jsr wall_lines
        lda #0
_s      sta $ffff,y
        iny
        cpy cend
        bne _s

_over   ldx ck                  ; what was before it, far to near
        lda ks_sp+1,x
        sta csp
_sp     ldx ck
        lda csp
        cmp ks_sp,x
        bne +
        rts
+       dec csp
        ldx csp
        lda sp_kind,x
        cmp #5
        beq _arch
        tay                     ; pit, plate or teleporter: its strip of the floor
        lda _alt_l-1,y          ; picture that has one on every square.
        sta c_low
        lda ck
        clc                     ; column 192 * pair + ck + ccol, 128 to a block
        adc ccol
        adc _alt_c-1,y
        sta ct0
        lda #0
        rol a
        asl ct0
        rol a
        adc _alt_b-1,y          ; (C = 0)
        jsr setbank
        lda ct0                 ; (its column in the block) * 2 -> * 64 + $a000 - 64
        lsr a
        lsr a
        ror ct1
        lsr a
        ror ct1
        ora #$a0
        sta srcp+1
        lda ct1
        and #$c0
        sec
        sbc #64                 ; (Y is the line of the view)
        sta srcp
        bcs +
        dec srcp+1
+       lda sp_near,x
        clc
        adc #64
        sta cend
        lda sp_far,x
        clc
        adc #64
        tay
        jsr put_over
        bra _sp
_alt_c  .byte 0, 0, 64, 64      ; (two pictures in a byte)
_alt_b  .byte ALT_BANK, ALT_BANK, ALT_BANK + 1, ALT_BANK + 1
_alt_l  .byte 0, 1, 0, 1
_arch   lda sp_near,x           ; open door or gate: on top of what is behind it
        sta cq
        lda sp_far,x
        sta cx
        ldy cq
        lda q_half,y
        sta c_n
        lda #OPEN_TEX
        sta ctex
        jsr tex_at
        jsr put_arch
        bra _sp

; srcp = column cx of texture ctex for scale cq, vtp = the lines' table, Y and cend = the
; lines it takes
tex_at  lda #0
        sta srcp
        ldx cq
        cpx #NMIP + 1
        bcs _full
        lda ctex                ; far: 32 lines a column, two textures in a byte,
        lsr a                   ; two such pairs in a block
        ldy #0
        bcc +
        iny
+       sty c_low
        lsr a
        pha
        lda cx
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
_full   lda cx
        cmp #64
        bcs +
        jmp _near
+       and #63                 ; 64 lines a column, from 64 on; as above
        lsr a
        ror srcp
        lsr a
        ror srcp
        ora #$a0
        sta srcp+1
        lda ctex
        ldy #0
        lsr a
        bcc +
        iny
+       sty c_low
        lsr a
        bcc +
        tay
        lda srcp+1
        ora #$10
        sta srcp+1
        tya
        clc
+       adc #TEX_BANK
_set    jsr setbank
_lines2 lda q_lo,x
        sta vtp
        lda q_hi,x
        sta vtp+1
        jmp wall_lines

; the brightest shade is only there as faces (for the bitplanes). When one is seen past an
; open door beside the party, its column is put together here
_near   lsr a                   ; byte cx / 8, bit cx & 7
        lsr a
        lsr a
        sta srcp+1
        lda ctex
        and #3
        asl a
        asl a
        asl a
        ora srcp+1
        ora #$a0
        sta srcp+1
        lda cx
        and #7
        tay
        lda _bit,y
        sta ct0
        lda ctex
        lsr a
        lsr a
        clc
        adc #FACE_BANK
        jsr setbank
        lda #64
        sta d1
        asl a
        sta d2
        lda #192
        sta d3
        lda srcp+1
        sta d1+1
        sta d2+1
        sta d3+1
        ldy #63
-       lda (d3),y
        and ct0
        cmp #1                  ; C = the bit
        rol ct1
        lda (d2),y
        and ct0
        cmp #1
        rol ct1
        lda (d1),y
        and ct0
        cmp #1
        rol ct1
        lda (srcp),y
        and ct0
        cmp #1
        lda ct1
        rol a
        sta VIEWBUF,y
        dey
        bpl -
        lda #<VIEWBUF
        sta srcp
        lda #>VIEWBUF
        sta srcp+1
        lda #1
        sta c_low
        ldx cq
        jmp _lines2
_bit    .byte $80, $40, $20, $10, $08, $04, $02, $01

wall_lines
        lda #64
        clc
        adc c_n
        sta cend
        lda #64
        sec
        sbc c_n
        tay
        rts

; lines Y to cend - 1 of the floor and ceiling
put_bg  cpy cend
        bcs bg_r
        lda c_odd
        bne bg_o
        lda c_pb
        sta bg_se+1
        lda c_pb+1
        sta bg_se+2
-       lda (srcp),y
bg_even and #$f0
        nop
        nop
bg_se   sta $ffff,y
        iny
        cpy cend
        bne -
bg_r    rts
bg_o    lda c_pb
        sta bg_oe+1
        sta bg_os+1
        lda c_pb+1
        sta bg_oe+2
        sta bg_os+2
-       lda (srcp),y
bg_odd  and #$0f
        nop
        nop
bg_oe   ora $ffff,y
bg_os   sta $ffff,y
        iny
        cpy cend
        bne -
        rts

; the same over what is there
put_over
        cpy cend
        bcs _r
        jsr set_fetch
        lda c_odd
        bne _odd
        lda c_pb
        sta _se+1
        lda c_pb+1
        sta _se+2
-       lda (srcp),y
        jsr of_even
_se     sta $ffff,y
        iny
        cpy cend
        bne -
        rts
_odd    lda c_pb
        sta _ol+1
        lda c_pb+1
        sta _ol+2
        lda c_pb
        sta _os+1
        lda c_pb+1
        sta _os+2
-       lda (srcp),y
        jsr of_even
        sta ct0
_ol     lda $ffff,y
        and #$f0
        ora ct0
_os     sta $ffff,y
        iny
        cpy cend
        bne -
_r      rts

; how a texture's pixel gets to its half of the byte: 4 bytes of code, by where it is
; (c_low) and where it goes (c_odd)
wfetch  .byte $29, $f0, $ea, $ea                ; and #$f0
        .byte $4a, $4a, $4a, $4a                ; lsr a, 4 times
        .byte $0a, $0a, $0a, $0a                ; asl a, 4 times
        .byte $29, $0f, $ea, $ea                ; and #$0f
set_fetch
        lda c_low
        asl a
        ora c_odd
        asl a
        asl a
        tax
        phy
        ldy #0
-       lda wfetch,x
        sta wf_even,y
        sta wf_odd,y
        sta af_even,y
        sta af_odd,y
        sta of_even,y
        inx
        iny
        cpy #4
        bne -
        ply
        rts
of_even .byte 0, 0, 0, 0
        rts

; a wall's column
put_wall
        jsr set_fetch
        lda c_odd
        bne pw_odd
        lda c_pb
        sta pw_se+1
        lda c_pb+1
        sta pw_se+2
-       lda (vtp),y
        taz
        lda (srcp),z
wf_even and #$f0
        nop
        nop
pw_se sta $ffff,y
        iny
        cpy cend
        bne -
        ldz #0
        rts
pw_odd lda c_pb
        sta pw_oe+1
        lda c_pb+1
        sta pw_oe+2
        lda c_pb
        sta pw_os+1
        lda c_pb+1
        sta pw_os+2
-       lda (vtp),y
        taz
        lda (srcp),z
wf_odd  and #$0f
        nop
        nop
pw_oe ora $ffff,y
pw_os sta $ffff,y
        iny
        cpy cend
        bne -
        ldz #0
        rts

; an open door: colour 0 is its opening
put_arch
        jsr set_fetch
        lda c_odd
        bne pa_odd
        lda c_pb
        sta pa_se+1
        lda c_pb+1
        sta pa_se+2
-       lda (vtp),y
        taz
        lda (srcp),z
af_even and #$f0
        nop
        nop
        beq +
pa_se sta $ffff,y
+       iny
        cpy cend
        bne -
        ldz #0
        rts
pa_odd lda c_pb
        sta pa_ol+1
        lda c_pb+1
        sta pa_ol+2
        lda c_pb
        sta pa_os+1
        lda c_pb+1
        sta pa_os+2
-       lda (vtp),y
        taz
        lda (srcp),z
af_odd  and #$0f
        nop
        nop
        beq +
        sta ct0
pa_ol lda $ffff,y
        and #$f0
        ora ct0
pa_os sta $ffff,y
+       iny
        cpy cend
        bne -
        ldz #0
        rts

; ---------------------------------------------------------------------------
; lines clo to chi - 1 of PB -> planes 0-3 of the hidden picture. For each two
; pixels a table has their bits in the plane's byte.
PTAB    = $2000                 ; [pair][plane][two pixels] (TAB_BANK)
to_planes
        lda clo                 ; d0 = row * 192 + strip * 8
        lsr a
        lsr a
        lsr a
        tax
        lda cstrip
        asl a
        asl a
        asl a
        clc
        adc r192_lo,x
        sta d0
        sta d1
        sta d2
        sta d3
        lda r192_hi,x
        adc #$a0
        sta d0+1
        adc #>VPLANE            ; (C = 0)
        sta d1+1
        adc #>VPLANE
        sta d2+1
        adc #>VPLANE
        sta d3+1
        lda clo
        sta cline
        and #7
        taz
_line   ldy cline
        ldx PB,y
        lda PB+128,y
        tay
        lda PTAB,x
        ora PTAB+$400,y
        sta ct0
        lda PTAB+$100,x
        ora PTAB+$500,y
        sta ct1
        lda PTAB+$200,x
        ora PTAB+$600,y
        sta ct2
        lda PTAB+$300,x
        ora PTAB+$700,y
        sta ct3
        ldy cline
        ldx PB+256,y
        lda PB+384,y
        tay
        lda PTAB+$800,x
        ora PTAB+$c00,y
        ora ct0
        sta (d0),z
        lda PTAB+$900,x
        ora PTAB+$d00,y
        ora ct1
        sta (d1),z
        lda PTAB+$a00,x
        ora PTAB+$e00,y
        ora ct2
        sta (d2),z
        lda PTAB+$b00,x
        ora PTAB+$f00,y
        ora ct3
        sta (d3),z
        inc cline
        lda cline
        cmp chi
        beq _done
        inz
        cpz #8
        bne _line
        ldz #0
        clc                     ; the next row of characters
        lda d0
        adc #192
        sta d0
        sta d1
        sta d2
        sta d3
        bcc _line
        inc d0+1
        inc d1+1
        inc d2+1
        inc d3+1
        bra _line
_done   ldz #0
        rts
r192_lo .byte <(range(16) * 192)
r192_hi .byte >(range(16) * 192)

; cgrid = what is on each square the rays can reach (cg_kind), row by row
cast_grid
        ldy fy                  ; one step ahead and one to the right on the map
        ldx fx
        jsr cg_delta
        sta cgf
        stx cgf+1
        ldy ry
        ldx rx
        jsr cg_delta
        sta cgr
        stx cgr+1
        ldx p_x
        ldy p_y
        jsr cellat
        lda cp
        sta cgs
        lda cp+1
        sta cgs+1
        lda #0
        sta cgi
        sta cgd
_row    ldx cgd                 ; from the party's column to the left end
        cpx light               ; beyond the light: darkness
        beq +
        bcc +
        ldx cgi
        lda #$ff
-       sta cgrid,x
        inx
        cpx #GEND
        bne -
        bra _end
+
        lda cg_wide,x
        sta cgn
        tax
        lda cgs
        sta cgp
        lda cgs+1
        sta cgp+1
-       lda cgp
        sec
        sbc cgr
        sta cgp
        lda cgp+1
        sbc cgr+1
        sta cgp+1
        dex
        bne -
        asl cgn
        inc cgn
        ldx cgi
_sq     lda (cgp),z             ; (squares off the map are behind its walls:
        jsr cell_kind           ; whatever is read there is never looked at)
        sta cgrid,x
        inx
        lda cgp
        clc
        adc cgr
        sta cgp
        lda cgp+1
        adc cgr+1
        sta cgp+1
        dec cgn
        bne _sq
        stx cgi
        lda cgs
        clc
        adc cgf
        sta cgs
        lda cgs+1
        adc cgf+1
        sta cgs+1
        inc cgd
        lda cgd
        cmp #CGDEPTH
        bne _row
_end    lda #$ff                ; the end of a ray
        sta cgrid+GEND
        rts
; cell A -> what is there, as in cg_kind. Keeps X
cell_kind
        tay
        and #$0f
        cmp #T_LOCKED
        beq _lock
        cmp #T_SWITCH
        beq _lever
        ora anim                ; 16 every other half second
        tay
        lda cg_kind,y
        rts
_lock   tya                     ; the lock has its key's colour
        lsr a
        lsr a
        lsr a
        lsr a
        and #3
        clc
        adc #$81
        rts
_lever  tya
        and #F_UP
        beq +
        lda #$8c                ; the lever is up
        rts
+       lda #$88
        rts
cg_delta tya                    ; XA = Y * 32 + X, for steps of -1, 0, 1
        bmi _up
        beq _flat
        lda #32
        ldx #0
        rts
_up     lda #<(-32)
        ldx #$ff
        rts
_flat   txa
        ldx #0
        cmp #0
        bpl +
        dex
+       rts

; the palette for pal_new: from the interrupt, with the new view
cast_pal
        lda pal_new
        cmp pal_now
        beq _same
        sta pal_now
        pha                     ; 256 bytes each
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        clc
        adc #PAL_BANK
        jsr imap
        pla
        and #31
        ora #$a0
        sta ip0+1
        lda #0
        sta ip0
        lda gptr                ; (set_pal is the main program's too)
        pha
        lda gptr+1
        pha
        lda ip0
        sta gptr
        lda ip0+1
        sta gptr+1
        jsr set_pal
        pla
        sta gptr+1
        pla
        sta gptr
        lda #MAIN_BANK
        jsr imap
_same   rts
pal_new .byte 0
anim    .byte 0                 ; 0 or 16 (game_loop): which pictures of what moves
anim_on .byte 0                 ; not 0: something that moves is in view
pal_now .byte $ff
c_odd   .byte 0
c_pb    .word 0
c_n     .byte 0
c_low   .byte 0                 ; 1: the texture is in the low halves of the bytes
s1      = vtp                   ; the door's planes 1-3
s2      = ct1
s3      = cq
        .cerror cast_view < $4000 && * > $2000, "the 3D view's code must not lie in window 2"
