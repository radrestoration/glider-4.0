; ===================================================================== camera (shared core)
; ===================================================================== camera
; horizontally: glider centre, 40 px look-ahead in the direction of travel (the C64: proportional);
; vertically: see CAMVERT (core.inc CAM_MARGIN); at most one cell per update either way
CAMERA:
        lda FORVEL
        beq @keep
        bmi :+
        lda #40
        sta BIAS
        lda #0
        sta BIAS+1
        beq @keep
:       lda #<-40
        sta BIAS
        lda #$FF
        sta BIAS+1
@keep:  jsr CAMTARGET
        cmp CAMX
        beq @ty
        bcc :+
        inc CAMX
        bne @ty
:       dec CAMX
@ty:    jsr CAMVERT
.ifdef CAM_VMODES               ; (the C64, to compare on the real machine - V cycles CAMVMODE: 0 the BBC's
        ldx CAMVMODE            ;   pan, 1 the pan at half speed, 2 straight to the target: each step there
        beq @pan                ;   is a full redraw, so a pan shows as jumps of a few cells)
        lda CAMTY
        dex
        beq @half
        sta CAMY
        rts
@half:  lda CAMTOG
        eor #1
        sta CAMTOG
        bne @pan
        rts
@pan:
.endif
        lda CAMTY
        cmp CAMY
        beq @done
        bcc :+
        inc CAMY
        rts
:       dec CAMY
@done:  rts

; A = target CAMX, X = target CAMY
.ifdef CAM_PROPORTIONAL
; C64: the view position is proportional to the glider's, so the camera crosses its
; 64-WIN_COLS cells while the glider crosses the room (it needs a full redraw per cell)
CAM_KX = ((64-WIN_COLS)*1024 + 512-48-1) / (512-48)
CAMTARGET:
        lda GX+1                ; tx = GX * KX / 1024 (cells), 0 if GX < 0
        bpl :+
        lda #0
        beq @xs
:       sta T1
        lda GX
        sta T0
        lda #CAM_KX
        jsr MULSH10
        cmp #64-WIN_COLS
        bcc @xs
        lda #64-WIN_COLS
@xs:    rts

; T1:T0 (0..32767) * A >> 10 -> A (bits 10-17 of the product)
MULSH10:
        sta MULF
        lda #0
        sta MULP
        sta MULP+1
        sta MULP+2
        sta MULM+2
        lda T0
        sta MULM
        lda T1
        sta MULM+1
        ldx #8
@b:     lsr MULF
        bcc :+
        clc
        lda MULP
        adc MULM
        sta MULP
        lda MULP+1
        adc MULM+1
        sta MULP+1
        lda MULP+2
        adc MULM+2
        sta MULP+2
:       asl MULM
        rol MULM+1
        rol MULM+2
        dex
        bne @b
        lda MULP+2
        lsr
        ror MULP+1
        lsr
        ror MULP+1
        lda MULP+1
        rts
.else
CAMTARGET:
        clc                     ; tx = GX + 24 - WIN_COLS*4 + BIAS
        lda GX
        adc BIAS
        sta T0
        lda GX+1
        adc BIAS+1
        sta T1
        sec
        lda T0
        sbc #WIN_COLS*4-24
        sta T0
        lda T1
        sbc #0
        sta T1
        bmi @x0
        lsr T1
        ror T0
        lsr T1
        ror T0
        lsr T1
        ror T0
        lda T0
        cmp #64-WIN_COLS
        bcc @xs
        lda #64-WIN_COLS
        bne @xs
@x0:    lda #0
@xs:    rts
.endif

; ---------------------------------------------------------------- vertical (user 2026-11-26)
; The camera stays where it is until the glider, moving down, passes 3/5 of the way down the window:
; then it heads (CAMTY) as far down as it goes while the glider stays CAM_MARGIN lines below the
; window's top - the floor, unless the window is too short for that (the C64's).  Likewise moving up
; past 3/5 of the way up: as far up as it goes with the glider CAM_MARGIN lines above the bottom.
; Within 8 lines of either edge it goes that way whichever way the glider moves.
CAM_VH  = (WIN_ROWS-1)*8        ; room lines in the window (below the strip)
CAM_YMAX = 43-WIN_ROWS
CAMVERT:                        ; (which way the glider goes: LIFT, liftAmount, + down)
        lda CAMY                ; T1:T0 = the glider's centre in the window = GY + 10 - (CAMY * 8 + 8)
        asl
        asl
        asl
        sta T2
        sec
        lda GY
        sbc T2
        sta T0
        lda GY+1
        sbc #0
        sta T1
        clc
        lda T0
        adc #2
        sta T0
        bcc :+
        inc T1
:       lda T1                  ; down?
        bmi @up                 ; (above the window)
        bne CAMDOWN             ; (below it)
        lda T0
        cmp #CAM_VH-8
        bcs CAMDOWN             ; at the bottom edge
        cmp #CAM_VH*3/5
        bcc @up
        lda LIFT                ; past 3/5 going down
        bmi @rts
        bne CAMDOWN
        rts
@up:    lda T1
        bmi @goup               ; above the window
        lda T0
        cmp #8
        bcc @goup               ; at the top edge
        cmp #CAM_VH*2/5
        bcs @rts
        lda LIFT                ; past 3/5 going up
        bpl @rts
@goup:  clc                     ; CAMTY = (GY + 20 + CAM_MARGIN - 8 - VH + 7) / 8, 0 .. YMAX
        lda GY
        adc #<(20+CAM_MARGIN-8+7-CAM_VH)
        sta T0
        lda GY+1
        adc #>(20+CAM_MARGIN-8+7-CAM_VH)
        bmi CAMZERO
        bpl CAMDIV
@rts:   rts
; CAMTY = (GY - CAM_MARGIN - 8) / 8, 0 .. YMAX: as far down as the glider stays CAM_MARGIN below the top
CAMDOWN:
        sec
        lda GY
        sbc #CAM_MARGIN+8
        sta T0
        lda GY+1
        sbc #0
        bmi CAMZERO
CAMDIV: lsr
        ror T0
        lsr
        ror T0
        lsr
        ror T0
        lda T0
        cmp #CAM_YMAX
        bcc :+
        lda #CAM_YMAX
:       sta CAMTY
        rts
CAMZERO:
        lda #0
        sta CAMTY
        rts

; after a room change: camera straight onto the glider
CAMSNAP:
        lda #0
        sta BIAS+1
        lda #40
        ldx ISRIGHT
        bne :+
        lda #<-40
        dec BIAS+1
:       sta BIAS
        jsr CAMTARGET
        sta CAMX
        jsr CAMDOWN             ; vertically: looking down (the glider mostly falls), as far as it can
                                ;   go with the glider CAM_MARGIN below the window's top
        lda CAMTY
        sta CAMY
        rts

