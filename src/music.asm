; ===========================================================================
;  MUSIC - plays the songs on the SIDs, from the frame interrupt
; ===========================================================================
; The C64 version's player and arrangements (tools\midi2sid.py). A song in MUS_BANK:
; v,n = note on (v voice 0-2, n note), $10|v = note off, $80|n = wait n ticks,
; $FF = end. While one is on it has the SIDs, and the sound effects wait.

MUS_DEAD  = 0                   ; song numbers
MUS_WIN   = 1
MUS_TITLE = 2
        .weak
MUS_VOL = $0f                   ; the music's volume
        .endweak

music_start                     ; A = song
        sei
        pha
        jsr music_quiet
        ldx #0                  ; the pitches: 96 low, 96 high bytes
        lda ntsc
        beq +
        ldx #>(MF_NTSC - MF_PAL)
        lda #<(MF_NTSC - MF_PAL)
+       clc
        adc #<MF_PAL
        sta mf_flo+1
        txa
        adc #>MF_PAL
        sta mf_flo+2
        lda mf_flo+1
        clc
        adc #96
        sta mf_fhi+1
        lda mf_flo+2
        adc #0
        sta mf_fhi+2
        lda #0
        sta mf_wait
        plx
        stx mf_song
        jsr mf_rewind
        lda #0
        sta mf_pw
        lda #8
        sta mf_pw+1
        lda #1
        sta mf_pwdir
        sta mf_on
        cli
        rts

mf_rewind
        ldx mf_song
        lda mf_lo,x
        sta mf_ptr
        lda mf_hi,x
        sta mf_ptr+1
        rts

music_quiet
        ldx #$18
        lda #0
        sta sfx_timer
-       sta $d400,x
        sta $d420,x
        dex
        bpl -
        lda #MUS_VOL
        sta $d418
        sta $d438
        rts

music_stop                      ; silence, back to sound-effect setup
        sei
        jsr music_quiet
        lda #0
        sta mf_on
        jsr sid_init
        cli
        rts

music_update                    ; called from the interrupt, 50 times a second
        lda mf_on
        bne +
        rts
+       lda mf_wait
        beq _go
        dec mf_wait
        jmp mf_fx
_go     lda #MUS_BANK
        jsr imap
        jsr mf_next
        lda #MAIN_BANK
        jsr imap
        jmp mf_fx
mf_next ldy #0
        lda (mf_ptr),y
        cmp #$ff
        bne +
        lda mf_song             ; the end: the title music starts again
        cmp #MUS_TITLE
        beq mf_rewind
        ldx #14                 ; the others are over
-       lda mf_wave,x
        jsr mf_gate
        txa
        sec
        sbc #7
        tax
        bcs -
        lda #0
        sta mf_on
        rts
+       cmp #$80
        bcc +
        and #$7f
        sta mf_wait
        lda #1
        jmp mf_adv
+       cmp #$10
        bcs mf_off
        tax                     ; note on: voice, then note
        iny
        lda (mf_ptr),y
        tay
        lda mf_voff,x
        tax
        lda mf_wave,x
        jsr mf_gate               ; gate off: retrigger the envelope
mf_flo  lda $ffff,y
        sta $d400,x
        sta $d420,x
mf_fhi  lda $ffff,y
        sta $d401,x
        sta $d421,x
        lda mf_ad,x
        sta $d405,x
        sta $d425,x
        lda mf_sr,x
        sta $d406,x
        sta $d426,x
        lda mf_wave,x
        ora #1
        jsr mf_gate
        lda #2
        jsr mf_adv
        jmp mf_next
mf_off  and #$0f
        tax
        lda mf_voff,x
        tax
        lda mf_wave,x
        jsr mf_gate
        lda #1
        jsr mf_adv
        jmp mf_next
mf_gate sta $d404,x
        sta $d424,x
        rts
mf_adv  clc
        adc mf_ptr
        sta mf_ptr
        bcc +
        inc mf_ptr+1
+       rts
mf_fx   lda mf_pwdir            ; slow pulse-width sweep, voices 1 and 2
        bne _up
        lda mf_pw
        sec
        sbc #$18
        sta mf_pw
        bcs +
        dec mf_pw+1
+       lda mf_pw+1
        cmp #$03
        bcs _setpw
        inc mf_pwdir
        bne _setpw
_up     lda mf_pw
        clc
        adc #$18
        sta mf_pw
        bcc +
        inc mf_pw+1
+       lda mf_pw+1
        cmp #$0d
        bcc _setpw
        dec mf_pwdir
_setpw  lda mf_pw
        sta $d402
        sta $d422
        sta $d409
        sta $d429
        lda mf_pw+1
        sta $d403
        sta $d423
        eor #$0f
        sta $d40a
        sta $d42a
        rts

mf_voff .byte 0, 7, 14
;              v1 (lead)           v2 (middle)          v3 (bass)
mf_wave .byte $40,0,0,0,0,0,0,     $40,0,0,0,0,0,0,     $20
mf_ad   .byte $09,0,0,0,0,0,0,     $0a,0,0,0,0,0,0,     $09
mf_sr   .byte $a6,0,0,0,0,0,0,     $86,0,0,0,0,0,0,     $a5
mf_pw   .word 0
mf_pwdir .byte 0
mf_wait .byte 0
mf_song .byte 0
        .cerror music_update < $4000 && * > $2000, "the interrupt's code must not lie in window 2"
