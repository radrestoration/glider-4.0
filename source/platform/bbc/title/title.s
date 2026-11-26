; ===================================================================== Glider: title program
; The first program on the disc (!BOOT: *SRLOAD the sideways banks, then *RUN TITLE); it
; chains the game (*LOAD BOOTI, *RUN GAME).  After a game the game-over overlay runs it
; again.  Mac "idle" mode: the room picture with a glider and a paper plane flying across;
; the menu: start, high scores, how to play.
;
; Screens: tools/title_assets.py draws them (TMENU: the backdrop with the title and the menu
; panel; THELP1/2); this program unpacks them with the game's LZSA2 decoder, which !BOOT
; put in bank 7 at &BED0:
;   TMENU -> bank 7 &8000 (the clean copy the sprites are erased from) -> the screen
;   THELP -> straight onto the screen (the packed file, loaded to end at &5800, is just
;            below it; the decoder writes main RAM as it does for the game's room files)
; Keys (b-em keyboard.c): Up &39, Down &29, RETURN &49, SPACE &62, ESCAPE &70.
        .setcpu "6502"

.include "platform.inc"
.include "bbc_data.inc"
.include "title_data.inc"
.include "gfx.inc"
.include "title_zp.inc"          ; SRC DP P2 PTR T0 T1 T2 T5 T6: where the game has them (DEC7)

LZSA2   = $BED0                 ; bank 7 (build/bbc/DEC7, !BOOT)
PACKEND = $5800                 ; packed files are loaded to end here (they carry their length)
SPRBASE = $3000                 ; TSPR (loaded here)
K_UP    = $39
K_DOWN  = $29
K_RET   = $49
K_SPACE = $62
K_ESC   = $70

.zeropage
SCR:    .res 2
VP:     .res 2
NUM:    .res 3                  ; gfx.s NUMSTR
SPX:    .res 2                  ; sprite x (signed, pixels)
SPP:    .res 2                  ; sprite data pointer
SPR_N:  .res 1                  ; sprite 0 / 1 being drawn
SPR_WB: .res 1
SPR_H:  .res 1
SPR_C:  .res 1                  ; byte column (signed)
SPR_R:  .res 1                  ; row
SPR_Y:  .res 1

.bss
CURBANK: .res 1
FILEBLK: .res 18
MSEL:   .res 1                  ; selected menu item
KPREV:  .res 1                  ; keys down last time: bit 0 up, 1 down, 2 RETURN / SPACE
XL:     .res 2                  ; the two sprites: x (lo, hi)
XH:     .res 2
GFXVARS
SCOREVARS
TSPRVARS
LETUP:  .res 1
SCBUF_END:

.code
; ===================================================================== start
ENTRY:
        lda #229                ; ESCAPE is an ordinary key
        ldx #1
        ldy #0
        jsr OSBYTE
        sei                     ; main RAM screen, normal display (the game leaves ACCCON as it likes)
        lda ACCCON
        and #$FA
        sta ACCCON
        cli
        ldx #0
:       lda VDUINIT,x
        jsr OSWRCH
        inx
        cpx #VDUINIT_N
        bne :-
        lda #$FF
        sta CURBANK
        lda #<TSPRNAME          ; the sprites
        ldx #>TSPRNAME
        ldy #0
        jsr LOADRAW
        jsr LOADMENU
        lda #0
        sta MSEL
        sta KPREV
        jsr SHOWMENU
        jsr SPRINIT

.include "title_loop.s"

; ---------------------------------------------------------------- chain to the game
; BOOTI (the game's start-up code) goes to &5610, below the screen; the game then runs
; and replaces this program (it loads over &0E00 - nothing returns)
STARTGAME:
        ldx #<CMD_BOOTI
        ldy #>CMD_BOOTI
        jsr OSCLI
        ldx #<CMD_GAME
        ldy #>CMD_GAME
        jsr OSCLI
        jmp STARTGAME           ; (not reached)
CMD_BOOTI: .byte "LOAD BOOTI 5610",13
CMD_GAME:  .byte "RUN GAME",13

; ===================================================================== screens
; the menu screen: the clean copy (bank 7) to the screen, the bar on the selected item
SHOWMENU:
        lda #7
        jsr HAL_PAGE
        lda #<$8000
        sta SRC
        lda #>$8000
        sta SRC+1
        lda #<$5800
        sta DP
        lda #>$5800
        sta DP+1
        ldx #40
        ldy #0
:       lda (SRC),y
        sta (DP),y
        iny
        bne :-
        inc SRC+1
        inc DP+1
        dex
        bne :-
        lda MSEL
        jmp INVBAR

.include "title_bar.s"

; the menu screen into bank 7
LOADMENU:
        lda #<TMENUNAME
        ldx #>TMENUNAME
        ldy #0
        jsr LOADPACKED
        ldx #<$8000
        ldy #>$8000
        jmp UNPACKTO

; page A of the help (1, 2)
HELP:   lda #<THELP1NAME
        ldx #>THELP1NAME
        ldy #0
        jsr SHOWPAGE
        bcs @rts                ; ESCAPE: back to the menu
        lda #<THELP2NAME
        ldx #>THELP2NAME
        ldy #0
        jmp SHOWPAGE
@rts:   rts

; name A/X -> straight onto the screen, then a key: C=1 if it was ESCAPE
SHOWPAGE:
        jsr LOADPACKED
        ldx #<$5800
        ldy #>$5800
        jsr UNPACKTO
        jmp ANYKEY

SCORES: jsr LOADSC
        lda #$FF                ; no new entry to mark
        sta GO_RANK
        jsr DRAWHI
        jmp ANYKEY

; wait until all keys are up, then until RETURN / SPACE / ESCAPE: C=1 for ESCAPE
ANYKEY: lda #0
        sta LETUP
@w:     jsr VSYNC
        lda #K_ESC
        jsr INKEY
        beq @esc
        lda #K_RET
        jsr INKEY
        beq @dn
        lda #K_SPACE
        jsr INKEY
        beq @dn
        lda #1
        sta LETUP
        bne @w
@dn:    lda LETUP
        beq @w
        clc
        rts
@esc:   sec
        rts

; ===================================================================== keys
; A = key edges since the last call: bit 0 Up, 1 Down, 2 RETURN or SPACE
KEYS:   lda #0
        sta T5
        lda #K_UP
        jsr INKEY
        bne :+
        lda #1
        sta T5
:       lda #K_DOWN
        jsr INKEY
        bne :+
        lda T5
        ora #2
        sta T5
:       lda #K_RET
        jsr INKEY
        beq @act
        lda #K_SPACE
        jsr INKEY
        bne :+
@act:   lda T5
        ora #4
        sta T5
:       lda KPREV               ; edges = now AND NOT before
        eor #$FF
        and T5
        tax
        lda T5
        sta KPREV
        txa
        rts

; A = internal key number -> Z=1 if it is down
INKEY:  eor #$FF
        tax
        ldy #$FF
        lda #$81
        jsr OSBYTE
        cpx #$FF
        rts

; vsync (Mode 4: CRTC R7 = 34, the pulse at line 272), then ~8 ms until the beam is past the flyers'
; rows (58-81: 40 + 82 lines of 64 us = 7.8 ms), so ANIM draws them while the beam is elsewhere
VSYNC:  lda #19
        jsr OSBYTE
        ldx #13                 ; 13 x 256 x 5 cycles at 2 MHz = 8.3 ms
        ldy #0
:       dey
        bne :-
        dex
        bne :-
        rts

.include "title_spr.s"

; ===================================================================== disc
; name A/X (":0.xxx" CR) -> FILEBLK, load at its own address (Y = 0: the packed file ends
; at PACKEND; the address in the catalogue is that) ; or, LOADRAW, to SPRBASE
LOADPACKED:
        sta FILEBLK
        stx FILEBLK+1
        lda #1
        bne LDO
LOADRAW:
        sta FILEBLK
        stx FILEBLK+1
        lda #<SPRBASE
        sta FILEBLK+2
        lda #>SPRBASE
        sta FILEBLK+3
        lda #0
LDO:    sta FILEBLK+6
        lda #$FF
        sta FILEBLK+4
        sta FILEBLK+5
        lda #$FF
        ldx #<FILEBLK
        ldy #>FILEBLK
        jsr OSFILE
        lda #$FF                ; the filing system paged its ROM
        sta CURBANK
        rts

; the packed file just loaded -> unpacked to X/Y (bank 7 for the clean copy, else main RAM)
UNPACKTO:
        stx DP
        sty DP+1
        sec
        lda #<(PACKEND-2)
        sbc PACKEND-2
        sta SRC
        lda #>(PACKEND-2)
        sbc PACKEND-1
        sta SRC+1
        lda #7
        jsr HAL_PAGE
        jmp LZSA2

HAL_PAGE:
        cmp CURBANK
        beq :+
        sta CURBANK
        sta ROMSEL_SH
        sta ROMSEL
:       rts

TMENUNAME:  .byte ":0.TMENU",13
THELP1NAME: .byte ":0.THELP1",13
THELP2NAME: .byte ":0.THELP2",13
TSPRNAME:   .byte ":0.TSPR",13

VDUINIT:
        .byte 22,4              ; MODE 4
        .byte 23,1,0,0,0,0,0,0,0,0      ; cursor off
        .byte 19,0,7,0,0,0      ; logical 0 = white (paper)
        .byte 19,1,0,0,0,0      ; logical 1 = black
VDUINIT_N = * - VDUINIT

.include "gfx.s"
.include "scores.s"
