; ===================================================================== C64 overlay: title, closing, game over
; File OVL, loaded at OVLBASE ($3200, the clean room's area: free whenever no room is being played) by
; HAL_TITLE / HAL_GAMEOVER (main.s), linked with the game so it uses the game's routines.  Jump table:
;   OVLBASE+0  the title: the Mac's idle picture with the menu (start / high scores / how to play) and a
;              glider and a paper plane flying across; returns when a game should start
;   OVLBASE+3  the game is over: ClosingAnimation (house completed), GameOver, SortHiScores, GetName,
;              WriteScores (the SCORES file, KERNAL SAVE), DrawHiScores - the BBC's gover.s - then the title
; The drawing, the game-over screens and the table are the BBC's code (platform/bbc: gfx.s, scores.s,
; gover.s, title_loop.s / title_bar.s / title_spr.s) with the C64's values (gfx.inc PLATFORM_C64):
;   the screen   bitmap A ($A000, screen RAM $8800 all black ink on white paper), 200 lines
;   the hidden   picture (GameOver's virgin, the closing / menu backdrop) CLEAN = $6200 = screen + VOFF pages
;   sprites      the title's TSPR / the closing's TCSPR at CSBUF ($5600), software-drawn as on the BBC
;   time         FRAMES, the raster IRQ: 60 Hz NTSC = the Mac's ticks
;   keys         RETURN / SPACE / joystick 2 fire; the menu also CRSR DOWN (SHIFT: up) and joystick up /
;                down; RUN/STOP as the BBC's ESCAPE; the name is typed through the KERNAL (SCNKEY / GETIN)
; Packed files (TMENU, THELP1-4, TCLOSE: tools/c64_ovl_assets.py) load at their own address, ending at
; $C800 like the game's, and are unpacked by the game's decoder.
; The whole overlay is a scope, so its names (LOOP, KEYS, PLOT ...) do not clash with the game's.

PLATFORM_C64 = 1
OVLBASE = $3200

.scope OVL
SCRHI   = $A0                   ; gfx.inc: the screen, its pages, lines
SCRPAGES = 32
SCRH    = 200
CLEAN   = $6200
VOFF    = >(CLEAN - $A000)      ; ($C2: added to a screen address's high byte, mod 256)
BLKROWS = 12                    ; DissBlocks: whole 16-line blocks in 200 lines (the last cell row comes
                                ;   with the final full copy)
HIROWH  = 9                     ; DrawHiScores: 20 rows of 9 lines
.macro FONTPAGE                 ; (no banks)
.endmacro
.macro TGTPAGE
.endmacro
TICKS   = FRAMES
CSBUF   = $5600                 ; TCSPR (closing) / TSPR (title, = SPRBASE)
SPRBASE = CSBUF
SCNKEY  = $FF9F
GETIN   = $FFE4
OPEN    = $FFC0
CLOSE   = $FFC3
SAVE    = $FFD8
NDX     = $C6                   ; KERNAL: characters in the keyboard buffer

.include "gfx.inc"
.include "title_data.inc"
.include "title_idle.inc"

.zeropage
SCR:    .res 2
VP:     .res 2

.segment "OVLJMP"
        jmp TITLE
        jmp GOVER64

.segment "OVLD"
.include "ovl_data.inc"         ; ROWLO / ROWHI, LETTERS
MENUTOPS
IDLETABLES

.segment "OVLB"
CURBANK: .res 1
MSEL:   .res 1                  ; title: selected menu item
KPREV:  .res 1                  ;   keys down last time
XL:     .res 2                  ;   the two sprites: x
XH:     .res 2
TSPRVARS
HPAGE:  .res 1                  ; help page
VSF:    .res 1                  ; FRAMES when VSYNC last returned
PKDEST: .res 1                  ; LOADPK: the page it unpacks to
LDNAME: .res 10                 ; a file name: length, then the name
IDLEOK: .res 1                  ; TIDLE / TPANEL are loaded (About's icons go where TIDLE does)
IDLEVARS

.segment "OVLC"
; ===================================================================== entries
TITLE:  jsr SNDOFF64
        jsr SCREENON
        ldx #N_TSPR             ; the flying sprites, the menu's backdrop (the clean copy)
        jsr LOADRAW
        ldx #N_TMENU
        jsr LOADPK
        lda #0
        sta MSEL
        sta KPREV
        sta WVALID              ; (wipe.s: the next room is a game's first - the fade)
        sta IDLEOK
        sta IDLEON
        jsr IDLERESET
        jsr SHOWMENU
        jsr SPRINIT
        jmp LOOP                ; (title_loop.s: returns through STARTGAME)

GOVER64:
        jsr SNDOFF64
        jsr SCREENON
        jsr GOVERRUN            ; gover.s: closing (ROOM = 0), GameOver, the scores
        jmp TITLE

; the room's sound window is gone (the overlay loads over the load buffer): no sound here
SNDOFF64:
        lda #$60                ; (rts: sound.s SNDV)
        sta SNDV
        lda #0
        sta $D418
        rts

; ===================================================================== menu (title_loop.s calls these)
MENU_EXTRA = 1                  ; (title_loop.s: item 3, About, goes to MENUEXTRA)
IDLE_TIPS = 1                   ; (title_loop.s: IDLE every pass; title_idle.s)
ABOUT_SETV = 90                 ; (title_idle.s) 90 ticks = 90 frames
.macro IDLE_PANELPAGE           ; (title_idle.s) the tips' files, loaded the first time the tips come up
        jsr IDLELOAD
.endmacro
.include "title_loop.s"
STARTGAME:
        lda #0                  ; (back to the game: HAL_TITLE)
        sta SPENA
        rts

SHOWMENU:                       ; the clean copy to the screen, the bar on the selected item
        jsr CLEANTOSCR
        lda MSEL
        jmp INVBAR

.include "title_bar.s"

HELP:   lda #0                  ; pages 1 .. HELP_N, RUN/STOP back to the menu
        sta SPENA
        sta HPAGE
@p:     clc
        lda HPAGE
        adc #N_THELP1
        tax
        lda #>$A000             ; straight onto the screen (the clean copy holds the menu's backdrop)
        jsr LOADPKTO
        jsr ANYKEY
        bcs @rts
        inc HPAGE
        lda HPAGE
        cmp #HELP_N
        bne @p
@rts:   rts

; ===================================================================== About (two pages: the C64 has 200 lines)
; page 1: the Mac's PICT 229, logo and text stacked; page 2: the icon grid with the slideshow (title_idle.s
; ABSHOW) and PICT 228.  RUN/STOP on page 1: back to the menu.
MENUEXTRA:
        lda #0
        sta SPENA
        ldx #N_TABOUT1
        lda #>$A000
        jsr LOADPKTO
        jsr ANYKEY
        bcs @back
        ldx #N_TABICN           ; the icons (over TIDLE's place), then the page
        lda #>ABOUT_ICONS
        jsr LOADPKTO
        ldx #N_TABOUT2
        lda #>$A000
        jsr LOADPKTO
        jsr ABSHOW
@back:  lda #0
        sta IDLEOK
        rts

; (ABSHOW) C=1: leave - RUN/STOP, or RETURN / SPACE / fire once all were up
ABKEY:  jsr KSTOP
        beq @yes
        jsr KRETSPC
        beq @dn
        lda #1
        sta LETUP
        clc
        rts
@dn:    lda LETUP
        cmp #1
        rts
@yes:   sec
        rts

; (title_idle.s) X = $FF: no key down and the joystick in port 2 at rest
IDLEKEY:
        lda #0                  ; all keyboard rows
        sta CIA1PRA
        lda CIA1PRB
        ldx #$FF
        stx CIA1PRA
        cmp #$FF
        bne @key
        lda CIA1PRA             ; joystick 2: bits 0-4 (0 = pressed)
        and #$1F
        cmp #$1F
        beq @rts
@key:   ldx #0
@rts:   rts

; the tips' pictures and words (TIDLE) and the picture under the panel (TPANEL), once
IDLELOAD:
        lda IDLEOK
        bne @rts
        ldx #N_TIDLE
        lda #>IDLEDATA
        jsr LOADPKTO
        ldx #N_TPANEL
        lda #>IDLE_PANEL
        jsr LOADPKTO
        lda #1
        sta IDLEOK
@rts:   rts
        .assert <IDLEDATA = 0 && <IDLE_PANEL = 0, error, "LOADPKTO unpacks to a page"

.include "title_idle.s"

SCORES: lda #0
        sta SPENA
        jsr LOADSC
        lda #$FF                ; no new entry to mark
        sta GO_RANK
        jsr DRAWHI
        jmp ANYKEY

; once a frame, as the beam passes raster line 130: just below the title's flyers (screen lines 52-73 =
; raster 103-124), so ANIM draws them while the beam is elsewhere (it has ~236 lines, 15,000 cycles)
; (D012 read first, then D011's bit 7 = raster bit 8: read the other way round, line 255 -> 256 between
; the two reads looked like line 0)
; the second wait of a title loop pass: if the drawing has run past line 130 of the next frame already
; (FRAMES moved on: the raster IRQ at line 252), that crossing counts - else a frame would be lost
VSYNC2: lda FRAMES
        cmp VSF
        beq VSYNC
        lda D012
        bit D011
        bmi :+
        cmp #130
        bcc VSYNC
:       rts
VSYNC:
@w1:    lda D012
        bit D011
        bmi @w1                 ; lines 256-262: not yet
        cmp #130
        bcs @w1                 ; past 130 already: the next frame's
@w2:    lda D012
        bit D011
        bmi @ok
        cmp #130
        bcc @w2
@ok:    lda FRAMES
        sta VSF
        rts

; the clean copy ($6200) -> the screen ($A000)
CLEANTOSCR:
        lda #<CLEAN
        sta SRC
        lda #>CLEAN
        sta SRC+1
        lda #<$A000
        sta DP
        lda #>$A000
        sta DP+1
        ldx #SCRPAGES
        ldy #0
:       lda (SRC),y
        sta (DP),y
        iny
        bne :-
        inc SRC+1
        inc DP+1
        dex
        bne :-
        rts

; ===================================================================== flyers: hardware sprites
; The BBC draws them in software (title_spr.s); here they are sprites, nothing to draw or time: 0-3 the
; paper plane (on top of the glider: lower numbers win, as the Mac's drawing order), 4-7 the glider, each
; black left / right, white left / right (TSPR, tools/c64_ovl_assets.py).  Positions as title_spr.s: +4 px
; a pass, round again from x -120 (glider) / -60 (plane) past 320.  Sprite x = screen x + 24 (a 24-px
; sprite further left is wholly off the screen: it is switched off), y = screen y + 50.
SLOTS   = $8C00                 ; bank 2: pointers $30-$37 (the game's slots A, free here)
SPRINIT:
        lda #<-48               ; glider
        sta XL
        lda #>-48
        sta XH
        lda #<-200              ; the plane starts later
        sta XL+1
        lda #>-200
        sta XH+1
        ldx #0                  ; TSPR (loaded at CSBUF) -> the slots
:       lda CSBUF,x
        sta SLOTS,x
        lda CSBUF+256,x
        sta SLOTS+256,x
        inx
        bne :-
        ldx #7
:       txa
        clc
        adc #<(SLOTS/64)
        sta SCREEN_A+$3F8,x
        lda FLYCOL,x
        sta SPCOL,x
        dex
        bpl :-
        lda #0
        sta D01B                ; in front, hires, not expanded
        sta D01C
        sta D017
        sta D01D
        jmp SPRPUT
FLYCOL: .byte 0, 0, 1, 1, 0, 0, 1, 1

; (title_loop.s) A = 0: both move and are placed; the loop's second half is not needed (ANBOTH)
ANIMN:  lda #1
        sta ANBOTH
        ldx #0
        jsr FLYMOVE
        ldx #1
        jsr FLYMOVE
        ; fall into SPRPUT

; the registers for both flyers
SPRPUT: lda #0
        sta T5                  ; enable bits
        sta T6                  ; x bit 8
        ldx #1                  ; the plane (sprites 0-3), then the glider (4-7)
        ldy #0
@f:     clc                     ; T1:T0 = x + 24 (the left sprites)
        lda XL,x
        adc #24
        sta T0
        lda XH,x
        adc #0
        sta T1
        lda #2                  ; left, right
        sta T2
@lr:    lda T1                  ; 0 .. 511: on
        bmi @off
        cmp #2
        bcs @off
        lsr
        lda T0
        sta VIC,y               ; black layer x
        sta VIC+4,y             ; white layer x (2 sprites on)
        bcc :+
        lda BITS2,y
        ora T6
        sta T6
:       lda BITS2,y
        ora T5
        sta T5
@off:   txa
        pha
        lda FLYY,x
        sta VIC+1,y
        sta VIC+5,y
        pla
        tax
        clc                     ; the right sprites: + 24
        lda T0
        adc #24
        sta T0
        bcc :+
        inc T1
:       iny
        iny
        dec T2
        bne @lr
        tya                     ; next flyer: sprites 4-7
        clc
        adc #4
        tay
        dex
        bpl @f
        lda T6
        sta D010
        lda T5
        sta SPENA
        rts
FLYY:   .byte SPR0_Y+50, SPR1_Y+50
BITS2:  .byte %00000101, 0, %00001010, 0, 0, 0, 0, 0, %01010000, 0, %10100000   ; (by register offset 2n:
                                                                                ;  sprite n and n + 2)

; +4 px; past 320 round again from the left (as title_spr.s SPRMOVE)
FLYMOVE:
        clc
        lda XL,x
        adc #4
        sta XL,x
        lda XH,x
        adc #0
        sta XH,x
        bmi @rts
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
        cpx #0
        bne @rts
        lda #<-120
        sta XL,x
        lda #>-120
        sta XH,x
@rts:   rts

; ===================================================================== keys
; A = key edges since the last call: bit 0 up, 1 down, 2 RETURN / SPACE / fire
KEYS:   lda #0
        sta T5
        lda #$FF                ; joystick 2: up bit 0, down bit 1, fire bit 4 (0 = pressed)
        sta CIA1PRA
        lda CIA1PRA
        sta T6
        and #1
        bne :+
        lda #1
        sta T5
:       lda T6
        and #2
        bne :+
        lda T5
        ora #2
        sta T5
:       lda #%11111110          ; row 0 col 7: CRSR DOWN (with a SHIFT: up)
        sta CIA1PRA
        lda CIA1PRB
        and #%10000000
        bne @ns
        lda #%11111101          ; row 1 col 7: left SHIFT
        sta CIA1PRA
        lda CIA1PRB
        and #%10000000
        beq @up
        lda #%10111111          ; row 6 col 4: right SHIFT
        sta CIA1PRA
        lda CIA1PRB
        and #%00010000
        beq @up
        lda T5
        ora #2
        bne @set
@up:    lda T5
        ora #1
@set:   sta T5
@ns:    jsr KRETSPC
        bne :+
        lda T5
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

; Z=1 if RETURN, SPACE or joystick 2 fire is down
KRETSPC:
        lda #%11111110          ; row 0 col 1: RETURN
        sta CIA1PRA
        lda CIA1PRB
        and #%00000010
        beq @ret
        lda #%01111111          ; row 7 col 4: SPACE
        sta CIA1PRA
        lda CIA1PRB
        and #%00010000
        beq @ret
        lda #$FF
        sta CIA1PRA
        lda CIA1PRA
        and #%00010000          ; fire
@ret:   ldx #$FF
        stx CIA1PRA
        cmp #0
        rts

; Z=1 if RUN/STOP is down
KSTOP:  lda #%01111111          ; row 7 col 7
        sta CIA1PRA
        lda CIA1PRB
        ldx #$FF
        stx CIA1PRA
        and #%10000000
        rts

; wait until all keys are up, then RETURN / SPACE / fire (C=0) or RUN/STOP (C=1)
ANYKEY: lda #0
        sta LETUP
@w:     jsr VSYNC
        jsr KSTOP
        beq @esc
        jsr KRETSPC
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

; the name: KERNAL keyboard (SCNKEY once a frame, GETIN) -> ASCII in A: RETURN 13, DEL 127, letters
; lower case (SHIFT: capitals), anything else 0
KFLUSH: lda #0
        sta NDX
        rts
KGETCH: jsr VSYNC
        jsr SCNKEY
        jsr GETIN
        beq KGETCH
        cmp #13
        beq @r
        cmp #$14                ; DEL
        bne :+
        lda #127
@r:     rts
:       cmp #$41
        bcc @asis
        cmp #$5B
        bcs :+
        ora #$20                ; a - z
        rts
:       cmp #$C1
        bcc @no
        cmp #$DB
        bcs @no
        and #$7F                ; A - Z
        rts
@asis:  cmp #$20
        bcs @r
@no:    lda #0
        rts

; ===================================================================== screen, disc
; show bitmap A (bank 2, screen RAM $8800 black ink on white paper), the game's sprites off, the raster
; IRQ on (FRAMES), no flip pending
SCREENON:
        sei
        lda #0
        sta SPENA
        sta NEWSPR
        sta PENDFLIP
        sta SHOWN
        lda CIA2PRA
        and #$FC
        ora DDBANK
        sta CIA2PRA
        lda D018V
        sta D018
        lda #1
        sta D019
        sta D01A
        cli
        ldx #0
        lda #$01
:       sta SCREEN_A,x
        sta SCREEN_A+$100,x
        sta SCREEN_A+$200,x
        sta SCREEN_A+$2E8,x
        inx
        bne :-
        lda #$3B                ; bitmap, display on
        sta D011
        rts

; X = file (N_*): the packed file, loaded at its own address (ending at PACKEND), unpacked to CLEAN -
; or, LOADPKTO, to page A (the screen: the packed file ends above it, at $C800)
LOADPK: lda #>CLEAN
LOADPKTO:
        sta PKDEST
        jsr SETNAME
        lda #1
        jsr KLD
        sec                     ; the block starts at (end - 2) - its length
        lda #<(PACKEND-2)
        sbc PACKEND-2
        sta SRC
        lda #>(PACKEND-2)
        sbc PACKEND-1
        sta SRC+1
        lda #0
        sta DP
        lda PKDEST
        sta DP+1
        lda #$34                ; (the decoder runs with all RAM, as the game's room loads)
        sta $01
        jsr LZSA2
        lda #$36
        sta $01
        rts

; X = file: raw, to CSBUF
LOADRAW:
        jsr SETNAME
        lda #<CSBUF
        sta SRCP
        lda #>CSBUF
        sta SRCP+1
        lda #0
        ; fall into KLD

; A = secondary address (0: to SRCP, 1: the file's own address): KERNAL LOAD of LDNAME with the raster
; IRQ off (as the game's loads); C=1 if it failed
KLD:    pha
        lda #0
        sta D01A
        ldx #<(LDNAME+1)
        ldy #>(LDNAME+1)
        lda LDNAME
        jsr SETNAM
        lda #1
        jsr DEVICE
        pla
        tay
        jsr SETLFS
        lda #0
        ldx SRCP
        ldy SRCP+1
        jsr LOAD
        php
        lda #1
        sta D019
        sta D01A
        plp
        rts

; A = logical file; X = the disc drive (the last one used, 8 if none)
DEVICE: ldx FA
        cpx #8
        bcs :+
        ldx #8
:       rts

; X = file -> LDNAME
SETNAME:
        lda NAMEOFF,x
        tax
        ldy #0
:       lda NAMES,x
        sta LDNAME,y
        inx
        iny
        cpy #10
        bne :-
        rts

; closing animation (gover.s CLOSING): TCSPR -> CSBUF, TCLOSE -> the clean copy
LOADCLOSE:
        ldx #N_TCSPR
        jsr LOADRAW
        ldx #N_TCLOSE
        jmp LOADPK

; scores.s: SCORES -> SCBUF (C=1: no file)
SCLOADP:
        ldx #N_SCORES
        jsr SETNAME
        lda #<SCBUF
        sta SRCP
        lda #>SCBUF
        sta SRCP+1
        lda #0
        jmp KLD

; scores.s: SCBUF -> SCORES (scratch the old one first: the 1541's save-with-replace is unreliable).
; Errors (write protected, no disc) are not reported: the table is still shown.
SCSAVEP:
        lda #0
        sta D01A
        ldx #N_SCRATCH          ; OPEN 15,dev,15,"S0:SCORES": CLOSE 15
        jsr SETNAME
        ldx #<(LDNAME+1)
        ldy #>(LDNAME+1)
        lda LDNAME
        jsr SETNAM
        lda #15
        jsr DEVICE
        ldy #15
        jsr SETLFS
        jsr OPEN
        lda #15
        jsr CLOSE
        ldx #N_SCORES
        jsr SETNAME
        ldx #<(LDNAME+1)
        ldy #>(LDNAME+1)
        lda LDNAME
        jsr SETNAM
        lda #1
        jsr DEVICE
        ldy #0
        jsr SETLFS
        lda #<SCBUF
        sta SRC
        lda #>SCBUF
        sta SRC+1
        lda #SRC                ; (zero page pointer to the start)
        ldx #<(SCBUF+SCLEN)
        ldy #>(SCBUF+SCLEN)
        jsr SAVE
        lda #1
        sta D019
        sta D01A
        rts

N_TSPR = 0
N_TMENU = 1
N_THELP1 = 2                    ; .. + HELP_N - 1
N_TCLOSE = 6
N_TCSPR = 7
N_SCORES = 8
N_SCRATCH = 9
N_TABOUT1 = 10
N_TABOUT2 = 11
N_TABICN = 12
N_TIDLE = 13
N_TPANEL = 14
.assert N_THELP1 + HELP_N = N_TCLOSE, error, "help page names"
NAMEOFF: .repeat 15, I
        .byte I * 10
        .endrepeat
NAMES:
        .byte 4, "TSPR     "
        .byte 5, "TMENU    "
        .byte 6, "THELP1   "
        .byte 6, "THELP2   "
        .byte 6, "THELP3   "
        .byte 6, "THELP4   "
        .byte 6, "TCLOSE   "
        .byte 5, "TCSPR    "
        .byte 6, "SCORES   "
        .byte 9, "S0:SCORES"
        .byte 7, "TABOUT1  "
        .byte 7, "TABOUT2  "
        .byte 6, "TABICN   "
        .byte 5, "TIDLE    "
        .byte 6, "TPANEL   "

; ===================================================================== game over: the BBC's
.include "gover.s"              ; (segments GOVER / GOVERB; it includes gfx.s and scores.s)

.endscope
