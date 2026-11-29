; Glider 4.0 -> BBC Master (platform layer + main program).  The game rules and the room
; build are the shared core (source/core, see core.inc for the HAL contract).
;
; Mode 4 (320x256, 1 bpp) at 1:1 with the Mac art; the camera follows the glider inside
; the 512x342 room.  Double buffered (main + shadow screen at &5800, flipped in the vsync
; event), hardware scroll in 8 px / 8 line steps; see NOTES.md for the measured
; design.  The top two character rows of the window are a fixed status strip, kept in
; place in software: sprites are clipped below it and it is redrawn when the camera moves.
;
; Game logic follows G-PlayActive.p (Coordinate, SearchRects, Collision, GetInput holdKey,
; MoveGlider, DoSpecial) and G-PlaySetUp.p (AdvanceARoom, RetreatARoom, UpAFlight,
; DownAFlight, Transport, OffAMortal, ResetGlider).  Milestone 1 implements the effects
; crash, lift, drop, move (exits / ducts), fans (turning) and stairs.  The Mac runs this
; loop at 30 fps (2 ticks), this port at 25 fps with the same per-frame steps.
;
; Room build (BUILDROOM): the room's group file (two rooms per file) is loaded with OSFILE
; into main RAM at &3000 while the shadow screen is displayed; the background (PackBits
; rows) is *SRLOADed into bank 7 only when it differs from the last one, unpacked row by
; row and scattered into the clean room copy (column-major, 344 lines per byte column,
; columns 0-39 in bank 4, 40-63 in bank 5), then the room's overlay (everything
; DrawAllObjects draws, prepared by tools/make_game.py) and its collectibles are applied.
;
; Memory: variables &0400-&07FF, code &0E00-&2FFF; group file &3000-&57FF (main RAM,
; below both screens); banks 4/5 clean room, bank 5 also strip image, font, far code and
; the cycle picture cache (with bank 4 &B5C2-&BFFF); bank 6 sprites; bank 7 background.
; Assembled as one unit: this file .includes the core and the other platform files.
;
; Keys: Z left  X right  (Mac: , and .)   T timing bar   R next room (test)
        .setcpu "6502"          ; NMOS opcodes only: the headless test runs this in sim6502

.include "core.inc"
.include "platform.inc"
.include "core_data.inc"
.include "bbc_data.inc"
.import __BSS_RUN__, __BSS_SIZE__
.include "vars.s"               ; core variables first: zero page must be known before use

.zeropage
HASWIN: .res 1                  ; the room has a window (the lightning, far7.s)
SNDNEW: .res 1                  ; sound.s: the sound asked for (SOUND), 0 none
SNDCUR: .res 1                  ;   the sound playing, 0 none
SNDPTR: .res 2                  ;   its script
SNDHOLD: .res 1                 ;   frames to go before the next token
SNDNR:  .res 1                  ;   noise rate set ($FF none)
SNDT:   .res 1                  ;   the token
SNDHI:  .res 1
SCR:    .res 2                  ; screen cell address
VP:     .res 2                  ; clean room pointer
COLB:   .res 2
FPTR:   .res 2                  ; FARJSR
FTGT:   .res 2
; renderer
CURBANK: .res 1
BACK:   .res 1                  ; buffer being drawn
SX:     .res 2
SY:     .res 2
SIMG:   .res 1
SBX:    .res 1
SY0:    .res 2
SIDX:   .res 1
T3:     .res 1
CL_SKIP: .res 1
CL_START: .res 1
CL_N:   .res 1
CC_N:   .res 1
LEND:   .res 1
RBASE:  .res 1
XS:     .res 1
TMP:    .res 1

.bss
TICKS:  .res 1
LASTFLIP: .res 1
TARGET: .res 1
PENDING: .res 1
PEND_HI: .res 1
PEND_LO: .res 1
PEND_D: .res 1
OLDEVNT: .res 2
SHOWN:  .res 1                  ; buffer queued/displayed
BVALID: .res 2
BCX:    .res 2
BCY:    .res 2
SVER:   .res 2                  ; status strip version drawn into each buffer
SDIRTY: .res 1
CACHEDBG: .res 1
CACHEDGRP: .res 1
FA_A:   .res 1                  ; FARJSR
FA_P:   .res 1
FA_Y:   .res 1
REFPEND: .res 1                 ; HAL_REFRESH: bit per buffer still to copy
REF_BX: .res 1
REF_W:  .res 1
REF_Y:  .res 2
REF_H:  .res 1
FX_SH:  .res 1                  ; HAL_PUTCH
FX_HI:  .res 1
FX_LO:  .res 1
FX_COL: .res 1
RASTER: .res 1
KEYPREV: .res 1
; drawing
PATR:   .res 8
NPATR:  .res 8
DESC:   .res 18                 ; up to 9 byte columns (the dart: 64 px)
CLIPX:  .res 1                  ; DRAWSPR: only byte columns CLXL .. CLXR (the mirror)
CLXL:   .res 1
CLXR:   .res 1
CLIPON: .res 1                  ; DRAWSPR: clip to lines CLT .. CLB-1 (the toast, the mirror)
CLT:    .res 2
CLB:    .res 2
CUT:    .res 1
SHFULL: .res 1
CYD:    .res 1
BURNW:  .res 1                  ; BURNBUF image width
BANDSH: .res 1                  ; shift BANDBUF is built for ($FF: none)
FLTBUILT: .res 1                ; FLTVER that FLTBUF holds
FLTBM:  .res 50                 ; FLOATMAKE: the digits, 10 lines x 5 bytes
FLPX:   .res 1
FLC:    .res 1
FLR:    .res 1
FLM:    .res 1
; erase lists, EL_MAX entries per buffer (cycle objects, shadow, glider, enemies, band,
; floating score).  The most any room of the shipped houses draws is 18 (Hands-off House
; room 30: 14 hazards); ADDERASE drops entries past EL_MAX, nothing worse
EL_MAX  = 20
EL_N:   .res 2
.segment "BSS2"                 ; after the program (link.cfg)
EL_BX:  .res 2*EL_MAX
EL_YL:  .res 2*EL_MAX
.bss                            ; (the other two in the language workspace: main RAM is full)
EL_YH:  .res 2*EL_MAX
EL_IMG: .res 2*EL_MAX
FILEBLK: .res 18
NAMEBUF: .res 8                 ; ":d.Gknn" CR
ROOMON: .res 1                  ; a room is on the screen (bbcmark.s FADEOUT / FADEIN)
BGBLKS: .res 1                  ; BGSWITCH: blocks to go before the background's second half
SNDBASSN: .res 1                ; sound.s SNDBASS: updates since the last duh-dum
PLAYERNAME: .res 25             ; playerName for the high scores (length, 24 characters)

.code
; ===================================================================== start-up
ENTRY:  jmp START                ; *RUN GLIDER: start-up code is in BOOTI (INIT, &5610)


; ===================================================================== main loop
BEGIN:  jsr NEWGAME
LOOP:
:       lda PENDING             ; previous frame not shown yet: its buffer is still busy
        bne :-
        clc
        lda LASTFLIP
        adc #2
        sta TARGET
.ifdef DEBUG
        lda #$FF                ; user VIA T2 as a stopwatch (raster bar only)
        sta UV_T2L
        sta UV_T2H
        jsr RASTER_ON
.endif
        jsr STEP
.ifdef DEBUG
        jsr RASTER_OFF
.endif
        jsr QUEUEFLIP
        lda ROOMON
        bne LOOP
        FARCALL FADEIN          ; (bbcmark.s) the first frame of a new room is shown: the ink comes back
        jmp LOOP

; ===================================================================== far calls
; FARCALL target = jsr FARJSR + .word target: page bank 5, jsr target, page back the
; bank that was in before.  A, X, Y and the flags pass through to the target and back.
FARJSR: sta FA_A
        php
        pla
        sta FA_P
        sty FA_Y
        pla                     ; FPTR = the jsr's last byte; the target follows it
        sta FPTR
        pla
        sta FPTR+1
        ldy #1
        lda (FPTR),y
        sta FTGT
        iny
        lda (FPTR),y
        sta FTGT+1
        clc                     ; return to after the .word
        lda FPTR
        adc #2
        tay
        lda FPTR+1
        adc #0
        pha
        tya
        pha
        lda CURBANK             ; the bank to page back
        pha
        lda #>(FARRET-1)
        pha
        lda #<(FARRET-1)
        pha
        lda FTGT+1              ; the code of bank 7 is below &A400, bank 5's from there on
        cmp #$A4
        lda #7
        bcc :+
        lda #FARBANK
:       jsr HAL_PAGE
        ldy FA_Y
        lda FA_P
        pha
        lda FA_A
        plp
        jmp (FTGT)
FARRET: sta FA_A
        php
        pla
        sta FA_P
        pla
        cmp #$FF                ; $FF: no bank of ours was paged - leave bank 5 in
        beq :+
        jsr HAL_PAGE            ; (keeps X, Y)
:       lda FA_P
        pha
        lda FA_A
        plp
        rts

QUEUEFLIP:
        ldx CAMY
        clc
        lda ST40LO,x
        adc CAMX
        sta PEND_LO
        lda ST40HI,x
        adc #0
        sta PEND_HI
        lda BACK
        sta PEND_D
        sta SHOWN
        lda #1
        sta PENDING
        rts

; CRTC start address (8-byte units) of window row CAMY: &5800/8 + row*40
ST40LO: .repeat 12, I
        .byte <($0B00 + I*40)
        .endrepeat
ST40HI: .repeat 12, I
        .byte >($0B00 + I*40)
        .endrepeat

; one update (callable from the simulator)
STEP:
        jsr KEYS
        lda PAUSED              ; paused: nothing moves, the screen is drawn as it is
        bne :+
        jsr LOGIC
        jsr CAMERA
:
        lda SHOWN
        eor #1
        sta BACK
        jmp RENDER

; ===================================================================== vsync event
EVT:    php
        cmp #4
        bne @chain
        pha
        inc TICKS
        lda PENDING
        beq @done
        lda TICKS
        sec
        sbc TARGET
        bmi @done
        jsr FLIPNOW
@done:  lda SNDNEW              ; sound.s: a frame of the sound, from bank 5 (the bank paged
        ora SNDCUR              ;   before comes back)
        beq @nosnd
        lda ROMSEL_SH
        pha
        lda #FARBANK
        sta ROMSEL_SH
        sta ROMSEL
        jsr SNDTICK             ; (keeps X and Y)
        pla
        sta ROMSEL_SH
        sta ROMSEL
@nosnd: pla
        plp
        rts
@chain: plp
        jmp (OLDEVNT)

; apply the queued flip (also called by the simulator in place of a vsync)
FLIPNOW:
        lda #12
        sta CRTC_A
        lda PEND_HI
        sta CRTC_D
        lda #13
        sta CRTC_A
        lda PEND_LO
        sta CRTC_D
        lda ACCCON
        and #$FE
        ora PEND_D
        sta ACCCON
        lda TICKS
        sta LASTFLIP
        lda #0
        sta PENDING
        rts


HAL_PAGE:
        cmp CURBANK
        beq :+
        sta CURBANK
        sta ROMSEL_SH
        sta ROMSEL
:       rts

; ===================================================================== keyboard
; internal key numbers (b-em src/keydef-allegro.c): Z $61 X $42 T $23 R $33 RETURN $49
; SPACE $62
INKEY:  eor #$FF
        tax
        ldy #$FF
        lda #$81
        jsr OSBYTE
        cpx #$FF                ; Z = pressed
        rts

; sets KEYS_NOW (core) for Z / X; T and R are edge-triggered
KEYS:   lda #0
        sta T5                  ; bit0 P (pause), bit1 Q (edge-detected)
        lda #$37
        jsr INKEY
        bne :+
        lda #1
        sta T5
:       lda #$10
        jsr INKEY
        bne :+
        lda T5
        ora #2
        sta T5
:       lda KEYPREV
        eor #$FF
        and T5
        sta T6
        lda T5
        sta KEYPREV
        lda T6
        lsr
        bcc :+
        lda PAUSED              ; P: pause / go on (the strip says which)
        eor #1
        sta PAUSED
        FARCALL MAKESTRIP
:       lda T6
        and #2
        beq :+
        lda PAUSED              ; Q while paused: end the game (to the title on the BBC)
        beq :+
        jmp GAMEEND
:       lda #0                  ; the four control keys (PREF_KEYS: left, right, energy, band; the title's
        sta KEYS_NOW            ;   key screen changes them)
        ldx #3
@k:     stx T3
        lda PREF_KEYS,x
        jsr INKEY
        bne :+
        ldx T3
        lda KEYS_NOW
        ora KEYMASK,x
        sta KEYS_NOW
:       ldx T3
        dex
        bpl @k
        rts
KEYMASK: .byte K_LEFT, K_RIGHT, K_ENERGY, K_BAND

; ===================================================================== timing display
; (DEBUG builds only: the paper turns cyan while the game computes a frame)
.ifdef DEBUG
RASTER_ON:
        lda #$01                ; logical colour 0 (palette entries 0-7) -> cyan (6 EOR 7)
        bne SETPAPER
RASTER_OFF:
        lda #$00                ; -> white (7 EOR 7)
SETPAPER:
        ldx #0
:       sta ULAPAL
        clc
        adc #$10
        inx
        cpx #8
        bne :-
        rts
.endif


.include "io.s"
.include "gover.s"
.include "render.s"
; ---- shared core
.include "rooms.s"
.include "logic.s"
.include "camera.s"
.include "glider.s"
.include "pickups.s"
.include "cycles.s"
.include "anim.s"
.include "marks.s"
.include "bbcmark.s"
.include "sound.s"
.include "far7.s"
.define LZSEG "DEC"            ; (bank 7, file DEC7)
.include "lzsa2.s"
.undefine LZSEG


; ===================================================================== start-up (BOOTI)
; Run once, from &5610 (link.cfg INIT, file BOOTI, *LOADed by !BOOT): the first room
; file loads over it.  Above BURN (&3000-&5607 here, bbc_assets.py), below the screen.
.segment "INIT"
START:
        lda #0                  ; clear zero page &00-&8F and all variables
        tax
:       sta $00,x
        inx
        cpx #$90
        bne :-
        lda #<__BSS_RUN__
        sta PTR
        lda #>__BSS_RUN__
        sta PTR+1
        ldx #>__BSS_SIZE__
        ldy #0
        tya
@z:     sta (PTR),y
        iny
        bne @z
        inc PTR+1
        dex
        bpl @z
        ldx #0
:       lda VDUINIT,x
        jsr OSWRCH
        inx
        cpx #VDUINIT_N
        bne :-
        lda #229                ; ESCAPE is an ordinary key
        ldx #1
        ldy #0
        jsr OSBYTE
        lda #$20                ; user VIA: T2 interrupt off, one-shot
        sta UV_IER
        lda UV_ACR
        and #$DF
        sta UV_ACR
        lda #$FF                ; (FARCALL pages the bank back: none of ours)
        sta CURBANK
        FARCALL CLRSHADOW       ; (far7.s, bank 7)
        lda PREF_MAGIC          ; the title's preferences, or the defaults
        cmp #$A5
        beq @pref
        ldx #3
:       lda KEYDEF,x
        sta PREF_KEYS,x
        dex
        bpl :-
        inx
        stx PREF_SOUND
@pref:  sei
        lda EVNTV
        sta OLDEVNT
        lda EVNTV+1
        sta OLDEVNT+1
        lda #<EVT
        sta EVNTV
        lda #>EVT
        sta EVNTV+1
        cli
        lda #14                 ; enable event 4 (vsync)
        ldx #4
        jsr OSBYTE
        lda #$FF
        sta CACHEDBG
        sta CURBANK
        sta CACHEDGRP
        lda #0                  ; zero guards before room columns 0 and 40 (core.inc)
        ldx #4
        jsr GUARD
        ldx #5
        jsr GUARD
        jsr LOADBURN
        jsr LOADSND
        jsr BANDINIT
        jmp BEGIN               ; (the first room build loads over this code)

; BURN (tools/bbc_assets.py) -> main RAM &3000 (the load buffer, empty yet) -> shadow
; RAM &3000-&57FF, a page at a time through bank 4 &B600 (sideways RAM is the same
; whichever of main / shadow ACCCON X selects; the room cache is not filled yet)
LOADBURN:
        lda #<BURNNAME
        sta FILEBLK
        lda #>BURNNAME
        sta FILEBLK+1
        lda #<BURNHDR
        sta FILEBLK+2
        lda #>BURNHDR
        sta FILEBLK+3
        lda #$FF
        sta FILEBLK+4
        sta FILEBLK+5
        lda #0
        sta FILEBLK+6
        lda #$FF
        ldx #<FILEBLK
        ldy #>FILEBLK
        jsr OSFILE

        lda #<BURNHDR           ; main RAM &3000-&57FF -> the same in the shadow RAM
        sta PTR
        sta P2
        lda #>BURNHDR
        sta PTR+1
        sta P2+1
        lda #0
        sta T0
        lda #$28
        sta T1
        FARCALL COPYSH          ; (far7.s)
        rts
BURNNAME: .byte "BURN",13

; SND (tools/sound_pack.py) -> main RAM &3000 (free now) -> the shadow RAM tail SND_SHADOW .. &57FF
; (sound.s: the engine reads the scripts from there)
LOADSND:
        lda #<SNDNAME
        sta FILEBLK
        lda #>SNDNAME
        sta FILEBLK+1
        lda #<BURNHDR
        sta FILEBLK+2
        lda #>BURNHDR
        sta FILEBLK+3
        lda #$FF
        sta FILEBLK+4
        sta FILEBLK+5
        lda #0
        sta FILEBLK+6
        lda #$FF
        ldx #<FILEBLK
        ldy #>FILEBLK
        jsr OSFILE
        lda #<BURNHDR
        sta PTR
        lda #>BURNHDR
        sta PTR+1
        lda #<SND_SHADOW
        sta P2
        lda #>SND_SHADOW
        sta P2+1
        lda #<SND_SHADOW_N
        sta T0
        lda #>SND_SHADOW_N
        sta T1
        FARCALL COPYSH
        rts
SNDNAME: .byte "SND",13

; X = bank: zero &8000-&8001 there (A = 0 on entry and exit)
GUARD:  txa
        jsr HAL_PAGE
        lda #0
        sta $8000
        sta $8001
        rts

KEYDEF: .byte $61, $42, $49, $62        ; Z X RETURN SPACE (the Mac's , . Return Space)
VDUINIT:
        .byte 22,4              ; MODE 4
        .byte 23,1,0,0,0,0,0,0,0,0      ; cursor off
        .byte 19,0,7,0,0,0      ; logical 0 = white (paper)
        .byte 19,1,0,0,0,0      ; logical 1 = black (Mac 1 bits)
VDUINIT_N = * - VDUINIT

; boot: CHDR entries 0-2 -> BANDBUF frames, their descriptors (every column lines 0-6)
BANDINIT:
        lda #CACHEBANK
        jsr HAL_PAGE
        ldx #0
        ldy #0
@f:     lda #3
        sta CHDR,x
        lda #CACHEBANK
        sta CHDR+1,x
        lda BANDA,y
        sta CHDR+2,x
        sta DP
        lda #>BANDBUF
        sta CHDR+3,x
        sta DP+1
        tya
        pha
        ldy #5
:       lda #7
        sta (DP),y
        dey
        lda #0
        sta (DP),y
        dey
        bpl :-
        pla
        tay
        inx
        inx
        inx
        inx
        iny
        cpy #3
        bne @f
        lda #5                  ; cache image 3: the floating score
        sta CHDR+12
        lda #CACHEBANK
        sta CHDR+13
        lda #<FLTBUF
        sta CHDR+14
        sta DP
        lda #>FLTBUF
        sta CHDR+15
        sta DP+1
        ldy #9                  ; every column lines 0-9
:       lda #10
        sta (DP),y
        dey
        lda #0
        sta (DP),y
        dey
        bpl :-
        lda #$FF
        sta BANDSH
        rts
BANDA:  .byte <BANDBUF, <(BANDBUF+48), <(BANDBUF+96)
.assert >BANDBUF = >(BANDBUF+143), error, "BANDBUF must not cross a page"

.segment "FONT5"                ; bank 5 at FONTD
        .incbin "FONT"          ; build/data/FONT (tools/font.py)
