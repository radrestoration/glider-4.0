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

.define LZSEG "CODE"            ; the decoder (core lzsa2.s) is part of this program: it must write bank 4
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
KI:     .res 1                  ; Controls: the action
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
        lda PREF_MAGIC          ; the preferences the game reads (platform.inc): the defaults the first time
        cmp #$A5
        beq @pref
        ldx #3
:       lda KEYDEF,x
        sta PREF_KEYS,x
        dex
        bpl :-
        inx
        stx PREF_SOUND
        stx PREF_OLDBRK+1       ; (no fault catcher: gover.s CHAIN)
        lda #$A5
        sta PREF_MAGIC
        jsr LOADPREFS           ; (the defaults are in: the saved ones over them, if the disc has them)
@pref:  lda #229                ; ESCAPE is an ordinary key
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

MENU_EXTRA = 1                  ; (title_loop.s: the items after "How to play" go to MENUEXTRA)
.include "title_loop.s"

; ---------------------------------------------------------------- chain to the game
; BOOTI (the game's start-up code) goes to &5610, below the screen; the game then runs
; and replaces this program (it loads over &0E00 - nothing returns)
STARTGAME:
        lda PREF_OLDBRK+1       ; gover.s CHAIN's fault catcher: the old BRK vector back (the game loads over it)
        beq :+
        sei
        sta BRKV+1
        lda PREF_OLDBRK
        sta BRKV
        lda #0
        sta PREF_OLDBRK+1
        cli
:       ldx #<CMD_BOOTI
        ldy #>CMD_BOOTI
        jsr OSCLI
        ldx #<CMD_GAME
        ldy #>CMD_GAME
        jsr OSCLI
        jmp STARTGAME           ; (not reached)
CMD_BOOTI: .byte "LOAD BOOTI 5610",13
CMD_GAME:  .byte "RUN GAME",13

; ===================================================================== screens
; the menu screen: the clean copy (bank 4) to the screen, the bar on the selected item
SHOWMENU:
        lda #4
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
        jsr DRAWSTATE
        lda MSEL
        jmp INVBAR

.include "title_bar.s"

; the menu screen into bank 4
LOADMENU:
        lda #<TMENUNAME
        ldx #>TMENUNAME
        ldy #0
        jsr LOADPACKED
        lda #4
        jsr HAL_PAGE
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

; ===================================================================== sound and controls (the Mac's
; preferences dialogs: sound on / off, customize keys)
KEYDEF: .byte $61, $42, $49, $62        ; Z X RETURN SPACE
STR_ON:  PSTR "on"
STR_OFF: PSTR "off"
STR_FX:  PSTR "fx"
STR_CTL: PSTR "Controls"
STR_PRESS: PSTR "press a key"
STR_HELP:  PSTR "ESC: stop"
STR_L0:  PSTR "Left"
STR_L1:  PSTR "Right"
STR_L2:  PSTR "Battery"
STR_L3:  PSTR "Band"
LBLLO:  .byte <STR_L0, <STR_L1, <STR_L2, <STR_L3
LBLHI:  .byte >STR_L0, >STR_L1, >STR_L2, >STR_L3
KROW0 = 64                      ; the first action's line, then every 24

; the preferences are the last 8 bytes of the SCORES file: keys (4), sound, 2 spare, $A5
SCPREF = SCBUF + SCLEN
LOADPREFS:
        jsr LOADSC
        lda SCPREF+7
        cmp #$A5
        bne @rts
        ldx #4
:       lda SCPREF,x
        sta PREF_KEYS,x
        dex
        bpl :-
@rts:   rts

SAVEPREFS:
        jsr LOADSC
        ldx #4
:       lda PREF_KEYS,x
        sta SCPREF,x
        dex
        bpl :-
        lda #$A5
        sta SCPREF+7
        jmp SAVESC

; the sound item's state ("on" / "off"), after the item's text
DRAWSTATE:
        lda #0
        sta TGTOFF
        sta INK
        lda #2
        sta SCALE
        jsr XMAXALL
        ldx #MENU_SX0*8
        lda MENU_TOPS+3
        clc
        adc #MENU_TOFF
        tay
        jsr PEN
        lda PREF_SOUND
        beq @on
        cmp #2
        beq @fx
        lda #<STR_OFF
        ldx #>STR_OFF
        jmp OPSTRA
@fx:    lda #<STR_FX
        ldx #>STR_FX
        jmp OPSTRA
@on:    lda #<STR_ON
        ldx #>STR_ON
        jmp OPSTRA

; A = menu item 3 / 4
MENUEXTRA:
        cmp #3
        bne CONTROLS
        ldx PREF_SOUND          ; Sound: on (effects and the room music) -> fx (effects only) -> off -> on
        lda SNDNEXT,x
        sta PREF_SOUND
        jmp SAVEPREFS
SNDNEXT: .byte 2, 0, 1

; Controls: the four keys one after the other (ESCAPE leaves the rest as they were)
CONTROLS:
        lda #0
        sta TGTOFF
        sta INK
        jsr FILL
        lda #2
        sta SCALE
        jsr XMAXALL
        ldx #104
        ldy #16
        jsr PEN
        lda #<STR_CTL
        ldx #>STR_CTL
        jsr OPSTRA
        lda #1
        sta SCALE
        ldx #130
        ldy #240
        jsr PEN
        lda #<STR_HELP
        ldx #>STR_HELP
        jsr OPSTRA
        ldx #3
@all:   stx KI
        jsr DRAWROW
        ldx KI
        dex
        bpl @all
        ldx #0
@one:   stx KI
        jsr CLRNAME
        lda #2
        sta SCALE
        jsr ROWPEN
        lda #<STR_PRESS
        ldx #>STR_PRESS
        jsr OPSTRA
        jsr WAITKEY
        bcs @done
        ldx KI
        sta PREF_KEYS,x
        jsr DRAWROW
        ldx KI
        inx
        cpx #4
        bne @one
@done:  jsr CLRNAME             ; (a key left as it was: its name back)
        ldx KI
        jsr DRAWROW
        jmp SAVEPREFS

; A = the line (top + 3) of action KI
ROWY:   lda #KROW0 + 3
        ldx KI
        beq :++
:       clc
        adc #24
        dex
        bne :-
:       rts

; the pen at the name's place (x 150) of action KI
ROWPEN: jsr ROWY
        tay
        ldx #150
        jmp PEN

; the action X's line: its label, its key's name
DRAWROW:
        stx KI
        jsr CLRNAME
        lda #0
        sta TGTOFF
        sta INK
        lda #2
        sta SCALE
        jsr XMAXALL
        jsr ROWPEN
        ldx KI                  ; the name: KEYNAMES + 6 * key
        lda PREF_KEYS,x
        sta PTR
        lda #0
        sta PTR+1
        asl PTR
        rol PTR+1
        lda PTR
        sta T0
        lda PTR+1
        sta T1
        asl PTR
        rol PTR+1
        clc
        lda PTR
        adc T0
        sta PTR
        lda PTR+1
        adc T1
        sta PTR+1
        clc
        lda PTR
        adc #<KEYNAMES
        pha
        lda PTR+1
        adc #>KEYNAMES
        tax
        pla
        jsr OPSTRA
        jsr ROWY                ; the label at x 40
        tay
        ldx #40
        jsr PEN
        ldx KI
        lda LBLLO,x
        pha
        lda LBLHI,x
        tax
        pla
        jmp OPSTRA

; white over the name of action KI (byte columns 17-39, 16 lines)
CLRNAME:
        jsr ROWY
        sta T0
        lda #16
        sta T1
@line:  lda T0
        lsr
        lsr
        lsr
        tax
        clc
        lda ROWLO,x
        adc #<(17*8)
        sta SCR
        lda ROWHI,x
        adc #>(17*8)
        sta SCR+1
        lda T0
        and #7
        tay
        ldx #23
:       lda #0
        sta (SCR),y
        tya
        clc
        adc #8
        tay
        dex
        bne :-
        inc T0
        dec T1
        bne @line
        rts

; wait for the keys to come up, then for a key: A = its internal number (C = 0) or C = 1 for ESCAPE
WAITKEY:
@up:    jsr VSYNC
        jsr SCANKEY
        cpx #$FF
        bne @up
@w:     jsr VSYNC
        lda #K_ESC
        jsr INKEY
        beq @esc
        jsr SCANKEY
        cpx #$FF
        beq @w
        txa
        clc
        rts
@esc:   sec
        rts

; X = the first key down from number $10 (SHIFT and CTRL are 0 and 1), $FF none
SCANKEY:
        ldx #$10
        ldy #0
        lda #$7A
        jmp OSBYTE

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
VSYNC2:                         ; (the BBC's drawing never runs into the next frame)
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

; the packed file just loaded -> unpacked to X/Y (bank 4 paged by the caller for the clean copy, else main RAM)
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
.include "lzsa2.s"
