; ===================================================================== the mirror (C64)
; G-PlayActive.p DrawScene: when the room has a mirror, the glider's picture glideRct[srcNum] is
; CopyMask'ed 16 px left and 32 px up of the glider, clipped to the mirror (SetClip(mirrorRgn): the
; mirror object's rectangle inset 5 = core MIRL / MIRT / MIRR / MIRB); the 'other' page gets the clean
; room back where it was.  Not while burning (srcNum 24-27: those pictures are only in BURNBUF).
; The glider is hardware sprites here, so the reflection is drawn in software into the bitmap, clipped
; to the mirror pixel by pixel (the BBC clips to whole byte columns; this follows the Mac).
;
; Each update, for the bitmap being worked on (OB_BUF, from OB_DRAW: all RAM, $01 = $34):
;   1. put the clean room back where this bitmap's reflection was (its own record: column, lines);
;   2. draw the new one: 7 byte columns x up to 20 lines, (clean AND keep) OR data, where keep / data come
;      from MIRCACHE: the picture shifted to the pixel shift it is at (srcNum * 8 + shift is the cache's key; built
;      from the glider image in SPRTMP - sprites: black left, black right, white left, white right, 3 bytes a line
;      - when the key changes: a room with a mirror had room for one shift only, 2026-12-01, so that the window
;      has space for the rest).  A column partly outside the mirror is clipped on the way (MIRCOLM).
; A freshly redrawn bitmap (OBJMAIN 1) still has its old record: restoring the clean room there is harmless.
;
; Lives in the room file (platform.inc MIRWIN; tools/c64_assets.py puts it, MIRCOLM and the cache space into
; the files of rooms with a mirror; the vent markers' code has the same place in the other rooms).

.macpack longbranch
CACHE_SZ = 7 * 40               ; 7 columns of 20 keep bytes, then 20 data bytes (one picture at one shift)

.segment "MIRWIN"
.macro CPV d, s                 ; d := s (16 bit, variables in the V block)
        ldx #d - V
        ldy #s - V
        jsr CP16
.endmacro
.macro MAXV d, s                ; d := max(d, s) (signed)
        ldx #d - V
        ldy #s - V
        jsr MAX16
.endmacro
.macro MINV d, s                ; d := min(d, s)
        ldx #d - V
        ldy #s - V
        jsr MIN16
.endmacro

MIRDRAW:
        jsr OB_VIEW             ; OB_VX, OB_VY8, the room lines OB_LO .. OB_HI this bitmap shows
        ldx #3                  ; local copies: those lines, the mirror's top and bottom
:       lda OB_LO,x
        sta VLO,x
        dex
        bpl :-
        lda MIRT
        sta VT
        lda MIRT+1
        sta VT+1
        lda MIRB
        sta VB
        lda MIRB+1
        sta VB+1
        jsr MNEW                ; the new reflection: NV, NBX, NP0 .. NP1 (the cache made ready)
        ldx OB_BUF              ; 1. the clean room back where the old one was and the new one will not be
        lda RV,x                ;    (the new one is drawn over every byte of its columns: transparent ones too)
        jeq @draw
        lda #0
        sta RV,x
        sta MMODE
        ldy #0                  ; (Y counts the differences from the new one)
        lda RBX,x
        sta OBX
        cmp NBX
        beq :+
        iny
:       lda RL0L,x
        sta OP0
        cmp NP0
        beq :+
        iny
:       lda RL0H,x
        sta OP0+1
        cmp NP0+1
        beq :+
        iny
:       lda RL1L,x
        sta OP1
        cmp NP1
        beq :+
        iny
:       lda RL1H,x
        sta OP1+1
        cmp NP1+1
        beq :+
        iny
:       tya
        beq @same
        CPV S0, OP0             ; the old columns the new one does not cover: all their lines
        CPV S1, OP1
        lda #0
        jsr MPASS
        CPV S0, OP0             ; the ones it covers: above it ...
        CPV S1, OP1
        MINV S1, NP0
        lda #1
        jsr MPASS
        CPV S0, OP0             ; ... and below it
        CPV S1, OP1
        MAXV S0, NP1
        lda #1
        jsr MPASS
@same:
@draw:  lda NV                  ; 2. the new one
        bne :+
        rts
:       ldx OB_BUF              ; (remembered for next time)
        lda #1
        sta RV,x
        sta MMODE
        lda NBX
        sta RBX,x
        sta OBX
        lda NP0
        sta RL0L,x
        lda NP0+1
        sta RL0H,x
        lda NP1
        sta RL1L,x
        lda NP1+1
        sta RL1H,x
        CPV S0, NP0
        CPV S1, NP1
        lda #0                  ; (NV = 0 for MPASS: every column)
        sta NV
        jsr MPASS
        lda #1
        sta NV
        rts

; lines S0 .. S1 - 1 cut to the window (once for all the columns), then the 7 columns from OBX that are (A = 1)
; or are not (A = 0) columns of the new reflection: restore (MMODE 0) or draw (1)
MPASS:  sta MWANT
        CPV Q0, S0              ; Q0 = max(S0, LO), Q1 = min(S1, HI)
        MAXV Q0, VLO
        CPV Q1, S1
        MINV Q1, VHI
        sec                     ; MN = Q1 - Q0 lines (none if <= 0)
        lda Q1
        sbc Q0
        sta MN
        lda Q1+1
        sbc Q0+1
        bne @rts                ; (negative; never more than 20)
        lda MN
        beq @rts
        sec                     ; window line of Q0 (8 .. 199): cell row, line in the cell
        lda Q0
        sbc OB_VY8
        pha
        lsr
        lsr
        lsr
        sta MCR
        pla
        and #7
        sta MY0
        sec                     ; the first picture line: Q0 - MSY (drawing only)
        lda Q0
        sbc MSY
        sta MK0
        lda #0
        sta MC
@c:     clc
        lda OBX
        adc MC
        sta MCOL                ; room byte column (signed)
        ldx #0                  ; a column of the new one?
        lda NV
        beq :+
        lda MCOL
        sec
        sbc NBX
        cmp #7
        bcs :+
        inx
:       cpx MWANT
        bne @n
        clc
        lda MCOL
        adc #8
        tax
        lda MIRCOLM,x
        beq @n                  ; outside the mirror (so also outside the room)
        sta MCLIP
        lda MCOL
        sec
        sbc OB_VX
        bmi @n
        cmp #40
        bcs @n
        sta MWC
        jsr MCOL1
@n:     inc MC
        lda MC
        cmp #7
        bne @c
@rts:   rts

; the new reflection -> NV = 1 if there is one: NBX (byte column), MS (pixel shift), MSY (top), its lines inside
; the mirror NP0 .. NP1 - 1; the cache holds the picture at shift MS
MNEW:   lda #0
        sta NV
        lda SRCNUM
        cmp #10
        jcs @out
        sec                     ; MX = GX - 16: its pixel shift, its byte column
        lda GX
        sbc #16
        sta MX
        lda GX+1
        sbc #0
        sta MX+1
        lda MX
        and #7
        sta MS
        ldy #3
:       lda MX+1
        cmp #$80
        ror MX+1
        ror MX
        dey
        bne :-
        clc                     ; byte column + 8 must be 0 .. 71 (MIRCOLM covers columns -8 .. 71 + 6)
        lda MX
        sta NBX
        adc #8
        tax
        lda MX+1
        adc #0
        bne @out
        cpx #72
        bcs @out
        sec                     ; MSY = GY - 32; lines NP0 = max(MSY, MIRT) .. NP1 = min(MSY + 20, MIRB)
        lda GY
        sbc #32
        sta MSY
        lda GY+1
        sbc #0
        sta MSY+1
        clc
        lda MSY
        adc #20
        sta NP1
        lda MSY+1
        adc #0
        sta NP1+1
        CPV NP0, MSY
        MAXV NP0, VT
        MINV NP1, VB
        LT16 NP0, NP1           ; nothing inside the mirror
        bpl @out
        lda SRCNUM              ; the cache holds one picture at one shift: the key srcNum * 8 + shift
        asl
        asl
        asl
        ora MS
        cmp CKEY
        beq :+
        jsr MBUILD
:       lda #1
        sta NV
@out:   rts

; 16-bit helpers on the V block: X = destination, Y = source (offsets)
MAX16:  lda V,x                 ; d < s: d := s
        cmp V,y
        lda V+1,x
        sbc V+1,y
        bvc :+
        eor #$80
:       bmi CP16
        rts
MIN16:  lda V,y                 ; s < d: d := s
        cmp V,x
        lda V+1,y
        sbc V+1,x
        bvc :+
        eor #$80
:       bmi CP16
        rts
CP16:   lda V,y
        sta V,x
        lda V+1,y
        sta V+1,x
        rts

; one column: MCOL (room), MWC (window), MN lines from Q0 (window cell row MCR, line MY0), clip MCLIP
MCOL1:
        ldx MCR                 ; DSTP = bitmap + cell row * 320 + window column * 8
        lda ROWOFFLO,x
        sta DSTP
        lda ROWOFFHI,x
        ldx OB_BUF
        clc
        adc BMHI,x
        sta DSTP+1
        lda MWC
        asl
        asl
        asl
        bcc :+
        inc DSTP+1
:       clc
        adc DSTP
        sta DSTP
        bcc :+
        inc DSTP+1
:       ldx MCOL                ; the clean room: the cell of the column at line Q0 (the next cell down is 512 on)
        lda Q0
        ldy Q0+1
        jsr CELLP
        lda DP
        sta @l+1
        sta @rl+1
        lda DP+1
        sta @l+2
        sta @rl+2
        lda MMODE
        bne :+
        jmp @restore
:       clc                     ; keep / data: MIRCACHE (the one shift) + column * 40 + first line
        lda #<MIRCACHE
        ldy MC
        adc COL40,y
        sta T0
        lda #>MIRCACHE
        adc #0
        sta T1
        clc
        lda T0
        adc MK0
        sta @k+1
        sta T0
        lda T1
        adc #0
        sta @k+2
        sta T1
        clc
        lda T0
        adc #20
        sta @d+1
        lda T1
        adc #0
        sta @d+2
        lda MCLIP
        cmp #$FF
        beq @go
        ldx #0                  ; a column at the mirror's side: clipped copies (keep OR NOT clip, data AND clip)
        eor #$FF
        sta MNCLIP
        lda @k+1                ; (read through the patched addresses)
        sta @ck+1
        lda @k+2
        sta @ck+2
        lda @d+1
        sta @cd+1
        lda @d+2
        sta @cd+2
:
@ck:    lda $FFFF,x
        ora MNCLIP
        sta MTK,x
@cd:    lda $FFFF,x
        and MCLIP
        sta MTD,x
        inx
        cpx MN
        bne :-
        lda #<MTK
        sta @k+1
        lda #>MTK
        sta @k+2
        lda #<MTD
        sta @d+1
        lda #>MTD
        sta @d+2
@go:    ldx #0                  ; X: line from Q0, Y: line in the cell
        lda MY0
        tay
        clc
        adc MN
        sta MLEND
@cell:  lda MLEND
        cmp #8
        bcc :+
        lda #8
:       sta @cp+1
@l:     lda $FFFF,y             ; (patched) the clean room's cell
@k:     and $FFFF,x             ; (patched) keep
@d:     ora $FFFF,x             ; (patched) data
        sta (DSTP),y
        inx
        iny
@cp:    cpy #8
        bne @l
        jsr MNEXT
        bcs :+
        inc @l+2                ; the clean room's next cell: 512 on
        inc @l+2
        jmp @cell
:       rts
@restore:
        ldx #0
        lda MY0
        tay
        clc
        adc MN
        sta MLEND
@rcell: lda MLEND
        cmp #8
        bcc :+
        lda #8
:       sta @rcp+1
@rl:    lda $FFFF,y             ; (patched) the clean room's cell
        sta (DSTP),y
        iny
@rcp:   cpy #8
        bne @rl
        jsr MNEXT
        bcs :+
        inc @rl+2
        inc @rl+2
        jmp @rcell
:       rts

; after a cell: C = 1 if the column is done, else the next cell row (DSTP + 320, Y = 0)
MNEXT:  lda MLEND
        sec
        sbc #8
        bcc @done
        beq @done
        sta MLEND
        clc
        lda DSTP
        adc #<320
        sta DSTP
        lda DSTP+1
        adc #>320
        sta DSTP+1
        ldy #0
        clc
        rts
@done:  sec
        rts

; MIRCACHE[MS] := glideRct[SRCNUM] shifted MS pixels right (keep = NOT mask, data = black)
MBUILD: lda SRCNUM
        asl
        asl
        asl
        ora MS
        sta CKEY
        lda SRCNUM
        cmp SPRKEY              ; SPRTMP must hold that image (not the turning / burning one)
        beq :+
        sta SPRKEY
        tax
        jsr UNSPR               ; ($01 stays $34: the caller's)
:       lda #<MIRCACHE          ; point the 14 stores at the cache's columns: keep 0, data 0, keep 1 ...
        sta SRC                 ;   20 bytes apart
        lda #>MIRCACHE
        sta SRC+1
        ldx #0
@op:    lda OPLO,x
        sta DP
        lda OPHI,x
        sta DP+1
        ldy #0
        lda SRC
        sta (DP),y
        iny
        lda SRC+1
        sta (DP),y
        clc
        lda SRC
        adc #20
        sta SRC
        bcc :+
        inc SRC+1
:       inx
        cpx #14
        bne @op
        ldx #0                  ; X: the line's first byte in a sprite (3 * line), Y: line
        ldy #0
MBLINE:  .repeat 3, I
        lda SPRTMP+I,x          ; black, glider pixels 8*I ..
        sta RB+I
        ora SPRTMP+128+I,x      ; | white = the mask
        sta RM+I
        lda SPRTMP+64+I,x       ; the right-hand sprite: pixels 24 + 8*I ..
        sta RB+3+I
        ora SPRTMP+192+I,x
        sta RM+3+I
        .endrepeat
        lda #0
        sta RB+6
        sta RM+6
        stx MXI
        ldx MS
        beq MBPUT
MBSH:    lsr RB
        .repeat 6, I
        ror RB+1+I
        .endrepeat
        lsr RM
        .repeat 6, I
        ror RM+1+I
        .endrepeat
        dex
        bne MBSH
MBPUT:   .repeat 7, C
        lda RM+C
        eor #$FF
.ident(.sprintf("MKS%d", C)):
        sta $FFFF,y
        lda RB+C
.ident(.sprintf("MDS%d", C)):
        sta $FFFF,y
        .endrepeat
        lda MXI
        clc
        adc #3
        tax
        iny
        cpy #20
        beq :+
        jmp MBLINE
:       rts

; the store instructions' operands
OPLO:   .repeat 7, C
        .byte <(.ident(.sprintf("MKS%d", C)) + 1), <(.ident(.sprintf("MDS%d", C)) + 1)
        .endrepeat
OPHI:   .repeat 7, C
        .byte >(.ident(.sprintf("MKS%d", C)) + 1), >(.ident(.sprintf("MDS%d", C)) + 1)
        .endrepeat
COL40:  .repeat 7, C
        .byte C * 40
        .endrepeat

; variables (loaded with the room file: a new room starts with no records and an empty cache)
RV:     .byte 0, 0              ; per bitmap: a reflection is drawn there
RBX:    .res 2                  ;   its byte column
RL0L:   .res 2                  ;   its lines RL0 .. RL1 - 1
RL0H:   .res 2
RL1L:   .res 2
RL1H:   .res 2
CKEY:   .byte $FF               ; the cache's picture: srcNum * 8 + shift

; scratch (RAM under the KERNAL after IOCODE3: this code only runs with all RAM paged in)
.segment "MIRBSS"
MX:     .res 2
MS:     .res 1
V:                              ; 16-bit line variables (MAX16 / MIN16 / CP16)
MSY:    .res 2                  ; the new reflection's top
NP0:    .res 2                  ; its lines inside the mirror
NP1:    .res 2
OP0:    .res 2                  ; the old one's
OP1:    .res 2
S0:     .res 2                  ; a column's lines (MSEG)
S1:     .res 2
Q0:     .res 2                  ; ... cut to the window
Q1:     .res 2
VT:     .res 2                  ; copies: MIRT, MIRB, OB_LO, OB_HI
VB:     .res 2
VLO:    .res 2
VHI:    .res 2
NBX:    .res 1
OBX:    .res 1
NV:     .res 1
MMODE:  .res 1
MWANT:  .res 1
MN:     .res 1
MCR:    .res 1
MY0:    .res 1
MK0:    .res 1
MC:     .res 1
MCOL:   .res 1
MWC:    .res 1
MCLIP:  .res 1
MNCLIP: .res 1
MLEND:  .res 1
MXI:    .res 1
RB:     .res 7                  ; a line, black
RM:     .res 7                  ; a line, mask
MTK:    .res 20                 ; a clipped column: keep
MTD:    .res 20                 ;   data

.segment "MIRWIN"
.assert MIRDRAW = MIRWIN, error, "objects.s calls MIRWIN: MIRDRAW must come first"
.assert MIRCACHE + CACHE_SZ <= MIRCOLM, error, "the mirror cache runs into MIRCOLM"
