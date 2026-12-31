; ===========================================================================
;  Commodore 65: memory map and hardware registers
; ===========================================================================
; The game code still draws as it did on the C64: into a character screen, a
; colour screen and copies of the VIC and SID registers. Here these are
; ordinary RAM, and c65.asm shows them on the bitplanes.
;
; What the CPU sees (nothing of the ROM is used once the game runs):
;   $0400-$06ff  scratch (main.asm)
;   $0700-$07ff  the VIC and SID register copies
;   $0800-$9eff  the program, its tables, then buffers and the game state
;   $2000-$3fff  now and then window 2: a block of data, for the 3D view (set_win2)
;   $a000-$bfff  window 1: one of the 8K blocks below (setbank); MAIN_BANK nearly always
;   $c000-$dfff  I/O at $d000; now and then the second half of window 1 (setbank16)
;   $ff40-$ffff  the interrupt vectors
; Code that uses window 2 must not lie in $2000-$3fff itself, nor may the interrupt.
;
; The C65's memory in blocks of 8K (block * $2000 = address):
;   0-4          bank 0: what is above
;   5, 6, 7      bank 0: bitplanes 0, 2, 4
;   8            MAIN_BANK: screens, the level map
;   9-12         VT_BANK, TAB_BANK, RAY_BANK, MUS_BANK (gen\view.asm)
;   13, 14, 15   bank 1: bitplanes 1, 3, 5
;   64-127       the RAM expansion, 512K from $80000: textures, pictures, levels (gen\view.asm);
;                111-118 the glide's tables and floors (glide.asm), 119 copy_view's DMA jobs, 120 free;
;                121 the test builds' keys, 122 the saved game on its way to and from
;                the disk, 124-127 the view and auto-map being drawn

tmark   .macro                  ; test builds: note the time (tm_show in c65.asm)
        .if TEST
        lda #\1
        jsr tm_show
        .endif
        .endm

MAIN_BANK = 8
TKEY_BANK = 121
SAVE_BANK = 122

; MAIN_BANK
SCREEN  = $a000                 ; game screen (only text rows 17-24 are shown)
SCREEN2 = $a400                 ; full-screen text pages (title, inventory, ...)
COLRAM  = $a800                 ; text colours of both
MMTILE  = $ae00                 ; auto-map: 16x16 tiles
MMCOL   = $af00                 ; and their colours
SHOWN   = $b000                 ; the characters on the bitplanes now
SHOWNC  = $b400                 ; and their colours
map     = $bc00                 ; the current level, page aligned

; BACK_BANK on: the view, 6 planes of 16 rows of 24 characters; then the auto-map,
; 6 planes of 16 rows of 16
VPLANE  = 192 * 16              ; from plane to plane
BACKMM  = VPLANE * 6
MPLANE  = 128 * 16
BACK_PG = BACK_BANK * 32        ; in pages

; low memory
VIC     = $0700                 ; copy of $d000-$d02e
SID     = $0740                 ; copy of $d400-$d418

; sectors of the disk (tools\make_d81.py)
SAVE_SEC = 1580
UNLOCK_SEC = 1579

; reading the data blocks: fl_read copies fl_cnt bytes from (fl_bank, FL_FL),
; FL_FL in $a000-$bfff, to FL_RAM (low memory or MAIN_BANK). All three move on.
FL_FL    = $e0                  ; zero page, 2 bytes
FL_RAM   = $e2                  ; zero page, 2 bytes
dk_ptr   = $e4
gptr     = $e6
tk_ptr   = $e8                  ; test builds: the key script
; the interrupt's
ip0      = $ea
ip1      = $ec
ip2      = $ee
ip3      = $f0
idp      = $f2                  ; dl2
ich      = $f4
icol     = $f5
im0      = $f6
im1      = $f7
im2      = $f8
im3      = $f9
im4      = $fa
irow     = $fb
ileft    = $fc
mf_ptr   = $fd
