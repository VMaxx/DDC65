; ===========================================================================
;  C65 - start-up, memory windows, the frame interrupt, bitplanes, SID, input
; ===========================================================================
; The picture is 320x200 with six bitplanes: 64 colours. The colour's low four
; bits are the 3D view's (cast.asm); plane 4 is set where there is text, plane 5
; where there is a monster or an item (things.asm). See tools\build65.py.
;
; A new view is drawn out of sight in the RAM expansion. The interrupt then has the DMA
; controller copy it into the bitplanes, ahead of the raster beam.
;
; Z is 0 except for a moment in the code here, in cast.asm and in things.asm: the
; game's stz (on the C65: store Z) and lda (zp) (lda (zp),z) count on it.

start
        .cpu "4510"
        sei
        cld
        ldx #$ff
        txs
        ldz #0
        ldx #0                  ; clear the scratch pages and register copies
        txa
-       sta $0400,x
        sta $0500,x
        sta $0600,x
        sta $0700,x
        inx
        bne -
        ldx #2                  ; and the zero page
-       sta $00,x
        inx
        bne -
        lda #<low_end           ; and all that is behind the program
        sta gptr
        lda #>low_end
        sta gptr+1
        ldy #0
        tya
-       sta (gptr),y
        iny
        bne -
        inc gptr+1
        ldx gptr+1
        cpx #$9f
        bne -
        lda #MAIN_BANK
        jsr setbank
        lda #<$a000             ; clear the main block
        sta gptr
        lda #>$a000
        sta gptr+1
        ldx #32
        ldy #0
        tya
-       sta (gptr),y
        iny
        bne -
        inc gptr+1
        dex
        bne -
        lda #3                  ; the view and auto-map buffers too
        sta dl
        lda #<$7fff
        sta dl_n
        lda #>$7fff
        sta dl_n+1
        lda #>(BACK_PG * 256)
        sta dl_d+1
        lda #`(BACK_PG * 256)
        sta dl_db
        jsr dma
        jsr kb_init
        jsr sid_init
        jsr tv_init
        lda #$5a
        sta rngA
        lda #$c3
        sta rngB
        lda #1
        sta fullscreen
        sta intro_on            ; the splash picture is still up
        lda #$ff
        sta pal_now
        lda #<irq
        sta $fffe
        lda #>irq
        sta $ffff
        lda #<nmi
        sta $fffa
        lda #>nmi
        sta $fffb
        lda #250                ; every frame below the picture
        sta $d012
        lda $d011
        and #$7f
        sta $d011
        lda #1
        sta $d01a
        sta $d019
        cli
        .if TEST
        lda #>$a000
        sta tk_ptr+1
        .endif
        jsr rd_check
        jsr intro
        jmp title
nmi     rti

; ---------------------------------------------------------------------------
; memory windows. win_a, win_x: window 2, win_y, win_z: window 1, as the MAP instruction
; wants them. The interrupt sets its own and then does what is here again, so
; they are written first.
win_a     .byte 0
win_x     .byte 0
win_y     .byte 0
win_z     .byte 0
bank    .byte 0                 ; the block in window 1

setbank16                       ; blocks A and A+1 at $a000-$dfff (no I/O then!)
        pha
        phx
        ldx #$60
        bra setb
setbank pha                     ; block A at $a000-$bfff. Keeps A, X, Y
        phx
        ldx #$20
setb    stx sb_en+1
        sta bank
        phy
        sec                     ; offset in pages: (block - 5) * 32
        sbc #5
        tax
        asl a
        asl a
        asl a
        asl a
        asl a
        sta win_y
        txa
        lsr a
        lsr a
        lsr a
        and #15
sb_en   ora #$20
        sta win_z
        jsr domap
        ply
        plx
        pla
        rts

set_win2                        ; block A at $2000-$3fff; 0: the program again
        pha
        phx
        phy
        tax
        beq +
        sec                     ; offset in pages: (block - 1) * 32
        sbc #1
        tax
        asl a
        asl a
        asl a
        asl a
        asl a
        tay
        txa
        lsr a
        lsr a
        lsr a
        and #15
        ora #$20
        tax
        tya
+       sta win_a
        stx win_x
        jsr domap
        ply
        plx
        pla
        rts

domap   lda win_a
        ldx win_x
        ldy win_y
        ldz win_z
        map
        ldz #0
        eom
        rts

; for the interrupt: window 1 only, m_* stay. A = block, X = $20 or $60 << 0
imap16  ldx #$60
        bra +
imap    ldx #$20
+       stx _en+1
        sec                     ; offset in pages: (block - 5) * 32
        sbc #5
        tax
        asl a
        asl a
        asl a
        asl a
        asl a
        tay
        txa
        lsr a
        lsr a
        lsr a
        and #15
_en     ora #$20
        taz
        lda #0
        tax
        map
        ldz #0
        eom
        rts

; ---------------------------------------------------------------------------
; the DMA controller: dma does the job in dl, dma_i (the interrupt's) in dl2.
; Never while $d000 is hidden.
dl      .byte 0                 ; 0 copy, 3 fill (with the low byte of the source)
dl_n    .word 0
dl_s    .word 0
dl_sb   .byte 0
dl_d    .word 0
dl_db   .byte 0
        .byte 0, 0, 0
dl2     .byte 0
dl2_n   .word 0
dl2_s   .word 0
dl2_sb  .byte 0
dl2_d   .word 0
dl2_db  .byte 0
        .byte 0, 0, 0
dma     php                     ; (the interrupt uses the same registers)
        sei
        lda #0
        sta $d702
        lda #>dl
        sta $d701
        lda #<dl
        sta $d700
        plp
        rts
dma_i   lda #0
        sta $d702
        lda #>dl2
        sta $d701
        lda #<dl2
        sta $d700
        rts

; Xemu runs a few cycles too many on every screen line, and makes up for them only at short DMA
; jobs: after a quiet while the copy of a view was so late that the beam overtook it. A few
; such jobs in every frame (a byte onto itself) keep it on time. A real C65 does not need them
SETTLE = 12
settle  lda #0
        sta $d702
        lda #>settle_j
        sta $d701
        ldx #SETTLE
        lda #<settle_j
-       sta $d700
        dex
        bne -
        rts
settle_j
        .byte 0
        .word 1, settle_b
        .byte 0
        .word settle_b
        .byte 0, 0, 0, 0
settle_b .byte 0

; ---------------------------------------------------------------------------
fl_bank .byte 0
fl_cnt  .word 0

fl_read lda fl_cnt
        ora fl_cnt+1
        beq _done
        lda fl_bank
        jsr setbank
        lda (FL_FL),z
        pha
        lda #MAIN_BANK
        jsr setbank
        pla
        sta (FL_RAM),z
        inc FL_FL
        bne +
        inc FL_FL+1
        lda FL_FL+1
        cmp #$c0
        bne +
        lda #$a0                ; next block
        sta FL_FL+1
        inc fl_bank
+       inc FL_RAM
        bne +
        inc FL_RAM+1
+       lda fl_cnt
        bne +
        dec fl_cnt+1
+       dec fl_cnt
        bra fl_read
_done   ldy #0
        rts

; ---------------------------------------------------------------------------
; PAL or NTSC: only PAL has raster lines past 263
ntsc    .byte 0                 ; 1: 60 frames a second
ntscc   .byte 6
tv_init lda #0
        sta ntsc
-       lda $d011               ; from the top of the picture to the end
        bmi -
-       lda $d011
        bpl -
        ldx #0
-       lda $d012
        cmp #20
        bcc +
        ldx #1                  ; line 256 + 20
+       lda $d011
        bmi -
        txa
        eor #1
        sta ntsc
        rts

; ---------------------------------------------------------------------------
; the frame interrupt, below the picture
irq     pha
        phx
        phy
        phz
        ldz #0
        lda #MAIN_BANK
        jsr imap
        lda #1
        sta $d019
        jsr show                ; the picture
        lda ntsc                ; the game runs at 50 ticks a second
        beq +
        dec ntscc
        bne +
        lda #6
        sta ntscc
        bra ++
+       inc frame
        jsr sfx_update
        jsr music_update
+       lda lc_on               ; level change screen
        beq +
        jsr lc_anim
+       jsr sid_play
        jsr kb_scan
        jsr settle
        jsr domap
        plz
        ply
        plx
        pla
        rti

; the border can only have colours 0-15, the view's: what comes closest to the C64's
bordcol .byte 0, 12, 14, 15, 14, 13, 15, 13, 13, 10, 14, 10, 11, 13, 15, 12
show    lda intro_on            ; the splash picture: only text is added
        bne show_text
        .if TEST
        lda snap_t
        bne show_text           ; (it is being photographed)
        .endif
        lda VIC+$20             ; border flash
        and #15
        tax
        lda bordcol,x
        sta $d020
        lda fullscreen
        cmp textmode
        beq +
        sta textmode
        jsr blank
        lda textmode
        bne show_text
        lda #1                  ; back in the game: the view is still there
        sta gflip
        sta mmflip
+       lda fullscreen          ; (a view drawn meanwhile waits)
        bne show_text
        lda gflip
        beq +
        jsr cast_pal
        jsr copy_view
        lda #0
        sta gflip
        bra show_text
+       lda mmflip
        beq show_text
        lda #0
        sta mmflip
        jsr copy_mmap
        ; (runs on)

; the text: a few rows each time, only what has changed. The rows in use are
; 17-24 in the game, all on a full page
TEXT_ROWS = 5
TEXT_MAX = 45                   ; characters drawn in one frame
show_text
        lda #TEXT_ROWS
        sta ileft
        lda #TEXT_MAX
        sta idp
_row    ldx irow
        lda fullscreen
        bne +
        cpx #17
        bcs +
        ldx #17
        stx irow
+       lda row40_lo,x
        sta ip0
        sta ip1
        sta ip2
        sta ip3
        lda row40_hi,x
        clc
        adc #>COLRAM
        sta ip1+1
        adc #>(SHOWN - COLRAM)
        sta ip2+1
        adc #>(SHOWNC - SHOWN)
        sta ip3+1
        lda fullscreen
        beq +
        lda #>(SCREEN2 - SCREEN)
+       clc
        adc row40_hi,x
        adc #>SCREEN
        sta ip0+1
        ldy #39
_c      lda (ip0),y
        cmp (ip2),y
        bne _new
        cmp #32                 ; the colour of a space does not matter
        beq _same
        lda (ip1),y
        cmp (ip3),y
        beq _same
_new    lda (ip0),y
        sta (ip2),y
        sta ich
        lda (ip1),y
        sta (ip3),y
        sta icol
        jsr draw_char
        dec idp
        beq _full
_same   dey
        bpl _c
        ldx irow
        inx
        cpx #25
        bcc +
        ldx #0
+       stx irow
        dec ileft
        bne _row
_full   rts

; character ich, colour icol, at column Y of row irow. Keeps Y
draw_char
        phy
        phy
        lda #0                  ; its picture
        sta gl_a+2
        lda ich
        cmp #NCHAR
        bcc +
        lda #32
+       asl a
        rol gl_a+2
        asl a
        rol gl_a+2
        asl a
        rol gl_a+2
        clc
        adc #<font_text
        sta gl_a+1
        lda gl_a+2
        adc #>font_text
        sta gl_a+2
        ldx #7
gl_a    lda $ffff,x
        sta glyph,x
        dex
        bpl gl_a
        lda icol                ; the planes its colour is in
        ldx #0
-       lsr a
        tay
        lda #0
        bcc +
        lda #$ff
+       sta im0,x
        tya
        inx
        cpx #4
        bne -
        ldx irow                ; where: row * 320 + column * 8
        pla
        asl a
        asl a
        asl a
        php
        clc
        adc r320_lo,x
        sta dc_a+1
        sta dc_b+1
        sta dc_c+1
        sta dc_d+1
        sta dc_e+1
        lda r320_hi,x
        adc #0
        plp
        adc #$a0
        sta dc_a+2
        sta dc_c+2
        sta dc_e+2
        adc #$20                ; (C = 0)
        sta dc_b+2
        sta dc_d+2
        lda #5                  ; planes 0 and 2
        jsr imap16
        ldx #7
-       lda glyph,x
        and im0
dc_a    sta $ffff,x
        lda glyph,x
        and im2
dc_b    sta $ffff,x
        dex
        bpl -
        lda #13                 ; planes 1 and 3
        jsr imap16
        ldx #7
-       lda glyph,x
        and im1
dc_c    sta $ffff,x
        lda glyph,x
        and im3
dc_d    sta $ffff,x
        dex
        bpl -
        lda #7                  ; plane 4: text
        jsr imap
        ldx #7
-       lda glyph,x
dc_e    sta $ffff,x
        dex
        bpl -
        lda #MAIN_BANK
        jsr imap
        ply
        rts
glyph   .fill 8, 0
r320_lo .byte <(range(25) * 320)
r320_hi .byte >(range(25) * 320)
pl_bank .byte 0, 1, 0, 1, 0, 1  ; where the bitplanes are
pl_hi   .byte $a0, $a0, $c0, $c0, $e0, $e0

; black everywhere, and the text forgotten
blank   ldx #5
-       lda #3
        sta dl2
        lda #<8000
        sta dl2_n
        lda #>8000
        sta dl2_n+1
        lda #0
        sta dl2_s
        sta dl2_s+1
        sta dl2_sb
        sta dl2_d
        lda pl_hi,x
        sta dl2_d+1
        lda pl_bank,x
        sta dl2_db
        jsr dma_i
        dex
        bpl -
        ldx #0
        stx irow
        lda #32
-       sta SHOWN,x
        sta SHOWN+256,x
        sta SHOWN+512,x
        sta SHOWN+744,x
        inx
        bne -
        rts

; the view (192x128) and the auto-map (128x128, from column 24) into the bitplanes, row by row, each
; in all planes: 96 DMA jobs each, ready-made in COPY_BANK (glide in tools\build65.py), 16 bytes
; apart. This must stay ahead of the screen's beam: it starts below the picture
copy_view
        ldy #>(COPY_BANK * $2000 & $ffff)
        bra +
copy_mmap
        ldy #>((COPY_BANK * $2000 & $ffff) + 96 * 16)
+       lda #`(COPY_BANK * $2000)
        sta $d702
        ldx #6
_page   sty $d701
        lda #0
        clc
-       sta $d700               ; (the CPU waits until it is done)
        adc #16
        bcc -
        iny
        dex
        bne _page
        rts
        .cerror (BACK_BANK & 7) != 4, "the view must not cross a 64K border"

gflip   .byte 0                 ; 1: a new view waits for the interrupt
mmflip  .byte 0                 ; 1: and a new auto-map
textmode .byte 1                ; what is on the bitplanes: 1 a full page
intro_on .byte 0                ; 1: the splash picture

; a palette of 64 colours: 64 reds, 64 greens, 64 blues at gptr
set_pal ldy #0
-       lda (gptr),y
        sta $d100,y
        iny
        cpy #64
        bne -
-       lda (gptr),y
        sta $d200-64,y
        iny
        cpy #128
        bne -
-       lda (gptr),y
        sta $d300-128,y
        iny
        cpy #192
        bne -
        rts

; ---------------------------------------------------------------------------
; the rest of a new picture: the auto-map; then the interrupt shows it, all at
; once. Only the squares that look different are drawn.
mm_dirty .byte 0
mmkey   = VIEWBUF               ; what each square should show: tile + colour * 16
; mmold                         ; and what it does

gfx_commit
        lda mm_dirty
        beq _view
        lda #0
        sta mm_dirty
        ldx #0
-       lda MMCOL,x
        asl a
        asl a
        asl a
        asl a
        ora MMTILE,x
        ldy MMTILE,x            ; (nothing there: no colour)
        bne +
        tya
+       sta mmkey,x
        inx
        bne -
        lda #TAB_BANK
        jsr set_win2
        lda #BACK_BANK + 2      ; planes 0-4 of the map: $12000 * 4 + 0-$27ff
        jsr setbank16
        ldx #0
_sq     lda mmkey,x
        cmp mmold,x
        beq _same
        sta mmold,x
        tay
        lda MMIDX,y             ; its picture: 40 bytes
        sta gptr
        lda #0
        sta gptr+1
        lda gptr                ; * 40 = (n * 4 + n) * 8
        asl a
        asl a
        adc gptr
        asl a
        rol gptr+1
        asl a
        rol gptr+1
        asl a
        rol gptr+1
        sta gptr
        lda gptr+1
        clc
        adc #>MMPIC
        sta gptr+1
        txa                     ; row * 128 + column * 8 = square * 8
        sta mm_d
        lda #0
        asl mm_d
        rol a
        asl mm_d
        rol a
        asl mm_d
        rol a
        ora #>($a000 + BACKMM - $4000)
        sta mm_d+1
        phx
        ldy #0
        ldx #5
_pl     lda mm_d
        sta _st+1
        lda mm_d+1
        sta _st+2
        phx
        ldx #0
-       lda (gptr),y
_st     sta $ffff,x
        iny
        inx
        cpx #8
        bne -
        plx
        lda mm_d+1
        clc
        adc #>MPLANE
        sta mm_d+1
        dex
        bne _pl
        plx
_same   inx
        bne _sq
        lda #0
        jsr set_win2
        lda #MAIN_BANK
        jsr setbank
        lda #1
        sta mmflip
_view   tmark 4
        lda #1
        sta gflip
        rts
        .if TEST
; test builds: how long drawing took, in milliseconds (hex), right of the status lines:
; squares, walls, auto-map, things, all (each from the start)
tm_start
        sta $dd0e
        sta $dd0f
        lda #<1021
        sta $dd04
        lda #>1021
        sta $dd05
        lda #$ff
        sta $dd06
        sta $dd07
        lda #$51                ; B counts what A counts out
        sta $dd0f
        lda #$11
        sta $dd0e
        rts
tm_show                         ; line A
        phx
        phy
        tay
        lda tm_row,y
        sta _a+1
        sta _b+1
        lda tm_rowh,y
        sta _a+2
        clc
        adc #>(COLRAM - SCREEN)
        sta _b+2
        ldx #2
-       lda $dd07               ; (until two readings agree)
        sta tm_hi
        lda $dd06
        ldy $dd07
        cpy tm_hi
        bne -
        eor #$ff
        pha
        and #15
        jsr _put
        pla
        lsr a
        lsr a
        lsr a
        lsr a
        jsr _put
        lda tm_hi
        eor #$ff
        and #15
        jsr _put
        ply
        plx
        rts
_put    ora #48
        cmp #58
        bcc _a
        sbc #57
_a      sta $ffff,x
        lda #1
_b      sta $ffff,x
        dex
        rts
tm_hi   .byte 0
tm_row  .byte <(SCREEN + (range(5) + 18) * 40 + 37)
tm_rowh .byte >(SCREEN + (range(5) + 18) * 40 + 37)
        .endif
mm_d    .word 0
        .cerror (<BACKMM) != 0 || (BACKMM & $07ff) != 0, "auto-map buffer"

; ---------------------------------------------------------------------------
; sound: the game's register copies go to both SIDs, except while a song plays
sid_trig .byte 0                ; not 0: a new note, even if the gate never closed
sid_play
        lda mf_on
        bne _r
        lda sid_trig
        beq +
        lda #0
        sta sid_trig
        lda SID+$04
        and #$fe
        sta $d404
        sta $d424
+       ldx #0
-       lda SID,x
        cpx #4
        beq +
        sta $d400,x
        sta $d420,x
+       inx
        cpx #$19
        bne -
        lda SID+$04
        sta $d404
        sta $d424
_r      rts

; the X16's recorded sounds: none here
smp_play
smp_queue
        clc
smp_stop
smp_dying
        rts

; ---------------------------------------------------------------------------
; the keyboard, once a frame. The keys typed wait in kbuf.
kb_init lda #$ff
        sta $dc02
        lda #0
        sta $dc03
        sta $dc0e
        sta $dc0f
        rts

KB_DELAY = 22                   ; frames before a held key repeats
KB_RATE = 5                     ; and from then on
KBUF    = 8
kb_scan ldx #7
        lda #$7f
_row    sta $dc00
        pha
-       lda $dc01
        cmp $dc01
        bne -
        eor #$ff
        sta kb_now,x
        pla
        sec
        ror a
        dex
        bpl _row
        lda #$ff
        sta $dc00
        lda $dc00               ; joystick in port 2
        eor #$ff
        and #$1f
        sta kb_joy
        lda kb_now+1            ; the shift keys
        and #$80
        sta kb_shift
        lda kb_now+6
        and #$10
        ora kb_shift
        sta kb_shift
        lda kb_now+1
        and #$7f
        sta kb_now+1
        lda kb_now+6
        and #$ef
        sta kb_now+6
        ldx #7                  ; a key that was not down the last time
_new    lda kb_old,x
        eor #$ff
        and kb_now,x
        bne _found
        dex
        bpl _new
        lda kb_key              ; the last one, still held?
        beq _save
        lsr a
        lsr a
        lsr a
        tax
        lda kb_key
        and #7
        tay
        lda kb_now,x
        and kb_bit,y
        beq _up
        dec kb_t
        bne _save
        lda #KB_RATE
        sta kb_t
        lda kb_key
        jsr _put
        bra _save
_up     lda #0
        sta kb_key
        bra _save
_found  ldy #0
-       lsr a
        bcs +
        iny
        bra -
+       sty kb_t
        txa
        asl a
        asl a
        asl a
        ora kb_t
        sta kb_key              ; (key 0, DEL, does not repeat)
        ldy #KB_DELAY
        sty kb_t
        jsr _put
_save   ldx #7
-       lda kb_now,x
        sta kb_old,x
        dex
        bpl -
        rts
_put    tax
        lda kb_tab,x
        beq _r
        ldy kb_shift
        beq +
        cmp #$11                ; with shift only the cursor keys differ
        beq _shift
        cmp #$1d
        bne +
_shift  ora #$80
+       ldx kb_n
        cpx #KBUF
        bcs _r
        sta kbuf,x
        inc kb_n
_r      rts
kb_bit  .byte 1, 2, 4, 8, 16, 32, 64, 128
kb_now  .fill 8, 0
kb_old  .fill 8, $ff
kb_shift .byte 0
kb_joy  .byte 0
kb_key  .byte 0
kb_t    .byte 0
kb_n    .byte 0
kbuf    .fill KBUF, 0
kb_tab  .byte $14, $0d, $1d, $88, $85, $86, $87, $11
        .byte $33, $57, $41, $34, $5a, $53, $45, 0
        .byte $35, $52, $44, $36, $43, $46, $54, $58
        .byte $37, $59, $47, $38, $42, $48, $55, $56
        .byte $39, $49, $4a, $30, $4d, $4b, $4f, $4e
        .byte $2b, $50, $4c, $2d, $2e, $3a, $40, $2c
        .byte 0, $2a, $3b, $13, 0, $3d, $5e, $2f
        .byte $31, $5f, 0, $32, $20, 0, $51, 3

GETIN                           ; A = key or 0 (Z set when none)
        .if TEST
        jmp test_key
        .else
        lda kb_n
        beq +
        phx
        sei
        lda kbuf
        pha
        ldx #0
-       lda kbuf+1,x
        sta kbuf,x
        inx
        cpx #KBUF-1
        bne -
        dec kb_n
        cli
        pla
        plx
        cmp #0
+       rts
        .endif

kbflush lda #0                  ; forget the keys typed so far
        sta kb_n
        sta keyq_n
        rts

; the joystick as the X16's controller. 1 = pressed:
;   A, jmove   bit 0 right, 1 left, 2 down, 3 up (4 R, 5 L)
;   jbtn       bit 7 B (use), ...
joyread phx
        ldx #0
        stx jbtn
        lda kb_joy              ; fire right left down up
        and #$10
        beq +
        lda #$80
        sta jbtn
+       lda kb_joy              ; up, down, left, right are bits 0-3 here
        and #15
        tax
        lda joybits,x
        sta jmove
        plx
        lda jmove
        rts
joybits .byte 0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15
jmove   .byte 0
jbtn    .byte 0
jpad    .byte 0

        .if TEST
; test builds play the key script in block TKEY_BANK: (frames to wait, key)
; pairs. Key $fe: black turns pink for a moment, then tools\test.ps1 takes a picture;
; $ff: it is over, black turns light blue.
test_key
        phx
        phy
        lda #TKEY_BANK
        jsr setbank
        lda frame
        sec
        sbc tk_last
        cmp (tk_ptr),z
        bcc _no
        lda frame
        sta tk_last
        ldy #1
        lda (tk_ptr),y
        pha
        lda tk_ptr
        clc
        adc #2
        sta tk_ptr
        bcc +
        inc tk_ptr+1
+       pla
        cmp #$f0
        bcs _cmd
        jmp _key
_cmd    cmp #$fe
        bcs _pic
        cmp #$f3                ; $f3: stay at picture n of a move
        beq _hold
        ldx #$ff                ; $f0: the party is dead, $f1: it has won,
        txs
        cmp #$f1                ; $f2: go to level, x, y, facing, torch
        bcc _dead
        beq _won
        jsr _more
        pha
        lda #MAIN_BANK
        jsr setbank
        pla
        pha
        jsr stash_level
        pla
        sta p_lvl
        jsr _more
        sta p_x
        jsr _more
        sta p_y
        jsr _more
        sta p_dir
        jsr _more
        sta p_light
        lda #MAIN_BANK
        jsr setbank
        cli
        jmp start_game
_hold   jsr _more
        sta gl_hold
        lda #0
        sta gl_on
        jmp _key
_dead   lda #MAIN_BANK
        jsr setbank
        jmp game_over
_won    lda #MAIN_BANK
        jsr setbank
        jmp win_game
_more   lda #TKEY_BANK          ; the next number (each has a filler before it)
        jsr setbank
        ldy #1
        lda (tk_ptr),y
        pha
        lda tk_ptr
        clc
        adc #2
        sta tk_ptr
        bcc +
        inc tk_ptr+1
+       pla
        rts
_pic    cmp #$fe
        bne _end
        lda #1
        sta snap_t
        lda #0
        sta $d020
        lda #15                 ; black turns pink for a moment,
        sta $d100
        sta $d300
        lda #25
        jsr _wait
        lda #0
        sta $d100
        sta $d300
        lda #45                 ; and then everything stands still
        jsr _wait
        lda #0
        sta snap_t
        lda frame
        sta tk_last
_no     lda #0
_key    pha
        lda #MAIN_BANK
        jsr setbank
        pla
        ply
        plx
        cmp #0
        rts
_end    lda #1
        sta snap_t
        lda #0
        sta $d020
        lda #15                 ; light blue: the end
        sta $d200
        sta $d300
        bra *
_wait   sta tk_n
        lda frame
        sta tk_last
-       lda frame
        sec
        sbc tk_last
        cmp tk_n
        bcc -
        rts
tk_n    .byte 0
tk_last .byte 0
snap_t  .byte 0
        .endif
        .cerror * > $2000, "the interrupt's code must stay below window 2"
