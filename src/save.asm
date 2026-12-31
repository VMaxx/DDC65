; ===========================================================================
;  SAVE - the saved game, on the last track of the disk
; ===========================================================================
; It is "DD", a version byte, the sum of the data bytes, their number (2 bytes), then the
; state block (state_start up to save_end), in sectors SAVE_SEC on. It is put together in
; SAVE_BANK, and read back after saving to be sure. Loading checks it before anything in
; the game changes.

SV_DATA = $a006
SV_SECS = (SV_DATA - $a000 + state_end - state_start + 511) / 512
        .cerror SV_SECS > 16, "the save is too long"
SV_VER  = 3                     ; and 4 for a random dungeon

sv_len  .word 0
sv_sum  .byte 0

; k_save body: C=1 if it failed
sv_save jsr sv_len_of
        lda #<state_start
        sta ptr0
        lda #>state_start
        sta ptr0+1
        jsr sv_ptr1
        lda sv_len
        pha
        lda sv_len+1
        pha
        lda #SAVE_BANK
        jsr setbank
        stz sv_sum
_copy   lda (ptr0),z
        sta (ptr1),z
        clc
        adc sv_sum
        sta sv_sum
        inc ptr0
        bne +
        inc ptr0+1
+       jsr sv_step
        bne _copy
        lda #"D" + 64
        sta $a000
        sta $a001
        lda rd_on
        clc
        adc #SV_VER
        sta $a002
        lda sv_sum
        sta $a003
        pla
        sta $a005
        pla
        sta $a004
        lda #<SAVE_SEC
        ldx #>SAVE_SEC
        ldy #SV_SECS
        jsr sec_write
        lda #MAIN_BANK          ; (C is kept)
        jsr setbank
        bcs _fail
        jsr sv_len_of           ; read it back
        lda sv_sum
        pha
        lda sv_len
        pha
        lda sv_len+1
        pha
        lda #SAVE_BANK
        jsr sv_fetch
        pla
        eor sv_len+1
        sta tmp0
        pla
        eor sv_len
        ora tmp0
        sta tmp0
        pla
        bcs _fail
        eor sv_sum
        ora tmp0
        bne _fail
        clc
        rts
_fail   sec
        rts

; C=0 and the save loaded; C=1 and A/Y = the message if not
sv_load lda #SAVE_BANK
        jsr sv_fetch
        bcc +
        cmp #0
        beq _bad
        lda #<s_nosave
        ldy #>s_nosave
        sec
        rts
_bad    lda #<s_badsave
        ldy #>s_badsave
        sec
        rts
+       lda #<state_start
        sta ptr0
        lda #>state_start
        sta ptr0+1
        jsr sv_ptr1
        lda #SAVE_BANK
        jsr setbank
        lda $a002
        sec
        sbc #SV_VER
        sta rd_on
-       lda (ptr1),z
        sta (ptr0),z
        inc ptr0
        bne +
        inc ptr0+1
+       jsr sv_step
        bne -
        lda #MAIN_BANK
        jsr setbank
        clc
        rts

; the file -> bank A, checked: C=0, sv_len and sv_sum; or C=1 and A = 0 if it
; is damaged, 1 if there is none
sv_fetch
        jsr setbank
        lda #<SAVE_SEC
        ldx #>SAVE_SEC
        ldy #SV_SECS
        jsr sec_read
        bcs _none
        lda $a004
        sta sv_len
        lda $a005
        sta sv_len+1
        ora sv_len
        beq _none
        lda sv_len+1            ; not longer than the state block
        cmp #>(state_end - state_start + 256)
        bcs _dam
        lda $a000
        ora $a001
        beq _none
        lda $a000
        cmp #"D" + 64
        bne _dam
        cmp $a001
        bne _dam
        lda $a002
        cmp #SV_VER
        beq +
        cmp #SV_VER + 1
        bne _dam
        lda SV_DATA + (rd_sver - state_start)
        cmp #RD_VER             ; its levels would come out differently
        bne _dam
+
        lda $a003
        sta sv_sum
        lda sv_len
        pha
        lda sv_len+1
        pha
        jsr sv_ptr1
        stz tmp0
-       lda (ptr1),z
        clc
        adc tmp0
        sta tmp0
        jsr sv_step
        bne -
        pla
        sta sv_len+1
        pla
        sta sv_len
        lda tmp0
        cmp sv_sum
        bne _dam
        lda #MAIN_BANK
        jsr setbank
        clc
        rts
_dam    lda #0
        bra +
_none   lda #1
+       pha
        lda #MAIN_BANK
        jsr setbank
        pla
        sec
        rts

sv_ptr1 lda #<SV_DATA
        sta ptr1
        lda #>SV_DATA
        sta ptr1+1
        rts

; ptr1 + 1, sv_len - 1; Z set at the end
sv_step inc ptr1
        bne +
        inc ptr1+1
+       lda sv_len
        bne +
        dec sv_len+1
+       dec sv_len
        lda sv_len
        ora sv_len+1
        rts

; sv_len = the state block's length up to save_end
sv_len_of
        jsr save_end
        txa
        sec
        sbc #<state_start
        sta sv_len
        tya
        sbc #>state_start
        sta sv_len+1
        rts

; Y sectors from sector A/X on, to or from $a000 in window 1. C=1 if it failed
sec_write
        sec
        bra +
sec_read
        clc
+       php
        phy
        jsr dk_seek
        lda dk_t                ; (dk_open does not touch the place)
        jsr dk_open
        lda #<$a000
        sta dk_ptr
        lda #>$a000
        sta dk_ptr+1
        ply
        plp
_l      php
        phy
        bcs _wr
        jsr dk_read
        bra +
_wr     jsr dk_write
+       bcs _bad
        ply
        plp
        dey
        bne _l
        jsr dk_close
        clc
        rts
_bad    ply
        plp
        jsr dk_close
        sec
        rts
        .include "f011.asm"
