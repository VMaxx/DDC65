; ===========================================================================
;  INTRO - the splash picture with the title music, then the credits
; ===========================================================================
; The loader (boot.asm) has put the picture on the bitplanes. Only its colour 31, that
; of light grey text, is free for a line of text.

CREDITS = 200                   ; the credits stay at least this long, in 1/50 s

intro   lda #MUS_TITLE
        jsr music_start
        ldx #0                  ; onto the picture: every other place of the page
-       lda s_press,x           ; stays as it is (show_text)
        beq +
        sta SCREEN2 + SPL_ROW * 40 + 14,x
        lda #15
        sta COLRAM + SPL_ROW * 40 + 14,x
        inx
        bne -
+
-       jsr waitkey
        cmp #$20
        bne -
        lda #<pal_first         ; the game's colours
        sta gptr
        lda #>pal_first
        sta gptr+1
        sei
        lda #0
        sta $d032               ; (dark while the picture goes)
        jsr set_pal
        sta intro_on
        lda #$ff                ; clears the bitplanes
        sta textmode
        jsr full_on
        lda #0
        sta intro_on
        cli
        lda #<page_credits
        sta ptr0
        lda #>page_credits
        sta ptr0+1
        jsr draw_page
        lda frame
        sta lastframe
-       lda frame               ; until the bitplanes are clear
        cmp lastframe
        beq -
        lda #$3f
        sta $d032
        jsr kbflush
-       jsr getin               ; a key skips the wait
        bne +
        lda frame
        sec
        sbc lastframe
        cmp #CREDITS
        bcc -
+       jmp music_stop

s_press .null "PRESS SPACE"
        .include "../gen/splash65.asm"

page_credits
        .byte 5, 13, 7
        .null "DARKDELVE C65"
        .byte 7, 7, 15
        .null "AN ORIGINAL DUNGEON CRAWL"
        .byte 8, 8, 15
        .null "FOR THE COMMODORE 65"
        .byte 12, 17, 3
        .null "MUSIC"
        .byte 14, 6, 1
        .null format("%cOPENING 03%c AND %cOPENING 02%c", 34, 34, 34, 34)
        .byte 15, 10, 1
        .null "FROM FANTASY MUSICA"
        .byte 16, 12, 15
        .null "BY BEAU BUCKLEY"
        .byte 17, 9, 15
        .null "LICENSED CC BY-SA 4.0"
        .byte 18, 12, 12
        .null "ARRANGED FOR SID"
        .byte $ff
