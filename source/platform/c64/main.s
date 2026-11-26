; Glider 4.0 -> C64: platform layer + main program.  PROTOTYPE (memory map, display and
; timing in platform.inc).  The shared core (source/core) does the game; this file:
;   - KERNAL LOAD of the disc data (timed: CIA2 timers as a stopwatch, shown in the
;     strip after each room build)
;   - two hires bitmaps in VIC banks 2 and 3; when the core camera moves, the view is
;     redrawn into the hidden one a column per slice between updates, then the raster
;     IRQ flips (bank in $DD00, $D018) together with the sprite registers
;   - glider = 4 hires sprites (black and white layers, 2 wide), shadow = 2
;   - one update every 2 frames (30 per second on NTSC, as the Mac; 25 on PAL)
; Keys: Z / X or joystick port 2 left / right; T = timing in the border (white: game
; update, grey: redraw); R = next room (test).
        .setcpu "6502"

.include "core.inc"
.include "platform.inc"
.include "core_data.inc"
.include "c64_data.inc"
.include "vars.s"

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
SPRKEY: .res 1                  ; the glider image unpacked in SPRTMP, $FF: none (a room build / burning wrote there)
NEWSPR: .res 1                  ; IRQ: copy the shadow sprite registers
SPX:    .res 8
SPY:    .res 8
SPXH:   .res 1
SPEN:   .res 1
SPT:    .res 2
KEYPREV: .res 1
TIMING: .res 1
LOADT:  .res 2                  ; last room build, 1/100 s
NAMEBUF: .res 4
NAMELEN: .res 1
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
        lda #$00                ; zero guard before the room (core.inc)
        sta ROOMBASE-2
        sta ROOMBASE-1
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
        beq :+
        jsr VIEWMGR             ; after a room build: draw the first view
        jsr SPRITES
        jmp @slice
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
@done:  rts

; ===================================================================== keyboard
; Z (row 1 col 4), X (row 2 col 7), T (row 2 col 6), R (row 2 col 1): VICE
; gtk3_pos.vkm; joystick port 2 on $DC00 bits 2/3 (left/right)
KEYS:   lda #%11111011          ; row 2: X, T, R
        sta CIA1PRA
        lda CIA1PRB
        sta T5
        lda #%11111101          ; row 1: Z
        sta CIA1PRA
        lda CIA1PRB
        sta T6
        lda #$FF
        sta CIA1PRA
        lda CIA1PRA             ; joystick 2
        sta T2
        lda #%11011111          ; row 5: P (bit 1)
        sta CIA1PRA
        lda CIA1PRB
        and #%00000010
        eor #%00000010
        lsr
        sta T1                  ; bit 0 = P down
        lda #%01111111          ; row 7: Q (bit 6)
        sta CIA1PRA
        lda CIA1PRB
        and #%01000000
        eor #%01000000
        lsr
        lsr
        lsr
        lsr
        lsr
        ora T1
        sta T1                  ; bit 1 = Q down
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
:       lda #0
        sta KEYS_NOW
        lda #%11111110          ; row 0 col 1: RETURN (battery)
        sta CIA1PRA
        lda CIA1PRB
        and #%00000010
        bne :+
        lda #K_ENERGY
        sta KEYS_NOW
:       lda #%01111111          ; row 7 col 4: SPACE (band)
        sta CIA1PRA
        lda CIA1PRB
        ldx #$FF
        stx CIA1PRA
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
@left:  lda KEYS_NOW
        ora #K_LEFT
        sta KEYS_NOW
        rts
@right: lda KEYS_NOW
        ora #K_RIGHT
        sta KEYS_NOW
        rts

; ===================================================================== disc (HAL)
; HAL_LOADING: display and raster IRQ off (the load buffer covers both screens),
; stopwatch on: CIA2 timer A = 1/100 s at the NTSC clock (1,022,727 Hz), timer B
; counts its underflows down from $FFFF
HAL_LOADING:
        lda #0
        sta D01A
        sta SPENA
        lda #$2B
        sta D011
        lda #1
        sta DISPOFF
        lda #$7F
        sta CIA2ICR
        lda #0
        sta CIA2CRA
        sta CIA2CRB
        lda #<(10227-1)
        sta CIA2TAL
        lda #>(10227-1)
        sta CIA2TAH
        lda #$FF
        sta CIA2TBL
        sta CIA2TBH
        lda #$51                ; B: start, load, count timer A underflows
        sta CIA2CRB
        lda #$11                ; A: start, load, continuous
        sta CIA2CRA
        rts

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
        sta CIA1PRA
        lda CIA1PRB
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

; the room is built: stopwatch time into the strip, rebuild screens (colours, sprite
; pointers), both views invalid; the main loop redraws and the first flip shows it
HAL_ROOMREADY:
        lda #0
        sta CIA2CRA
        sta CIA2CRB
        sec
        lda #$FF
        sbc CIA2TBL
        sta LOADT
        lda #$FF
        sbc CIA2TBH
        sta LOADT+1
        ldx #0
        lda #$01                ; ink black (1 bits), paper white
:       sta SCREEN_A,x
        sta SCREEN_A+$100,x
        sta SCREEN_A+$200,x
        sta SCREEN_A+$2E8,x
        sta SCREEN_B,x
        sta SCREEN_B+$100,x
        sta SCREEN_B+$200,x
        sta SCREEN_B+$2E8,x
        inx
        bne :-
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

; "nn.ns" in the strip's room field (STRIP_NOROOM): LOADT / 100 seconds, one decimal
SHOWTIME:
        lda #<STRIP_ROOMX
        ldx #>STRIP_ROOMX
        jsr SETTX
        lda LOADT
        sta T0
        lda LOADT+1
        sta T1
        jsr DIV10               ; tenths
        jsr DIV10               ; whole seconds in T1:T0, tenth in A
        pha
        lda T1
        beq :+
        lda #99
        bne :++
:       lda T0
        cmp #100
        bcc :+
        lda #99
:       FARCALL PUTNUM
        lda #'.'
        jsr HAL_PUTCH
        pla
        ora #'0'
        jsr HAL_PUTCH
        lda #'s'
        jmp HAL_PUTCH

; T1:T0 /= 10, A = remainder
DIV10:  ldx #16
        lda #0
:       asl T0
        rol T1
        rol
        cmp #10
        bcc :+
        sbc #10
        inc T0
:       dex
        bne :--
        rts

HAL_PAGE:
        rts

; clean room changed (grease spill line): prototype - both views drawn again
HAL_REFRESH:
        lda #$FF
        sta VIEWX
        sta VIEWX+1
        rts

; ===================================================================== view
; core CAMX/CAMY = wanted view.  SHOWN's view differs: flip to the hidden buffer if it
; has the view already, else start redrawing the hidden buffer
VIEWMGR:
        lda PENDFLIP
        ora RD_ACT
        bne @rts
        ldx SHOWN
        lda CAMX
        cmp VIEWX,x
        bne @need
        lda CAMY
        cmp VIEWY,x
        beq @rts
@need:  txa
        eor #1
        tax
        lda CAMX
        cmp VIEWX,x
        bne @start
        lda CAMY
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
        lda CAMY
        sta RD_Y
        sta VIEWY,x
        lda #0
        sta RD_COL
        lda #1
        sta RD_ACT
        rts

; one window column of the redraw: room cells (RD_X + col, RD_Y + 1..24) -> bitmap
; cell rows 1-24.  After column 39: queue the flip with the sprites for that view.
SLICE:
        lda RD_ACT
        bne :+
        rts
:       lda RD_X
        clc
        adc RD_COL
        tax
        lda RD_Y                ; source = column + (RD_Y+1)*8
        clc
        adc #1
        sta T0
        lda #0
        asl T0
        rol
        asl T0
        rol
        asl T0
        rol
        sta T1
        clc
        lda VCOLLO,x
        adc T0
        sta SRCP
        lda VCOLHI,x
        adc T1
        sta SRCP+1
        lda RD_COL              ; destination = bitmap + 320 + col*8
        asl
        asl
        sta DSTP
        lda #0
        rol
        sta DSTP+1
        asl DSTP
        rol DSTP+1
        clc
        lda DSTP
        adc #<320
        sta DSTP
        ldx RD_BUF
        lda DSTP+1
        adc #>320
        adc BMHI,x
        sta DSTP+1
        ldy #0                  ; Y runs 0-191 through the source column; DSTP moves
        ldx #24                 ;   by 320-8 per cell so (DSTP),Y lands in that cell
@cell:  .repeat 8
        lda (SRCP),y
        sta (DSTP),y
        iny
        .endrepeat
        clc
        lda DSTP
        adc #<312
        sta DSTP
        lda DSTP+1
        adc #>312
        sta DSTP+1
        dex
        bne @cell
        inc RD_COL
        lda RD_COL
        cmp #40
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

; strip text changed: add the build time, copy the image into cell row 0 of both
; bitmaps (the strip does not depend on the view)
STRIPCOPY:
        lda STRIPVER
        cmp SVERDONE
        beq @rts
        sta SVERDONE
        jsr SHOWTIME            ; prototype: last room build time stays in the strip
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
:       sta T0                  ; T1:T0 = view x * 8
        lda #0
        asl T0
        rol
        asl T0
        rol
        asl T0
        rol
        sta T1
        sec                     ; SPT = GX - view x*8 + 24
        lda GX
        sbc T0
        sta SPT
        lda GX+1
        sbc T1
        sta SPT+1
        clc
        lda SPT
        adc #24
        sta SPT
        bcc :+
        inc SPT+1
:       ldx #0                  ; sprites 0, 2, 4 at SPT; 1, 3, 5 at SPT+24
        jsr SETX
        ldx #2
        jsr SETX
        ldx #4
        jsr SETX
        clc
        lda SPT
        adc #24
        sta SPT
        bcc :+
        inc SPT+1
:       ldx #1
        jsr SETX
        ldx #3
        jsr SETX
        ldx #5
        jsr SETX
        ldx SHOWN               ; T1:T0 = view y * 8
        lda VIEWY,x
        sta T0
        lda #0
        asl T0
        rol
        asl T0
        rol
        asl T0
        rol
        sta T1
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
        jsr SETY
        ldy #5
        jsr YSET5
        lda #3                  ; band and floating score (sprites 6, 7)
        jsr OBJCALL
        lda #1
        sta NEWSPR
        rts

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
        cmp #100                ; 32-131 (font.py FIRST..LAST)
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
.include "rooms.s"
.include "logic.s"
.include "camera.s"
.include "glider.s"
.include "pickups.s"
.include "cycles.s"
.include "anim.s"
.include "lzsa2.s"
.include "objects.s"
.include "burn.s"
.include "mirror.s"
PLAYERNAME = $02A7              ; playerName for the high scores (length, 24): KERNAL-free RAM, kept all session
.include "ovl.s"

.segment "RODATA"
FONTD:  .incbin "FONT"          ; build/data/FONT (tools/font.py): rows, then widths
FONTW = FONTD + 800

; sprite data: loaded with the program at $3100 (where the room goes), copied by START
; to $D000 (RAM under the I/O area) - link.cfg SPRSRC
.segment "SPRSRC"
SPRDATA: .incbin "SPRITES"      ; build/c64/SPRITES (tools/c64_assets.py)

; the burning glider's sprites (LZSA2, tools/c64_assets.py BURNSPR): RAM under the I/O area after the object code
.segment "BURNSRC"
BURNSPR: .incbin "BURNSPR"
