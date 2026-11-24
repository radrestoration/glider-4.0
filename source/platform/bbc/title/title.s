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

; ===================================================================== menu loop
LOOP:   jsr VSYNC
        jsr VSYNC
        jsr ANIM
        jsr KEYS                ; A = key edges
        tax
        and #1                  ; up
        beq @dn
        lda MSEL
        jsr INVBAR
        lda MSEL
        bne :+
        lda #MENU_N
:       sec
        sbc #1
        sta MSEL
        jsr INVBAR
        jmp LOOP
@dn:    txa
        and #2
        beq @ok
        lda MSEL
        jsr INVBAR
        ldx MSEL
        inx
        cpx #MENU_N
        bcc :+
        ldx #0
:       stx MSEL
        txa
        jsr INVBAR
        jmp LOOP
@ok:    txa
        and #4
        beq LOOP
        lda MSEL
        beq STARTGAME
        cmp #1
        beq @hi
        jsr HELP
        jmp @back
@hi:    jsr SCORES
@back:  jsr SHOWMENU
        jsr SPRINIT
        jmp LOOP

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

; A = item: invert its highlight bar (MENU_BX0..MENU_BX1 byte columns, MENU_H lines)
INVBAR: tax
        lda MENU_TOPS,x
        sta T0
        lda #MENU_H
        sta T1
@line:  lda T0
        lsr
        lsr
        lsr
        tax
        clc
        lda ROWLO,x
        adc #<(MENU_BX0*8)
        sta SCR
        lda ROWHI,x
        adc #>(MENU_BX0*8)
        sta SCR+1
        lda T0
        and #7
        tay
        ldx #MENU_BX1-MENU_BX0+1
:       lda (SCR),y
        eor #$FF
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

VSYNC:  lda #19
        jmp OSBYTE

; ===================================================================== flying sprites
; the Mac's DoIdle: a glider (+4 px a frame) and a paper plane cross the room
SPRINIT:
        lda #<-48               ; glider
        sta XL
        lda #>-48
        sta XH
        lda #<-200              ; the plane starts later
        sta XL+1
        lda #>-200
        sta XH+1
        rts

ANIM:   lda #7
        jsr HAL_PAGE
        lda #0
        sta SPR_N
:       jsr SPRSET              ; erase (copy the clean room back), move, draw
        jsr SPRERASE
        inc SPR_N
        lda SPR_N
        cmp #2
        bne :-
        lda #0
        sta SPR_N
:       jsr SPRMOVE
        jsr SPRSET
        jsr SPRDRAW
        inc SPR_N
        lda SPR_N
        cmp #2
        bne :-
        rts

; SPR_N -> SPX, SPR_WB, SPR_H, SPR_Y, SPP (frame for SPX & 4)
SPRSET: ldx SPR_N
        lda XL,x
        sta SPX
        lda XH,x
        sta SPX+1
        lda SPR_N
        bne @p
        lda #SPR0_WB
        sta SPR_WB
        lda #SPR0_H
        sta SPR_H
        lda #SPR0_Y
        sta SPR_Y
        lda #<(SPRBASE+SPR0_OFF)
        sta SPP
        lda #>(SPRBASE+SPR0_OFF)
        sta SPP+1
        jmp @fr
@p:     lda #SPR1_WB
        sta SPR_WB
        lda #SPR1_H
        sta SPR_H
        lda #SPR1_Y
        sta SPR_Y
        lda #<(SPRBASE+SPR1_OFF)
        sta SPP
        lda #>(SPRBASE+SPR1_OFF)
        sta SPP+1
@fr:    lda SPX                 ; x & 4: the second frame (keep + data of both frames follow)
        and #4
        beq @c
        lda SPR_WB              ; + 2 * WB * H
        sta T0
        lda #0
        sta T1
        ldx SPR_H
        lda #0
:       clc
        adc T0
        bcc :+
        inc T1
:       dex
        bne :--
        asl                     ; * 2
        rol T1
        clc
        adc SPP
        sta SPP
        lda T1
        adc SPP+1
        sta SPP+1
@c:     lda SPX                 ; first byte column = x >> 3 (arithmetic)
        sta T0
        lda SPX+1
        sta T1
        ldx #3
:       lda T1
        cmp #$80
        ror T1
        ror T0
        dex
        bne :-
        lda T0
        sta SPR_C
        rts

; +4 pixels; past the right edge: back to the left, a while off screen
SPRMOVE:
        ldx SPR_N
        clc
        lda XL,x
        adc #4
        sta XL,x
        lda XH,x
        adc #0
        sta XH,x
        bmi @rts                ; still left of the screen (signed)
        cmp #>320
        bcc @rts
        bne @wrap
        lda XL,x
        cmp #<320
        bcc @rts
@wrap:  lda #<-60
        sta XL,x
        lda #>-60
        sta XH,x
        lda SPR_N               ; (a different gap each time round)
        bne @rts
        lda #<-120
        sta XL,x
        lda #>-120
        sta XH,x
@rts:   rts

; one row of the sprite on screen: SCR = address of byte column SPR_C on row SPR_Y + SPR_R
; (16 bit: may be left of the screen; only 0..39 are touched)
SPRROW: clc
        lda SPR_Y
        adc SPR_R
        tay
        lsr
        lsr
        lsr
        tax                     ; cell row
        tya
        and #7
        sta T2                  ; line in the cell
        clc
        lda ROWLO,x
        adc T2
        sta SCR
        lda ROWHI,x
        adc #0
        sta SCR+1
        lda SPR_C               ; + column * 8 (signed)
        sta T0
        lda #0
        bit T0
        bpl :+
        lda #$FF
:       sta T1
        asl T0
        rol T1
        asl T0
        rol T1
        asl T0
        rol T1
        clc
        lda SCR
        adc T0
        sta SCR
        lda SCR+1
        adc T1
        sta SCR+1
        rts

; erase: the clean room (bank 7) back over the sprite's rectangle
SPRERASE:
        lda #0
        sta SPR_R
@row:   jsr SPRROW
        lda SPR_C
        sta T5                  ; column
        ldx #0
@col:   lda T5
        bmi @skip
        cmp #40
        bcs @skip
        lda SCR                 ; the clean copy is the screen + &2800
        sta VP
        lda SCR+1
        clc
        adc #$28
        sta VP+1
        ldy #0
        lda (VP),y
        sta (SCR),y
@skip:  clc
        lda SCR
        adc #8
        sta SCR
        bcc :+
        inc SCR+1
:       inc T5
        inx
        cpx SPR_WB
        bne @col
        inc SPR_R
        lda SPR_R
        cmp SPR_H
        bne @row
        rts

; draw: screen = (screen AND keep) OR data
SPRDRAW:
        lda #0
        sta SPR_R
@row:   jsr SPRROW
        ldy SPR_R               ; keep row y: SPP + y * WB; data row: that + WB * H
        lda #0
        sta PTR
        sta PTR+1
        ldx SPR_R
        beq @got
:       clc
        lda PTR
        adc SPR_WB
        sta PTR
        bcc :+
        inc PTR+1
:       dex
        bne :--
@got:   clc
        lda PTR
        adc SPP
        sta PTR
        lda PTR+1
        adc SPP+1
        sta PTR+1               ; PTR = keep row
        ldx SPR_H               ; P2 = data row = PTR + WB * H
        lda PTR
        sta P2
        lda PTR+1
        sta P2+1
:       clc
        lda P2
        adc SPR_WB
        sta P2
        bcc :+
        inc P2+1
:       dex
        bne :--
        lda SPR_C
        sta T5
        ldx #0                  ; byte index in the row
@col:   lda T5
        bmi @skip
        cmp #40
        bcs @skip
        txa
        tay
        lda (PTR),y             ; keep
        ldy #0
        and (SCR),y
        sta T6
        txa
        tay
        lda (P2),y              ; data
        ora T6
        ldy #0
        sta (SCR),y
@skip:  clc
        lda SCR
        adc #8
        sta SCR
        bcc :+
        inc SCR+1
:       inc T5
        inx
        cpx SPR_WB
        bne @col
        inc SPR_R
        lda SPR_R
        cmp SPR_H
        beq @done
        jmp @row
@done:  rts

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
