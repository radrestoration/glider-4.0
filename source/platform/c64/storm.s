; ===================================================================== the windows' lightning (C64)
; The Mac (G-PlayActive.p MonitorStorm / DrawFlipScene, G-PlayUtils.p FrameWindow), B&W: in a room with a window,
; every Randomize(300) ticks (the first 120 + Randomize(120) after the room is set up) one of three bolts is XORed
; onto the screen in phases 1, 2 and 3 (on, off, on), phase 4 fills the panes black, then the thunder and the next
; is scheduled (the BBC: far7.s).  Here: STORM (core LOGICEND's STORMTICK, once an update, through STORMV) keeps the
; phases; phases 1 and 3 set the bolt's pixels white in both bitmaps, where each one's view shows them; 2 and 4 put
; the (black) panes back from the clean room (HAL_REFRESH).  The bolts are made by tools/c64_storm.py (seeded per
; room: the same three on every visit) and come with the code in the room's file: lines of the panes' union, one
; run each (the data block tools/c64_assets.py puts wherever the window has room for it: STHSRC's operand points at
; it, STINIT copies its 10 header bytes to STH).  Code: the play-time window of a room with a window, at LIGHTWIN
; (link.cfg LIGHTMEM; tools/c64_assets.py puts it into those rooms' files only).
; STORMFLAG (core CYINIT, A = the room has a window) -> HASWIN; STORMSTART (the end of CYINIT, in the build window):
; STORMV := jmp STORM (and STINIT) or rts.

BP      = SRCP                  ; (main's pointers: free while an update runs)

.segment "BUILDWIN"
STORMSET:
        lda #$60                ; rts
        ldx HASWIN
        beq :+
        jsr STINIT
        lda #$4C                ; jmp STORM
:       sta STORMV
        lda #<STORM
        sta STORMV+1
        lda #>STORM
        sta STORMV+2
        rts

.segment "LIGHTWIN"
; the room set up: no flash; the bolt and the first flash's time (FrameWindow: 120 + Randomize(120) ticks on)
STINIT: ldy #9                  ; the bolts' header: left, top (words), lines, the panes' cells
STHSRC: lda $FFFF,y             ; (the operand: patched by tools/c64_assets.py)
        sta STH,y
        dey
        bpl STHSRC
        clc                     ; the runs follow the header
        lda STHSRC+1
        adc #10
        sta STRUNS
        lda STHSRC+2
        adc #0
        sta STRUNS+1
        lda #0
        sta STPH
        lda #3
        jsr RANDOMIZE
        sta WHICH
        lda #120
        jsr RANDOMIZE
        clc
        adc #120
        ldx #0
        bcc STSET
        inx
; A / X = ticks from now: the next flash
STSET:  clc
        adc GTICK
        sta STWT
        txa
        adc GTICK+1
        sta STWT+1
STRTS:  rts

; MonitorStorm + DrawFlipScene, once an update
STORM:  lda ROOMON              ; (not while the room is coming in)
        beq STRTS
        lda STPH
        bne @ph
        sec                     ; waiting: TickCount > whatTime -> phase 1 (the 16-bit difference's sign)
        lda STWT
        sbc GTICK
        lda STWT+1
        sbc GTICK+1
        bpl STRTS
        inc STPH
        jmp DRAWB
@ph:    cmp #4
        bcs @end
        inc STPH
        lda STPH
        cmp #3
        beq DRAWB               ; 3: on
        lda STH+5            ; 2, 4: the panes from the clean room, both bitmaps
        sta CC_COL
        lda STH+6
        sta SW
        lda STH+7
        sta Y16
        lda STH+8
        sta Y16+1
        lda STH+9
        sta SH
        jmp HAL_REFRESH
@end:   lda #0                  ; whatPhase > 3: 0, another bolt, Randomize(300) ticks, the thunder
        sta STPH
        lda #3
        jsr RANDOMIZE
        sta WHICH
        lda #150                ; Randomize(300) = 2 x Randomize(150) + Randomize(2)
        jsr RANDOMIZE
        sta STB
        lda #2
        jsr RANDOMIZE
        lsr a
        rol STB
        lda #0
        rol a
        tax
        lda STB
        jsr STSET
        SOUND 17                ; Thunder
        rts

; the bolt WHICH, white, into both bitmaps
DRAWB:  lda STRUNS              ; BP = its runs: STRUNS + WHICH * lines * 2
        sta BP
        lda STRUNS+1
        sta BP+1
        ldx WHICH
        beq @go
:       lda STH+4
        asl a
        php
        clc
        adc BP
        sta BP
        lda BP+1
        adc #0
        plp
        adc #0
        sta BP+1
        dex
        bne :-
@go:    lda #$35                ; (bitmap B is under the KERNAL: read with it switched out; IRQRAM)
        sta $01
        lda STH+2            ; SY = the union's top line
        sta SY
        lda STH+3
        sta SY+1
        lda #0
        sta STROW
@r:     ldy #1
        lda (BP),y              ; pixels (0: none on this line), bit 7: bit 8 of the run's x
        and #$7F
        beq @next
        sec                     ; SX0 = left + x, SX1 = SX0 + pixels - 1
        sbc #1
        sta SX1
        lda (BP),y
        and #$80
        asl a                   ; C = bit 8
        lda #0
        rol a
        sta SX0+1
        dey
        lda (BP),y
        clc
        adc STH
        sta SX0
        lda STH+1
        adc SX0+1
        sta SX0+1
        clc
        lda SX0
        adc SX1
        sta SX1
        lda SX0+1
        adc #0
        sta SX1+1
        ldx #1
        jsr SPANB
        ldx #0
        jsr SPANB
@next:  clc
        lda BP
        adc #2
        sta BP
        bcc :+
        inc BP+1
:       inc SY
        bne :+
        inc SY+1
:       inc STROW
        lda STROW
        cmp STH+4
        bne @r
        lda #$36
        sta $01
        rts

; X = buffer: room line SY, pixels SX0 .. SX1 -> white, where the buffer's view shows them
SPANB:  lda VIEWX,x
        bpl @go                 ; ($FF: nothing drawn there)
@out:   rts
@go:
        asl a                   ; T0:T1 = the view's left pixel
        asl a
        asl a
        sta T0
        lda #0
        rol a
        sta T1
        lda SY+1                ; window row = SY div 8 - VIEWY: 1-24
        lsr a
        lda SY
        ror a
        lsr a
        lsr a
        sec
        sbc VIEWY,x
        sta T2
        sec
        sbc #1
        cmp #24
        bcs @out
        sec                     ; screen pixels: SX - T; the span clipped to 0 .. 319
        lda SX0
        sbc T0
        sta SXL
        lda SX0+1
        sbc T1
        sta SXH
        sec
        lda SX1
        sbc T0
        sta T5
        lda SX1+1
        sbc T1
        sta T6
        bmi @out                ; ends left of the screen
        lda SXH
        bpl :+
        lda #0                  ; starts left of it: from 0
        sta SXL
        sta SXH
:       lda SXH
        cmp #>320
        bcc :+
        lda SXL
        cmp #<320
        bcs @out                ; starts right of it
:       lda T6
        cmp #>320
        bcc :+
        lda T5
        cmp #<320
        bcc :+
        lda #<319
        sta T5
        lda #>319
        sta T6
:       lda T2                  ; DSTP = the row's line: page + w + w / 4, (w & 3) * 64 + line, + first byte * 8
        lsr a
        lsr a
        clc
        adc T2
        adc BMHI,x
        sta DSTP+1
        lda T2
        and #3
        lsr a
        ror a
        ror a
        sta DSTP
        lda SY
        and #7
        ora DSTP
        sta DSTP
        lda SXL
        and #$F8
        clc
        adc DSTP
        sta DSTP
        lda SXH
        adc DSTP+1
        sta DSTP+1
        lda SXL                  ; T0 = cells: (T5 div 8) - (SXL div 8); masks
        lsr SXH
        ror a
        lsr a
        lsr a
        sta T0
        lda T5
        lsr T6
        ror a
        lsr a
        lsr a
        sec
        sbc T0
        sta T0
        lda SXL
        and #7
        tay
        lda RMASK,y             ; (core rooms.s: the pixels from x & 7 on)
        sta T1                  ; the first byte's bits
        lda T5
        and #7
        tay
        lda LMASK,y             ; (the pixels up to x & 7)
        sta T2                  ; the last byte's
        ldy #0
        lda T0
        bne @first
        lda T1                  ; one byte
        and T2
        jmp @last
@first: lda T1
        eor #$FF
        and (DSTP),y
        sta (DSTP),y
@mid:   tya
        clc
        adc #8
        tay
        dec T0
        beq :+
        lda #0
        sta (DSTP),y
        beq @mid
:       lda T2
@last:  eor #$FF
        and (DSTP),y
        sta (DSTP),y
@rts:   rts

STPH:   .byte 0                 ; 0 waiting, 1-4 flashing (the window's own state: fresh with every room file)
STWT:   .word 0                 ; GTICK of the next flash
STB:    .byte 0
WHICH:  .byte 0
STROW:     .byte 0
SY:     .word 0
SX0:    .word 0
SX1:    .word 0
SXL:    .byte 0                 ; SPANB: the screen x of the span's start
SXH:    .byte 0
; tools/c64_storm.py: left, top (words), lines, the panes' cells (column, cells, line (word), lines), then the three
; bolts' runs (x - left: 9 bits, pixels: 2 bytes a line, bit 7 of the second one = bit 8 of x) - the data block
STH:    .res 10                 ; its header, copied by STINIT
STRUNS: .res 2                  ; the runs' address
.code
