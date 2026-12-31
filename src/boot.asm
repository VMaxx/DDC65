; ===========================================================================
;  BOOT - the program on the disk that BASIC loads (AUTOBOOT.C65)
; ===========================================================================
; It checks for the RAM expansion, takes over the machine, shows the splash
; picture and loads everything else to where it belongs, sector by sector
; (the list is made by tools\make_d81.py). The last part
; is the game itself, which it then starts.
; It works from $9a00, which the game does not need until it has started.
        .cpu "4510"
HOME    = $9a00
dk_ptr  = $20                   ; zero page
src     = $22
left    = $24
tabp     = $26

        * = $2001
        .word (+), 10
        .null $fe, $02, "0:", $9e, format("%d", start) ; BANK 0: SYS start
+       .word 0

        .enc "none"
start   sei
        lda #0                  ; no KERNAL, no BASIC
        tax
        tay
        taz
        map
        eom
        tab                     ; zero page at 0, stack at $01xx: BASIC has its own
        see
        ldy #1
        tys
        ldx #$ff
        txs
        lda #$2f
        sta $00
        lda #$35                ; RAM and I/O
        sta $01
        lda #$a5
        sta $d02f
        lda #$96
        sta $d02f
        lda #0                  ; the RAM expansion's controller, if there is one: its first
        sta $d0a0               ; bank, and not for the picture
        lda #$04                ; no ROM, the palette all in RAM
        sta $d030
        lda #$7f
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda #0
        sta $d01a
        ldx #0                  ; a byte to $80000 and $fc000 and back, by DMA
-       jsr test
        bne noram
        inx
        cpx #2
        bne -
        lda #<body
        sta src
        lda #>body
        sta src+1
        lda #<HOME
        sta dk_ptr
        lda #>HOME
        sta dk_ptr+1
        ldx #>(body_len + 255)
        ldy #0
-       lda (src),y
        sta (dk_ptr),y
        iny
        bne -
        inc src+1
        inc dk_ptr+1
        dex
        bne -
        jmp HOME

noram   ldx #0                  ; BASIC's screen, 80 columns at $0800
-       lda msg,x
        beq *
        sta $0800 + 14 * 80,x
        inx
        bne -
        .enc "basicscr"
        .cdef "  ", 32
        .cdef "AZ", 1
        .cdef "09", 48
msg     .null "DARKDELVE NEEDS THE 512K RAM EXPANSION"
        .enc "none"

test    lda tbank,x             ; Z = 1 if the RAM is there
        sta l1+8
        sta l2+5
        lda thi,x
        sta l1+7
        sta l2+4
        lda #$a5
        sta cell
        jsr both
        bne +
        lda #$5a
        sta cell
        jsr both
+       rts
both    lda #0
        sta $d702
        lda #>l1
        sta $d701
        lda #<l1
        sta $d700
        lda #0
        sta back
        sta $d702
        lda #>l2
        sta $d701
        lda #<l2
        sta $d700
        lda back
        cmp cell
        rts
tbank   .byte 8, 15
thi     .byte $00, $c0
l1      .byte 0
        .word 1, cell
        .byte 0
        .word 0
        .byte 8, 0, 0, 0
l2      .byte 0
        .word 1, 0
        .byte 8
        .word back
        .byte 0, 0, 0, 0
cell    .byte 0
back    .byte 0

body    .logical HOME
        lda #$50                ; fast, bitplanes
        sta $d031
        lda #0                  ; dark until the picture is there
        sta $d032
        sta $d03b
        sta $d03c
        sta $d03d
        sta $d020
        sta $d021
        lda #0
        sta $d011
        tax
-       lda #0
        sta $d100,x
        sta $d200,x
        sta $d300,x
        inx
        bne -
        lda #$aa
        sta $d033
        sta $d034
        lda #$cc
        sta $d035
        sta $d036
        lda #$ee
        sta $d037
        sta $d038
        jsr dk_open
        lda #<boot_tab
        sta tabp
        lda #>boot_tab
        sta tabp+1
_part   ldy #0                  ; first sector, number of sectors, 8K block, page in it
        lda (tabp),y
        pha
        iny
        lda (tabp),y
        tax
        pla
        jsr dk_seek
        ldy #2
        lda (tabp),y
        beq _done
        cmp #$ff
        beq _show
        sta left
        iny
        lda (tabp),y
        jsr window
        ldy #4
        lda (tabp),y
        clc
        adc #$a0
        sta dk_ptr+1
        lda #0
        sta dk_ptr
_sect   lda dk_ptr+1            ; into the next block?
        cmp #$c0
        bcc +
        sbc #$20
        sta dk_ptr+1
        lda blk
        inc a
        jsr window
+       jsr dk_read
        bcs _bad
        dec left
        bne _sect
_next   lda tabp
        clc
        adc #5
        sta tabp
        bcc _part
        inc tabp+1
        bra _part
_show   ldx #63                 ; the picture is there
-       lda spal,x
        sta $d100,x
        lda spal+64,x
        sta $d200,x
        lda spal+128,x
        sta $d300,x
        dex
        bpl -
        lda #$3f
        sta $d032
        lda #$1b
        sta $d011
        bra _next
_done   jsr dk_close
        ldy #0                  ; no window
        jsr nowin
        jmp GAME_START
_bad    inc $d020               ; a read error: it blinks
        bra _bad

window  sta blk                 ; 8K block A at $a000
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
        ora #$20
        taz
        bra domap
nowin   ldz #0
domap   lda #0
        tax
        map
        ldz #0
        eom
        rts
blk     .byte 0
        .include "f011.asm"
        .include TABFILE           ; (made by tools\make_d81.py)
spal    .binary "../gen/splash65.pal"
        .cerror * > $a000, "the loader is too long"
        .endlogical
body_len = * - body
