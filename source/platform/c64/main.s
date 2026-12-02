; Glider 4.0 -> C64: platform layer + main program.  PROTOTYPE (memory map, display and
; timing in platform.inc).  The shared core (source/core) does the game; this file:
;   - KERNAL LOAD of the disc data
;   - two hires bitmaps in VIC banks 2 and 3; when the core camera moves, the view is
;     redrawn into the hidden one a column per slice between updates, then the raster
;     IRQ flips (bank in $DD00, $D018) together with the sprite registers
;   - glider = 4 hires sprites (black and white layers, 2 wide), shadow = 2
;   - one update every 2 frames (30 per second on NTSC, as the Mac; 25 on PAL)
; Keys: Z / X or joystick port 2 left / right; SPACE or fire: band; RETURN battery; P pause (then Q
; ends the game); V the vertical camera mode.
        .setcpu "6502"

.include "core.inc"
.include "platform.inc"
.include "core_data.inc"
.include "c64_data.inc"
.include "vars.s"
; core marks.s's zero page, used above its include here (HAL_REFRESH): without this ca65 takes them as absolute
.globalzp MK_ROW, MK_LAST, MK_BV, MK_B, MK_TV, MK_T0, MK_T1, MK_R, MK_L, MK_END, MK_C, MK_P

.import __BSS_RUN__, __BSS_SIZE__
.import __SPRSRC_LOAD__, __SPRSRC_RUN__, __SPRSRC_SIZE__, __IOCODE_SIZE__, __BURNSRC_SIZE__
.import __IOCODE2_LOAD__, __IOCODE2_RUN__, __IOCODE2_SIZE__, __IOCODE3_LOAD__, __IOCODE3_RUN__, __IOCODE3_SIZE__
.import __FARCODE2_LOAD__, __FARCODE2_RUN__, __DEC_LOAD__, __DEC_SIZE__

.segment "LOADADDR"
        .word $0801
.segment "EXEHDR"
        .word @next, 10         ; 10 SYS 2061
        .byte $9E, "2061", 0
@next:  .word 0

.zeropage
SRCP:   .res 2
DSTP:   .res 2
PICTAB: .res 2                  ; objects.s: the room's picture tables (CBASE 16, SHREDI 8, CHDR 4 per image)
SNDV:   .res 3                  ; sound.s: jmp to the room file's engine (the IRQ) / rts
SNDBV:  .res 3                  ;   jmp to its bass (core SOUNDBASS) / rts

.bss
FRAMES: .res 1                  ; raster IRQs
LASTUPD: .res 1
PENDFLIP: .res 1                ; IRQ: show buffer SHOWN
DISPOFF: .res 1                 ; display blanked until the next flip
SHOWN:  .res 1                  ; buffer displayed (after a pending flip): 0 = A, 1 = B
VIEWX:  .res 2                  ; view (window cell position) drawn in each buffer, $FF none
VIEWY:  .res 2
RD_ACT: .res 1                  ; redraw in progress
RD_BUF: .res 1
RD_COL: .res 1
RD_X:   .res 1
RD_Y:   .res 1
SVERDONE: .res 1
IMGKEY: .res 3                  ; sprite data in the slots: image, fade, side
FADESL: .res 1                  ; LOOP: extra redraw slices while a glider fades in
CAMVMODE: .res 1                ; core camera.s: 0 pan, 1 half-speed pan, 2 jump (V)
CAMTOG: .res 1
VWY:    .res 1                  ; VIEWMGR: the view row it aims at
SPRKEY: .res 1                  ; the glider image unpacked in SPRTMP, $FF: none (a room build / burning wrote there)
NEWSPR: .res 1                  ; IRQ: copy the shadow sprite registers
SPX:    .res 8
SPY:    .res 8
SPXH:   .res 1
SPEN:   .res 1
SPT:    .res 2
KEYPREV: .res 1
ROOMON: .res 1                  ; a room is on the screen (0: the fade-in is still to do, no fade-out)
WVALID: .res 1                  ; wipe.s: a room was shown before (0: the overlay - a new game: the fade)
WROOM:  .res 2                  ;   ROOM, HOUSE shown last (the same again: the light switch, a cut)
WP:     .res 2                  ;   WBAND: cell offset; the step a band
WS:     .res 2
WW:     .res 1
WN:     .res 1
WB:     .res 1
HASWIN: .res 1                  ; storm.s: the room has a window (core STORMFLAG)
STORMV: .res 3                  ;   jmp STORM / rts (core STORMTICK: jsr STORMV)
NAMEBUF: .res 4
FX_SH:  .res 1                  ; HAL_PUTCH
FX_HI:  .res 1
FX_LO:  .res 1
FX_COL: .res 1

.code
START:  jmp STARTI             ; (SYS 2061) the start-up code is in the INIT area: run once, then overwritten
.segment "INITCODE"
STARTI:
        sei
        ldx #$FF
        txs
        lda #0                  ; no player name yet (the high scores' default)
        sta PLAYERNAME
        lda #$7F                ; no CIA interrupts: the raster IRQ is the only one
        sta CIA1ICR
        sta CIA2ICR
        lda CIA1ICR
        lda CIA2ICR
        lda #$36                ; BASIC out
        sta $01
        lda #0                  ; clear zero page $02-$8F (BASIC's; never returned to)
        ldx #2
:       sta $00,x
        inx
        cpx #$90
        bne :-
        ldx #0                  ; PAL or NTSC (sound.s paces its frames by it): the last raster line before line 0
@w0:    lda $D012               ;   (its low byte) is $37 on PAL (312 lines), $05 / $06 on NTSC (262 / 263)
@w1:    cmp $D012
        beq @w1
        bmi @w0
        cmp #$20
        bcs :+
        inx
:       stx ISNTSC
        lda #<__BSS_RUN__
        sta SRCP
        lda #>__BSS_RUN__
        sta SRCP+1
        ldx #>__BSS_SIZE__
        ldy #0
        tya
@z:     sta (SRCP),y
        iny
        bne @z
        inc SRCP+1
        dex
        bpl @z
        lda #<IRQ
        sta CINV
        lda #>IRQ
        sta CINV+1
        lda #$60                ; no sound engine yet (sound.s SNDV / SNDBV: rts)
        sta SNDV
        sta SNDBV
        lda #<IRQRAM            ; the IRQ vector under the KERNAL ROM, for code that runs with all RAM
        sta $FFFE
        lda #>IRQRAM
        sta $FFFF
        lda #0                  ; no KERNAL messages (they would print over the BSS)
        jsr SETMSG
        lda #$FF                ; keyboard: port A rows out, port B columns in
        sta CIA1DDRA
        lda #0
        sta CIA1DDRB
        sta D01A
        sta SPENA
        sta D01B                ; sprites in front, hires, not expanded
        sta D01C
        sta D017
        sta D01D
        sta BORDER
        lda #$08
        sta D016
        lda #$2B                ; bitmap mode, display off
        sta D011
        lda #IRQLINE
        sta D012
        ldx #7                  ; sprite colours: 0, 1 black; 2, 3 white; 4, 5 black; band, score black
:       lda SPRCOLS,x
        sta SPCOL,x
        dex
        bpl :-
        lda #<__SPRSRC_LOAD__   ; sprite data -> RAM under I/O, before the room build
        sta SRCP                ;   writes over where it was loaded
        lda #>__SPRSRC_LOAD__
        sta SRCP+1
        lda #<__SPRSRC_RUN__
        sta DSTP
        lda #>__SPRSRC_RUN__
        sta DSTP+1
        lda #$34
        sta $01
.assert __IOCODE_SIZE__+__BURNSRC_SIZE__ <= $0800, error, "the object code and the burn data run past $DFFF"
.assert __SPRSRC_SIZE__ = $0800, error, "IOCODE must follow the sprite data at $D800"
        ldx #>(__SPRSRC_SIZE__+__IOCODE_SIZE__+__BURNSRC_SIZE__+255)
        ldy #0
:       lda (SRCP),y
        sta (DSTP),y
        iny
        bne :-
        inc SRCP+1
        inc DSTP+1
        dex
        bne :-
        lda #$36
        sta $01
        ldy #0                  ; IOCODE2 -> the cassette buffer
:       lda __IOCODE2_LOAD__,y
        sta __IOCODE2_RUN__,y
        iny
        cpy #<__IOCODE2_SIZE__
        bne :-
        ldy #0                  ; IOCODE3 -> $FF40 (the RAM under the KERNAL)
:       lda __IOCODE3_LOAD__,y
        sta __IOCODE3_RUN__,y
        iny
        cpy #<__IOCODE3_SIZE__
        bne :-
        lda #<__FARCODE2_LOAD__ ; FARCODE2, FARCODE3, DEC -> HIRAM $CD40.  Exactly this many
        sta SRCP                ;   bytes: whole pages would run past $CFFF into the VIC
        lda #>__FARCODE2_LOAD__ ;   registers at $D000 (I/O is on: $01 = $36)
        sta SRCP+1
        lda #<__FARCODE2_RUN__
        sta DSTP
        lda #>__FARCODE2_RUN__
        sta DSTP+1
HISIZE = __DEC_LOAD__+__DEC_SIZE__-__FARCODE2_LOAD__
        ldx #>HISIZE            ; whole pages
        beq @rest
        ldy #0
:       lda (SRCP),y
        sta (DSTP),y
        iny
        bne :-
        inc SRCP+1
        inc DSTP+1
        dex
        bne :-
@rest:  ldy #0                  ; the rest
:       cpy #<HISIZE
        beq @hidone
        lda (SRCP),y
        sta (DSTP),y
        iny
        bne :-
@hidone:
        cli
        jmp GAME

.code
GAME:   jsr HAL_TITLE               ; the title (overlay) until a game is started
        jsr NEWGAME
        ; fall into the main loop

; ===================================================================== main loop
; redraw slices until it is time for an update; nothing moves while the display is off
LOOP:
        lda DISPOFF
        beq @on
        jsr VIEWMGR             ; after a room build: draw the first view
        jsr SPRITES
        jmp @slice
@on:    lda ROOMON
        bne :+
        jsr WIPEIN              ; ... and it is shown: wipe / cut / fade it in (wipe.s, at $C800)
:       lda FRAMES
        sec
        sbc LASTUPD
        cmp #2
        bcs @upd
@slice: jsr SLICE
        jmp LOOP
@upd:   lda FRAMES
        sta LASTUPD
        jsr STEP
        lda MODE                ; a new glider fading in: its view first (the fade's sprite work leaves
        cmp #M_FADEIN           ;   room for one slice an update, and it would fade in off the screen)
        bne @slice
        lda #8
        sta FADESL
:       jsr SLICE
        dec FADESL
        bne :-
        jmp LOOP
        ; (a heavy update must not starve the redraw: one slice after every update)

; one update (callable from the simulator)
STEP:
        jsr KEYS
        lda PAUSED              ; paused: nothing moves
        bne :+
        jsr LOGIC
        jsr CAMERA
:       jsr STRIPCOPY
        jsr VIEWMGR
        jsr SPRITES
        lda #0                  ; the objects: restore and redraw them in the shown bitmap
        jmp OBJCALL

LEADV:  .byte 5, 2, 0           ; VIEWMGR: cells of lead per camera mode (a redraw takes ~5 updates)
SPRCOLS: .byte 0, 0, 1, 1, 0, 0, 0, 0
DDBANK:  .byte %01, %00         ; $DD00 bits 0-1: bank 2 ($8000), bank 3 ($C000)
D018V:   .byte $28, $08         ; screen $0800 / $0000 in the bank, bitmap at +$2000
BMHI:    .byte >BITMAP_A, >BITMAP_B

; ===================================================================== raster IRQ
IRQ:    jsr IRQBODY
        jmp IRQEXIT

; the enemies (core anim.s): the code comes with the room file at ANWIN (jump table), only for rooms with enemies
ANINIT: lda #0
        sta AN_N
        lda RECORD+R_ANNUM
        beq ANRTS
        bmi ANRTS
        jmp ANWIN
MOVEAN: lda AN_N
        beq ANRTS
        jmp ANWIN+3
ANHIT:  lda AN_N
        beq ANRTS
        jmp ANWIN+6
BANDHIT: lda AN_N
        beq ANRTS
        jmp ANWIN+9
ANRTS:  rts

; objects.s (under the I/O area): A = function; runs with all RAM ($01 = $34) and puts $01 back
OBJCALL:
        ldx $01
        stx IOSAVE
        ldx #$34
        stx $01
        jsr OBJMAIN
        ldx IOSAVE
        stx $01
        rts

.segment "FARCODE2"             ; high RAM: visible with and without the KERNAL ROM
; the IRQ with all RAM ($01 = $34 puts RAM at $FFFE: START set that vector): save the registers and $01,
; switch to $36 (the VIC and CIA are visible again), the same IRQBODY, and back
IRQRAM: pha
        txa
        pha
        tya
        pha
        lda $01
        pha
        lda #$36
        sta $01
        jsr IRQBODY
        pla
        sta $01
        pla
        tay
        pla
        tax
        pla
        rti
.code

; (also called by the simulator)
IRQBODY:
        lda #1
        sta D019
        inc FRAMES
        lda PENDFLIP
        beq @spr
        ldx SHOWN
        lda CIA2PRA
        and #$FC
        ora DDBANK,x
        sta CIA2PRA
        lda D018V,x
        sta D018
        lda #0
        sta PENDFLIP
        lda DISPOFF
        beq @spr
        lda #$3B                ; display on
        sta D011
        lda #0
        sta DISPOFF
@spr:   lda NEWSPR
        beq @done
        ldx #0
        ldy #0
:       lda SPX,x
        sta VIC,y
        lda SPY,x
        sta VIC+1,y
        iny
        iny
        inx
        cpx #8
        bne :-
        lda SPXH
        sta D010
        lda SPEN
        sta SPENA
        lda SPC6                ; the colours of sprites 6, 7 (white while the glider burns)
        sta SPCOL+6
        lda SPC7
        sta SPCOL+7
        lda #0
        sta NEWSPR
@done:  jmp SNDV                 ; sound.s: the room file's engine, or rts

; ===================================================================== keyboard
; Z (row 1 col 4), X (row 2 col 7): VICE gtk3_pos.vkm; joystick port 2 on $DC00 bits 2/3
; (left/right), bit 4 fire
KEYS:   lda #%11111011          ; row 2: X
        jsr ROWRD
        sta T5
        lda #%11111101          ; row 1: Z
        jsr ROWRD
        sta T6
        lda #$FF
        sta CIA1PRA
        lda CIA1PRA             ; joystick 2
        sta T2
        lda #%11011111          ; row 5: P (bit 1)
        jsr ROWRD
        and #%00000010
        eor #%00000010
        lsr
        sta T1                  ; bit 0 = P down
        lda #%01111111          ; row 7: Q (bit 6)
        jsr ROWRD
        and #%01000000
        bne :+
        inc T1                  ; bit 1 = Q down
        inc T1
:       lda #%11110111          ; row 3: V (bit 7)
        jsr ROWRD
        and #%10000000
        bne :+
        lda T1
        ora #%00000100
        sta T1                  ; bit 2 = V down
:
        lda KEYPREV             ; just pressed = down now and not before
        eor #$FF
        and T1
        sta T0
        lda T1
        sta KEYPREV
        lda T0
        lsr
        bcc :+
        lda PAUSED              ; P: pause / go on (core MAKESTRIP says which)
        eor #1
        sta PAUSED
        jsr MAKESTRIP
:       lda T0
        and #%00000010
        beq :+
        lda PAUSED              ; Q while paused: end the game
        beq :+
        jmp GAMEEND
:       lda T0
        and #%00000100
        beq :+
        ldx CAMVMODE            ; V: the next vertical camera mode
        inx
        cpx #3
        bcc @vm
        ldx #0
@vm:    stx CAMVMODE
:       lda #0
        sta KEYS_NOW
        lda #%11111110          ; row 0 col 1: RETURN (battery)
        jsr ROWRD
        and #%00000010
        bne :+
        lda #K_ENERGY
        sta KEYS_NOW
:       lda #%01111111          ; row 7 col 4: SPACE (band), or joystick fire (T2, the same bit)
        jsr ROWRD
        ldx #$FF
        stx CIA1PRA
        and T2
        and #%00010000
        bne :+
        lda KEYS_NOW
        ora #K_BAND
        sta KEYS_NOW
:       lda T6
        and #%00010000          ; Z
        beq @left
        lda T2
        and #%00000100          ; joystick left
        beq @left
        lda T5
        and #%10000000          ; X
        beq @right
        lda T2
        and #%00001000
        beq @right
        rts
@left:  lda #K_LEFT
        bne @set
@right: lda #K_RIGHT
@set:   ora KEYS_NOW
        sta KEYS_NOW
        rts

; A = the keyboard row to select (its bit 0) -> A = the columns (0 = down)
ROWRD:  sta CIA1PRA
        lda CIA1PRB
        rts

; ===================================================================== disc (HAL)
; HAL_LOADING: the room fades out, then display and raster IRQ off (the load buffer covers both screens)
HAL_LOADING:
        lda ROOMON
        beq @off
        lda #0
        sta ROOMON
        ldx #0
:       inx
        lda FADEC,x
        jsr FADESTEP
        cpx #4
        bne :-
@off:   lda #0
        sta $D418               ; (SID volume: sound.s stops with the IRQ)
        sta D01A
        sta SPENA
        lda #$2B
        sta D011
        lda #1
        sta DISPOFF
        rts

; the ink colour of the screens, black -> white: dark grey, grey, light grey (each step a few frames)
FADEC:  .byte $01, $B1, $C1, $F1, $11

; A = colour of every cell (ink / paper), shown for 3 frames; X kept
FADESTEP:
        jsr FILLSCR
        lda FRAMES
        clc
        adc #3
:       cmp FRAMES
        bne :-
        rts

; both screens' 1000 colour bytes := A (sprite pointers are written by HAL_ROOMREADY)
.segment "FARCODE2"             ; (in HIRAM: room for the sounds' calls in the main program)
FILLSCR:
        ldy #0
:       sta SCREEN_A,y
        sta SCREEN_A+$100,y
        sta SCREEN_A+$200,y
        sta SCREEN_A+$2E8,y
        sta SCREEN_B,y
        sta SCREEN_B+$100,y
        sta SCREEN_B+$200,y
        sta SCREEN_B+$2E8,y
        iny
        bne :-
        rts
.code


; A = group number -> "G<nn>" to LOADBUF
HAL_LOADGROUP:
        ldx #'0'
:       cmp #10
        bcc :+
        sbc #10
        inx
        bne :-
:       ora #'0'
        sta NAMEBUF+3
        stx NAMEBUF+2
        lda #'G'
        sta NAMEBUF
        lda HOUSE
        ora #'0'
        sta NAMEBUF+1
        lda #4
        jmp KLOAD

.code
; HAL: game over, high scores, then the title: the overlay (ovl.s), loaded into the clean room's area
; (the next room build puts everything back)
HAL_GAMEOVER:
        ldx #3
        bne OVLCALL
HAL_TITLE:
        ldx #0
OVLCALL:
        stx T6
        lda #0                  ; (as the game's loads: raster IRQ off)
        sta D01A
        sta ROOMON              ; (the overlay draws its own screen: no room to fade out)
        ldx #2
:       lda OVLNAME,x
        sta NAMEBUF,x
        dex
        bpl :-
        lda #3
        ldx #1                  ; at its own address
        jsr KDO
        lda T6
        bne :+
        jmp OVLBASE
:       jmp OVLBASE+3
OVLNAME: .byte "OVL"

; HAL: A = house file -> its header "H<k>" at HDR (core vars.s)
HAL_LOADHOUSE:
        sta HOUSE
        ora #'0'
        sta NAMEBUF+1
        lda #'H'
        sta NAMEBUF
        lda #2
        ldx #<HDR
        ldy #>HDR
        stx SRCP
        sty SRCP+1
        ldx #0                  ; header file: to SRCP
        beq KDO

; A = background 0-9 -> "BG<n>" to BGSRC (always loaded: the group file goes over it)
HAL_LOADBG:
        ora #'0'
        sta NAMEBUF+2
        lda #'B'
        sta NAMEBUF
        lda #'G'
        sta NAMEBUF+1
        lda #3
        ; fall into KLOAD

; A = name length (NAMEBUF): an LZSA2-packed file (tools/lzsa2.py, source/core/lzsa2.s):
; loaded at its own address, which puts its end at PACKEND, then unpacked in place to
; LOADBUF (= BGSRC)
PACKEND = $C800
KLOAD:
        ldx #1
        jsr KDO
        sec                     ; the block starts at (end - 2) - its length
        lda #<(PACKEND-2)
        sbc PACKEND-2
        sta SRC
        lda #>(PACKEND-2)
        sbc PACKEND-1
        sta SRC+1
        lda #<LOADBUF
        sta DP
        lda #>LOADBUF
        sta DP+1
        jmp LZSA2

; A = name length, X = secondary address (0: to SRCP, 1: the file's own address)
KDO:
        stx T0
        ldx #<NAMEBUF
        ldy #>NAMEBUF
        jsr SETNAM
        lda #1
        ldx FA
        cpx #8
        bcs :+
        ldx #8
:       ldy T0
        jsr SETLFS
        lda #0
        ldx SRCP
        ldy SRCP+1
        jsr LOAD
        bcs LOADFAIL
        rts

; disc error: red border; SPACE (row 7 col 4) or fire starts a new game
LOADFAIL:
        lda #2
        sta BORDER
:       lda #%01111111
        jsr ROWRD
        and #%00010000
        beq :+
        lda #$FF
        sta CIA1PRA
        lda CIA1PRA
        and #%00010000
        bne :-
:       ldx #$FF
        txs
        lda #0
        sta BORDER
        jsr NEWGAME
        jmp LOOP

; the room is built: rebuild the screens (colours, sprite
; pointers), both views invalid; the main loop redraws and the first flip shows it
HAL_ROOMREADY:
        jsr WIPECOPY            ; (wipe.s: from the build window to $C800)
        lda #$11                ; white on white: WIPEIN brings the ink back once the first view is shown
        jsr FILLSCR
        ldx #5
:       txa
        clc
        adc #PTR_A
        sta SCREEN_A+$3F8,x
        txa
        clc
        adc #PTR_B
        sta SCREEN_B+$3F8,x
        dex
        bpl :-
        lda #$FF
        sta VIEWX
        sta VIEWX+1
        sta IMGKEY
        lda #0
        sta RD_ACT
        sta PENDFLIP
        sta NEWSPR
        lda STRIPVER
        eor #$FF
        sta SVERDONE
        lda #1
        sta D019
        sta D01A
        lda #2                  ; objects: a new room's picture tables
        jmp OBJCALL

HAL_PAGE:
        rts

; the clean room changed (an item taken, grease spilled) at columns CC_COL .. +SW-1, lines Y16 .. +SH-1: those cells
; are copied from the clean room into both bitmaps at once, where their view shows them (before 2026-11-28 both pictures
; were drawn again in full, ~95,000 cycles each: a taken clock stayed on the screen for a good while).  A redraw under
; way is not disturbed: the rows it has still to copy come from the changed clean room anyway.  Temporaries: the vent
; markers' variables (MK_*, not in use here); DSTP is the destination, MK_P the source, MK_L/MK_R the row's base.
HAL_REFRESH:
        lda SW
        beq @rts
        lda SH
        bne :+
@rts:   rts
:
        lda Y16
        ldx Y16+1
        jsr REFROW
        sta MK_ROW              ; first / last cell row
        clc
        lda Y16
        adc SH
        tay
        lda Y16+1
        adc #0
        tax
        tya
        sec
        sbc #1
        bcs :+
        dex
:       jsr REFROW
        sta MK_LAST
        clc
        lda CC_COL
        adc SW
        sta MK_BV               ; end column + 1
        lda #1
        sta MK_B                ; buffer 1, then 0
@buf:   lda MK_ROW
        sta MK_TV
@row:   ldx MK_B
        lda MK_TV
        sec
        sbc VIEWY,x
        sta MK_T0               ; window row: 1 - 24 shows room cells
        sec
        sbc #1
        cmp #24
        bcs @nextrow
        lda MK_T0               ; its bitmap row: BMHI + w + w / 4 pages, (w & 3) * 64
        lsr
        lsr
        clc
        adc MK_T0
        adc BMHI,x
        sta MK_R
        lda MK_T0
        and #3
        lsr
        ror
        ror
        sta MK_L
        lda MK_TV               ; the clean room's row: ROOMBASE + r * 512
        asl
        adc #>ROOMBASE
        sta MK_END
        lda CC_COL
        sta MK_C
@col:   jsr REFCELL
@nextcol:
        inc MK_C
        lda MK_C
        cmp MK_BV
        bcc @col
@nextrow:
        lda MK_TV
        cmp MK_LAST
        inc MK_TV
        bcs :+
        jmp @row
:       dec MK_B
        bpl @again
        rts
@again: jmp @buf

.segment "FARCODE2"             ; (high RAM: main RAM is full)
; one cell (room row MK_TV, column MK_C) into the bitmap MK_B if its view shows it
REFCELL:
        ldx MK_B
        lda MK_C
        sec
        sbc VIEWX,x
        cmp #40
        bcs @out
        asl
        asl
        asl
        sta MK_T1               ; destination = base + (column - VIEWX) * 8
        lda #0
        rol
        sta MK_T0
        clc
        lda MK_L
        adc MK_T1
        sta DSTP
        lda MK_R
        adc MK_T0
        sta DSTP+1
        lda MK_C                ; source = row + column * 8 (+ column / 32 pages)
        asl
        asl
        asl
        sta MK_P
        lda MK_C
        lsr
        lsr
        lsr
        lsr
        lsr
        clc
        adc MK_END
        sta MK_P+1
        ldy #7
:       lda (MK_P),y
        sta (DSTP),y
        dey
        bpl :-
@out:   rts
REFROW: lsr                     ; A = line low byte, X = high byte -> A = cell row
        lsr
        lsr
        sta MK_T0
        txa
        asl
        asl
        asl
        asl
        asl
        ora MK_T0
        rts
.code


; ===================================================================== view
; core CAMX/CAMY = wanted view.  SHOWN's view differs: flip to the hidden buffer if it
; has the view already, else start redrawing the hidden buffer
VIEWMGR:
        lda PENDFLIP
        ora RD_ACT
        bne @rts
        lda CAMTY               ; aim at where a pan will be when this redraw is shown: CAMY moved
        sec                     ;   towards CAMTY by up to 5 cells (pan) / 2 (half speed), not where
        sbc CAMY                ;   it is now (it would show late)
        beq @pv
        ldx CAMVMODE
        ldy LEADV,x
        bcs @dn
        sty T2                  ; (up: max -lead)
        clc
        adc T2
        bcs @pv0
        lda #0
        sec
        sbc T2
        jmp @pv
@pv0:   lda CAMTY
        sec
        sbc CAMY
        jmp @pv
@dn:    sty T2                  ; (down: min lead)
        cmp T2
        bcc @pv
        lda T2
@pv:    clc
        adc CAMY
        sta VWY
        ldx SHOWN
        lda CAMX
        cmp VIEWX,x
        bne @need
        lda VWY
        cmp VIEWY,x
        bne @need
        rts
@need:  txa
        eor #1
        tax
        lda CAMX
        cmp VIEWX,x
        bne @start
        lda VWY
        cmp VIEWY,x
        bne @start
        stx SHOWN               ; hidden buffer has it already
        lda #1
        sta PENDFLIP
@rts:   rts
@start: stx RD_BUF
        lda CAMX
        sta RD_X
        sta VIEWX,x
        lda VWY
        sta RD_Y
        sta VIEWY,x
        lda #0
        sta RD_COL
        lda #1
        sta RD_ACT
        rts

; 8 stores: the 8 operands at base + 6 * i
.macro PATCHHI base
        .repeat 8, I
        sta base + 6 * I
        .endrepeat
.endmacro
; the same with A + i (A is a multiple of 8, or of 64: no carry)
.macro PATCHLO base
        sta base
        clc
        .repeat 7, I
        adc #1
        sta base + 6 * (I + 1)
        .endrepeat
.endmacro

; one window row of the redraw: room cell row RD_Y + 1 + RD_COL (RD_COL = 0 .. 23) from cell column RD_X on -> bitmap cell
; row RD_COL + 1.  The clean room is in cell rows too (clean.s), so that is 320 bytes in both: COPYROW, in two goes (256,
; then 64: the operands' high bytes + 1).  After row 23: the objects, and the flip is queued with the sprites for that view.
SLICE:
        lda RD_ACT
        bne :+
        rts
:       lda RD_Y                ; source = ROOMBASE + (RD_Y + 1 + RD_COL) * 512 + RD_X * 8
        sec
        adc RD_COL
        asl
        adc #>ROOMBASE
        sta T1
        lda RD_X
        lsr
        lsr
        lsr
        lsr
        lsr
        clc
        adc T1
        sta T1
        lda RD_X
        asl
        asl
        asl
        sta T0                  ; (a multiple of 8: the 8 operands' low bytes are this + 0 .. 7)
        lda RD_COL              ; destination = bitmap + (RD_COL + 1) * 320 = (k + k / 4) * 256 + (k & 3) * 64
        clc
        adc #1
        sta T2
        lsr
        lsr
        clc
        adc T2
        ldx RD_BUF
        adc BMHI,x
        sta DSTP+1
        lda T2
        and #3
        lsr
        ror
        ror
        sta T2
        lda T0                  ; patch the 8 pairs of COPYROW (operands 6 bytes apart): low bytes + 0 .. 7, high bytes
        PATCHLO CRL+1
        lda T2
        PATCHLO CRL+4
        lda T1
        PATCHHI CRL+2
        lda DSTP+1
        PATCHHI CRL+5
        lda #0                  ; the first 256 bytes: X runs round to 0
        sta CRLIM+1
        jsr COPYROW
        lda T1                  ; the last 64: the next page of both
        clc
        adc #1
        PATCHHI CRL+2
        lda DSTP+1
        clc
        adc #1
        PATCHHI CRL+5
        lda #64
        sta CRLIM+1
        jsr COPYROW
        inc RD_COL
        lda RD_COL
        cmp #24
        bne @rts
        lda #0
        sta RD_ACT
        lda #1                  ; the objects into the bitmap that has just been redrawn
        jsr OBJCALL
        lda RD_BUF
        sta SHOWN
        jsr SPRPOS
        lda #1
        sta PENDFLIP
@rts:   rts

; 8 bytes a round, X = the offset; the operands of the 8 lda / sta are patched by SLICE.  11 cycles a byte.
COPYROW:
        ldx #0
CRL:    .repeat 8
        lda $FFFF,x             ; (patched) the clean room
        sta $FFFF,x             ; (patched) the bitmap
        .endrepeat
        txa
        clc
        adc #8
        tax
CRLIM:  cpx #0                  ; (patched) 0: 256 bytes, 64
        bne CRL
        rts

; strip text changed: copy the image into cell row 0 of both
; bitmaps (the strip does not depend on the view)
STRIPCOPY:
        lda STRIPVER
        cmp SVERDONE
        beq @rts
        sta SVERDONE
        ldx #0
:       lda STRIPIMG,x
        sta BITMAP_A,x
        sta BITMAP_B,x
        lda STRIPIMG+64,x
        sta BITMAP_A+64,x
        sta BITMAP_B+64,x
        inx
        bne :-
@rts:   rts

; ===================================================================== sprites
; X = block: image X of the sprite data -> SPRTMP, with all RAM ($01 = $34 stays on: the caller restores it)
UNSPR:  lda #$34
        sta $01
        txa
        asl
        tax
        clc
        lda SPRDATA,x
        adc #<SPRDATA
        sta SRC
        lda SPRDATA+1,x
        adc #>SPRDATA
        sta SRC+1
        lda #<SPRTMP
        sta DP
        lda #>SPRTMP
        sta DP+1
        jmp LZSA2

; slot data for the current glider picture (GLIDERIMG) and shadow side, into the slots of
; both banks, then the positions
SPRITES:
        jsr GLIDERIMG
        ldx FADE
        beq :+
        ldx FADEIDX
        inx
:       cmp IMGKEY
        bne @new
        cpx IMGKEY+1
        bne @new
        ldy ISRIGHT
        cpy IMGKEY+2
        beq SPRPOS
@new:   sta IMGKEY
        stx IMGKEY+1
        ldy ISRIGHT
        sty IMGKEY+2
        ; the images are LZSA2 blocks in SPRDATA (RAM under the I/O area: all RAM paged in), unpacked to SPRTMP
        ; first (the slots may be on show), interrupts on: IRQRAM
        ldx #SPR_SHADOW         ; shadow: 128 bytes, shadoRct 0 facing right, 1 facing left
        jsr UNSPR
        sei
        ldx #0
        lda ISRIGHT
        bne :+
        ldx #128
:       ldy #0
:       lda SPRTMP,x
        sta SLOTS_A+256,y
        sta SLOTS_B+256,y
        inx
        iny
        cpy #128
        bne :-
        cli
        ldx IMGKEY              ; glider: 256 bytes
        jsr UNSPR
        lda IMGKEY              ; (mirror.s reflects SPRTMP)
        sta SPRKEY
        sei
        ldy #0
@g:     lda SPRTMP,y
        ldx FADE
        beq :+
        sta T0
        tya
        and #63
        tax
        lda ROW3,x
        clc
        adc FADEIDX
        tax
        lda FADEPAT,x
        and T0
:       sta SLOTS_A,y
        sta SLOTS_B,y
        iny
        bne @g
        lda #$36
        sta $01
        cli
        ; fall into SPRPOS

; shadow registers for the view of buffer SHOWN (the IRQ copies them with the flip):
; X = GX - view*8 + 24, Y = GY - view*8 + 50 (screen top-left in sprite coordinates)
SPRPOS:
        lda #0
        sta NEWSPR
        sta SPEN
        sta SPXH
        ldx SHOWN
        lda VIEWX,x
        cmp #$FF
        bne :+
        rts
:       jsr MUL8T               ; T1:T0 = view x * 8
        sec                     ; SPT = GX - view x*8 + 24
        lda GX
        sbc T0
        sta SPT
        lda GX+1
        sbc T1
        sta SPT+1
        jsr ADD24
        ldx #4                  ; sprites 0, 2, 4 at SPT; 1, 3, 5 at SPT+24
:       jsr SETX
        dex
        dex
        bpl :-
        jsr ADD24
        ldx #5
:       jsr SETX
        dex
        dex
        bpl :-
        ldx SHOWN               ; T1:T0 = view y * 8
        lda VIEWY,x
        jsr MUL8T
        sec                     ; glider Y = GY - T + 50
        lda GY
        sbc T0
        tax
        lda GY+1
        sbc T1
        jsr SETY
        ldy #3
        jsr YSET
        sec                     ; shadow Y = FLOORY - T + 50
        lda #<FLOORY
        sbc T0
        tax
        lda #>FLOORY
        sbc T1
        bne :+                  ; the height cue (user 2026-12-01): the floor below the view -> the shadow on
        cpx #200-11+1           ;   the screen's bottom lines (screen y 189: its 11 lines end at 199)
        bcc :++
:       ldx #200-11
        lda #0
:       jsr SETY
        ldy #5
        jsr YSET5
        lda #3                  ; band and floating score (sprites 6, 7)
        jsr OBJCALL
        lda #1
        sta NEWSPR
        rts

; A -> T1:T0 = A * 8
MUL8T:  sta T0
        lda #0
        asl T0
        rol
        asl T0
        rol
        asl T0
        rol
        sta T1
        rts

; SPT += 24
ADD24:  clc
        lda SPT
        adc #24
        sta SPT
        bcc :+
        inc SPT+1
:       rts

; X = sprite: X position SPT (on screen if 0..511), enable bit kept for SETY to mask
SETX:   lda SPT+1
        cmp #2
        bcs @off                ; negative or >= 512
        lsr                     ; bit 8 -> C
        lda SPT
        sta SPX,x
        bcc :+
        lda SPXH
        ora BITS,x
        sta SPXH
:       lda SPEN
        ora BITS,x
        sta SPEN
@off:   rts

; A:X = screen y (16 bits) -> A = sprite Y, C=1 if on screen (0..255 after +50)
SETY:   sta T2
        txa
        clc
        adc #50
        tax
        lda T2
        adc #0
        bne :+
        txa
        sec
        rts
:       clc
        rts

; C=1: sprites 0-3 at Y A, else off.  YSET5: sprites 4-5
YSET:   bcc @off
        sta SPY
        sta SPY+1
        sta SPY+2
        sta SPY+3
        rts
@off:   lda SPEN
        and #%11110000
        sta SPEN
        rts
YSET5:  bcc @off
        sta SPY+4
        sta SPY+5
        rts
@off:   lda SPEN
        and #%11001111
        sta SPEN
        rts

; ===================================================================== status strip
HAL_STRIPCLEAR:
        lda #$FF
        ldx #0
:       sta STRIPIMG,x
        sta STRIPIMG+64,x
        inx
        bne :-
        rts

; A = character -> strip image at pixel x TX in the strip font; TX += width + 1.
; Ink clears bits (the strip is black, 1 = black).  Clipped at the right edge.
HAL_PUTCH:
        sec
        sbc #32
        bcc @out
        cmp #94                 ; 32-125 (font.py FIRST..LAST)
        bcc :+
@out:   rts
:       tax
        lda #0                  ; P2 = FONTD + (c-32)*8
        sta P2+1
        txa
        asl
        rol P2+1
        asl
        rol P2+1
        asl
        rol P2+1
        adc #<FONTD             ; C=0
        sta P2
        lda P2+1
        adc #>FONTD
        sta P2+1
        lda TX+1                ; cell = TX div 8 (TX < 512)
        lsr
        lda TX
        ror
        lsr
        lsr
        cmp #40
        bcs @adv
        sta FX_COL
        asl                     ; DP = STRIPIMG + cell*8
        asl
        sta DP
        lda #0
        rol
        sta DP+1
        asl DP
        rol DP+1
        clc
        lda DP
        adc #<STRIPIMG
        sta DP
        lda DP+1
        adc #>STRIPIMG
        sta DP+1
        lda TX
        and #7
        sta FX_SH
        ldy #7
@row:   lda (P2),y
        sta FX_HI
        beq @nx
        lda #0
        sta FX_LO
        lda FX_SH
        beq @put
        stx T0
        tax
:       lsr FX_HI
        ror FX_LO
        dex
        bne :-
        ldx T0
@put:   lda FX_HI
        eor #$FF
        and (DP),y
        sta (DP),y
        lda FX_COL
        cmp #39
        bcs @nx
        tya
        ora #8
        tay
        lda FX_LO
        eor #$FF
        and (DP),y
        sta (DP),y
        tya
        and #7
        tay
@nx:    dey
        bpl @row
@adv:   sec                     ; TX += width + 1
        lda FONTW,x
        adc TX
        sta TX
        bcc :+
        inc TX+1
:       rts

; ===================================================================== shared core
.include "clean.s"
.include "rooms.s"
.include "logic.s"
.include "camera.s"
.include "glider.s"
.include "pickups.s"
.include "cycles.s"
.include "anim.s"
.define LZSEG "DEC"
.include "lzsa2.s"
.undefine LZSEG
.include "objects.s"
.include "burn.s"
.include "mirror.s"
.include "marks.s"             ; (core) vent markers, then their C64 half
.include "markhal.s"
.include "sound.s"             ; (a window of the room files, as the markers)
.include "wipe.s"              ; (in the build window, run at $C800)
.include "tbbox.s"             ; (the build window's end, $BF40: still there while the room is played)
.include "storm.s"             ; (the play-time window of rooms with a window, $9300)
PLAYERNAME = $02A7              ; playerName for the high scores (length, 24): KERNAL-free RAM, kept all session
.include "ovl.s"

.segment "RODATA"
FONTD:  .incbin "FONT"          ; build/data/FONT (tools/font.py): rows, then widths
FONTW = FONTD + 752

; sprite data: loaded with the program at $3100 (where the room goes), copied by START
; to $D000 (RAM under the I/O area) - link.cfg SPRSRC
.segment "SPRSRC"
SPRDATA: .incbin "SPRITES"      ; build/c64/SPRITES (tools/c64_assets.py)

; the burning glider's sprites (LZSA2, tools/c64_assets.py BURNSPR): RAM under the I/O area after the object code
.segment "BURNSRC"
BURNSPR: .incbin "BURNSPR"
