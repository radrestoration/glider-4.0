; ===================================================================== software objects (C64)
; The cycle objects (candle flames, outlets, grease, drips, toast, ball, fish) are drawn into the
; bitmaps in software, like the BBC's: they come from core cycles.s (DR_FRAME / DR_XL .. DR_CBH),
; their pictures are the room's pre-shifted keep / data columns that tools/c64_assets.py left in the
; load buffer ($8D80-$9FFF, the room file's play-time window; platform.inc ROOMSPERFILE).  Hazards
; never move sideways, so nothing is shifted at run time.
;
; The code runs from RAM under the I/O area ($DB00-$DFFF) with $01 = $34: OBJCALL (resident) switches
; to it and back.  The raster IRQ works in both configurations (main.s IRQRAM).
;
; Each update the objects are put right in the shown bitmap: the old pictures are restored from the clean
; room, the new ones composited from it ((clean AND keep) OR data); each bitmap has its own erase list.
; When a bitmap has been redrawn for a new view (SLICE), the objects go in it just before it is shown.
;   OBJMAIN A = 0: update the shown bitmap   1: draw into RD_BUF (just redrawn)   2: new room
EL_MAX = 20                     ; per bitmap (the most a room draws in The House / The House 2 is 14 + the band)

.segment "BSS"
EL_N:   .res 2                  ; objects drawn in each bitmap
EL_IMG: .res 2*EL_MAX
EL_BX:  .res 2*EL_MAX           ; first byte column (signed)
EL_YL:  .res 2*EL_MAX           ; top line (room, 16 bit)
EL_YH:  .res 2*EL_MAX
IOSAVE: .res 1
OB_BUF: .res 1                  ; bitmap being worked on
OB_MODE: .res 1                 ; 0 restore, 1 draw
OB_IMG: .res 1
OB_SBX: .res 1                  ; first byte column of the picture (signed)
OB_SY:  .res 2                  ; picture top (room line)
OB_W:   .res 1                  ; picture width in byte columns
OB_CB:  .res 2                  ; the column bytes, current column
OB_I:   .res 1                  ; column
OB_TOP: .res 1
OB_CNT: .res 1
OB_WC:  .res 1                  ; window byte column 0-39
OB_Y0:  .res 2
OB_LO:  .res 2                  ; room lines that may be drawn: the window, and the clip
OB_HI:  .res 2
OB_F:   .res 2
OB_E:   .res 2
OB_N:   .res 1
OB_SK:  .res 1
OB_VX:  .res 1
OB_VY8: .res 2
OB_LEND: .res 1
OB_SLOT: .res 1
OB_EI:  .res 1
OB_CT:  .res 2                  ; the toast's clip
OB_CBT: .res 2
OB_SI:  .res 1                  ; sprites 6 (band), 7 (floating score)
OB_PY:  .res 2
OB_VX8: .res 2
OB_BMK: .res 1
OB_FMK: .res 1
OB_FX:  .res 1
OB_FC:  .res 1
OB_FR:  .res 1
OB_TMP: .res 1
SLOT6A = $8740                  ; sprite data in both VIC banks, pointers $1D / $1E and $16 / $17
SLOT7A = $8780
SLOT6B = $C580
SLOT7B = $C5C0

.macro LT16 lhs, rhs            ; N = 1 if lhs < rhs (signed 16 bit)
        lda lhs
        cmp rhs
        lda lhs+1
        sbc rhs+1
        bvc :+
        eor #$80
:
.endmacro

.segment "IOCODE"
OBJMAIN:
        cmp #2
        beq OB_INIT
        cmp #3
        bne :+
        jmp OB_SPR
:
        cmp #1
        beq @full
        ldx SHOWN               ; 0: erase and redraw in the shown bitmap
        lda VIEWX,x
        cmp #$FF
        beq @rts                ; (being invalidated: a redraw is due)
        stx OB_BUF
        jsr OB_ERASE
        jsr OB_DRAW
        jmp OB_MARK
@full:  ldx RD_BUF              ; a fresh bitmap: nothing is in it
        stx OB_BUF
        lda #0
        sta EL_N,x
        jsr OB_DRAW
        jmp OB_MARK
@rts:   rts

; the vent markers (marks.s: a window of the room file, none in a room with a mirror) over the bitmap OB_BUF
OB_MARK: lda MIRROR
        bne :+
        jmp MARKWIN
:       rts

; a new room: no objects drawn, the picture tables from the cycle block's platform offset
OB_INIT:
        lda #0
        ldy #127
:       sta SLOT6A,y            ; the band's and the score's sprites empty
        sta SLOT6B,y
        dey
        bpl :-
        lda #$FF
        sta OB_BMK
        sta OB_FMK
        sta OB_BK
        sta SPRKEY              ; the build loaded over SPRTMP
        lda #$1D
        sta SCREEN_A+$3F8+6
        lda #$1E
        sta SCREEN_A+$3F8+7
        lda #$16
        sta SCREEN_B+$3F8+6
        lda #$17
        sta SCREEN_B+$3F8+7
        lda #0
        sta EL_N
        sta EL_N+1
        sta PICTAB
        sta PICTAB+1
        lda CYBLK+1
        beq @rts
        sta PTR+1
        lda CYBLK
        sta PTR
        ldy #1
        lda (PTR),y
        sta PICTAB
        iny
        lda (PTR),y
        sta PICTAB+1
@rts:   rts

; OB_BUF: the view of that bitmap -> OB_VX, OB_VY8, the room lines OB_LO .. OB_HI that show
OB_VIEW:
        ldx OB_BUF
        lda VIEWX,x
        sta OB_VX
        lda VIEWY,x
        sta OB_LO
        lda #0
        asl OB_LO
        rol
        asl OB_LO
        rol
        asl OB_LO
        rol
        sta OB_VY8+1
        lda OB_LO
        sta OB_VY8
        clc                     ; lines VY8 + 8 .. VY8 + 200 (line 0-7 is the strip)
        adc #8
        sta OB_LO
        lda OB_VY8+1
        adc #0
        sta OB_LO+1
        clc
        lda OB_VY8
        adc #200
        sta OB_HI
        lda OB_VY8+1
        adc #0
        sta OB_HI+1
        rts

; restore what this bitmap has drawn in it
OB_ERASE:
        jsr OB_VIEW
        ldx OB_BUF
        lda EL_N,x
        beq @rts
        sta OB_SLOT             ; entries left
        lda #0
        sta OB_MODE
        lda ELBASE,x
        tax
@e:     lda EL_IMG,x
        sta OB_IMG
        lda EL_BX,x
        sta OB_SBX
        lda EL_YL,x
        sta OB_SY
        lda EL_YH,x
        sta OB_SY+1
        stx OB_EI               ; (OB_ONE does not keep X)
        jsr OB_ONE
        ldx OB_EI
        inx
        dec OB_SLOT
        bne @e
        ldx OB_BUF
        lda #0
        sta EL_N,x
@rts:   rts
ELBASE: .byte 0, EL_MAX

; draw every cycle object of the room into OB_BUF
OB_DRAW:
        lda MIRROR              ; the glider's reflection first (mirror.s, in the room file; a room with
        beq :+                  ;   a mirror need not have a picture table)
        jsr MIRWIN
:       jsr OB_VIEW
        lda PICTAB+1
        bne :+
        rts
:       lda #1
        sta OB_MODE
        lda #0
        sta OB_SLOT
@o:     ldx OB_SLOT
        cpx CY_N
        bne :+
        jmp OB_ENEMIES
:       lda DR_FRAME,x
        cmp #$FF
        bne :+
        jmp @next
:
        ldy OB_SLOT             ; the picture: CBASE[slot] + frame
        lda (PICTAB),y
        clc
        adc DR_FRAME,x
        sta OB_IMG
        lda DR_XL,x             ; SBX = x >> 3 (arithmetic)
        sta T0
        lda DR_XH,x
        sta T1
        ldy #3
:       lda T1
        cmp #$80
        ror T1
        ror T0
        dey
        bne :-
        lda T0
        sta OB_SBX
        lda DR_YL,x
        sta OB_SY
        lda DR_YH,x
        sta OB_SY+1
        jsr OB_VIEW             ; the window: OB_LO / OB_HI ...
        ldx OB_SLOT
        lda DR_CBH,x            ; ... less the toast's clip when it has one (no clip: $7FFF)
        cmp #$7F
        beq @noclip
        lda DR_CTL,x
        sta OB_CT
        lda DR_CTH,x
        sta OB_CT+1
        lda DR_CBL,x
        sta OB_CBT
        lda DR_CBH,x
        sta OB_CBT+1
        LT16 OB_LO, OB_CT       ; lo = max(lo, clip top)
        bpl :+
        lda OB_CT
        sta OB_LO
        lda OB_CT+1
        sta OB_LO+1
:       LT16 OB_CBT, OB_HI      ; hi = min(hi, clip bottom)
        bpl @noclip
        lda OB_CBT
        sta OB_HI
        lda OB_CBT+1
        sta OB_HI+1
@noclip:
        jsr OB_ONE
        jsr OB_ADD
@next:  inc OB_SLOT
        jmp @o
@rts:   rts

; the enemies (anim.s: DA_FRAME / AN_X / AN_Y), after the cycle objects; their pictures follow the hazards' in the
; room's tables (CBASE[ANBASE_SLOT] + frame), each at the pixel shift it is always drawn at
ANBASE_SLOT = 14
OB_ENEMIES:
        lda AN_N
        bne :+
        jmp OB_SHRED
:       lda #0
        sta OB_SLOT
@e:     ldx OB_SLOT
        cpx AN_N
        bne :+
        jmp OB_SHRED
:       lda DA_FRAME,x
        cmp #$FF
        beq @n
        ldy #ANBASE_SLOT
        clc
        adc (PICTAB),y
        sta OB_IMG
        lda AN_XL,x             ; SBX = x >> 3 (arithmetic)
        sta T0
        lda AN_XH,x
        sta T1
        ldy #3
:       lda T1
        cmp #$80
        ror T1
        ror T0
        dey
        bne :-
        lda T0
        sta OB_SBX
        lda AN_YL,x
        sta OB_SY
        lda AN_YH,x
        sta OB_SY+1
        jsr OB_VIEW
        jsr OB_ONE
        jsr OB_ADD
@n:     inc OB_SLOT
        jmp @e

; remember what was drawn: image, column, top
OB_ADD: ldx OB_BUF
        lda EL_N,x
        cmp #EL_MAX
        bcs @rts
        pha
        inc EL_N,x
        lda ELBASE,x
        sta T2
        pla
        clc
        adc T2
        tax
        lda OB_IMG
        sta EL_IMG,x
        lda OB_SBX
        sta EL_BX,x
        lda OB_SY
        sta EL_YL,x
        lda OB_SY+1
        sta EL_YH,x
@rts:   rts

; OB_IMG at OB_SBX, OB_SY: restore (OB_MODE 0) or draw (1) its columns in bitmap OB_BUF
OB_ONE:
        lda OB_IMG
        asl
        asl
        clc
        adc #24                 ; CHDR entry: width, 0, address
        tay
        lda (PICTAB),y
        sta OB_W
        iny
        iny
        lda (PICTAB),y
        sta P2
        iny
        lda (PICTAB),y
        sta P2+1
        lda OB_W                ; the column bytes: after 2 * W descriptor bytes
        asl
        clc
        adc P2
        sta OB_CB
        lda P2+1
        adc #0
        sta OB_CB+1
        lda #0
        sta OB_I
@col:   lda OB_I
        asl
        tay
        lda (P2),y
        sta OB_TOP
        iny
        lda (P2),y
        sta OB_CNT
        bne :+
        jmp @adv                ; an empty column
:       clc                     ; the window column of byte column SBX + i
        lda OB_SBX
        adc OB_I
        sec
        sbc OB_VX
        bmi @skip
        cmp #40
        bcs @skip
        sta OB_WC
        jmp @inview
@skip:  jmp @adv
@inview:
        clc                     ; y0 = picture top + the column's first line
        lda OB_SY
        adc OB_TOP
        sta OB_Y0
        lda OB_SY+1
        adc #0
        sta OB_Y0+1
        LT16 OB_Y0, OB_LO       ; first line shown = max(y0, lo)
        bpl :+
        lda OB_LO
        sta OB_F
        lda OB_LO+1
        sta OB_F+1
        jmp :++
:       lda OB_Y0
        sta OB_F
        lda OB_Y0+1
        sta OB_F+1
:       clc                     ; end = min(y0 + count, hi)
        lda OB_Y0
        adc OB_CNT
        sta OB_E
        lda OB_Y0+1
        adc #0
        sta OB_E+1
        LT16 OB_E, OB_HI
        bmi :+
        lda OB_HI
        sta OB_E
        lda OB_HI+1
        sta OB_E+1
:       sec                     ; n = end - first lines (nothing if <= 0)
        lda OB_E
        sbc OB_F
        sta OB_N
        lda OB_E+1
        sbc OB_F+1
        bmi @skip2
        lda OB_N
        bne :+
@skip2: jmp @adv
:
        sec                     ; lines cut off the top of the column
        lda OB_F
        sbc OB_Y0
        sta OB_SK
        jsr OB_COL
@adv:   lda OB_CNT              ; the next column's bytes: + 2 * count
        asl
        clc
        adc OB_CB
        sta OB_CB
        bcc :+
        inc OB_CB+1
:       inc OB_I
        lda OB_I
        cmp OB_W
        beq :+
        jmp @col
:       rts

; one column: OB_F first line, OB_N lines, OB_SK cut off the top, window column OB_WC
OB_COL:
        sec                     ; window line of the first: F - VY8 (8-199)
        lda OB_F
        sbc OB_VY8
        pha
        lsr
        lsr
        lsr
        tax                     ; cell row 1-24
        pla
        and #7
        sta OB_LEND             ; (line in the cell, for now)
        lda ROWOFFLO,x          ; DSTP = bitmap + cell row * 320 + window column * 8
        sta DSTP
        lda ROWOFFHI,x
        sta DSTP+1
        ldx OB_BUF
        lda BMHI,x
        clc
        adc DSTP+1
        sta DSTP+1
        lda OB_WC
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
        lda DSTP
        adc T0
        sta DSTP
        lda DSTP+1
        adc T1
        sta DSTP+1
        clc                     ; the clean room: the cell of column SBX + i at the first line (cell rows: the next
        lda OB_SBX              ;   cell down is 512 on)
        adc OB_I
        tax
        lda OB_F
        ldy OB_F+1
        jsr CELLP
        lda DP
        sta @l+1
        sta @rl+1
        lda DP+1
        sta @l+2
        sta @rl+2
        clc                     ; keep bytes: column bytes + skipped lines; data: + count more
        lda OB_CB
        adc OB_SK
        sta @m+1
        tax
        lda OB_CB+1
        adc #0
        sta @m+2
        tay
        txa
        clc
        adc OB_CNT
        sta @d+1
        tya
        adc #0
        sta @d+2
        lda OB_LEND             ; Y = line in the first cell; LEND = Y + lines (the lines still to do)
        tay
        clc
        adc OB_N
        sta OB_LEND
        ldx #0
        lda OB_MODE
        beq @restore
@cell:  lda OB_LEND
        cmp #8
        bcc :+
        lda #8
:       sta @cp+1
@l:     lda $FFFF,y             ; (patched) the clean room's cell
@m:     and $FFFF,x             ; (patched) keep
@d:     ora $FFFF,x             ; (patched) data
        sta (DSTP),y
        inx
        iny
@cp:    cpy #8
        bne @l
        lda OB_LEND
        sec
        sbc #8
        bcc @rts
        beq @rts
        sta OB_LEND
        jsr OB_NEXT
        inc @l+2                ; the clean room's next cell: 512 on
        inc @l+2
        ldy #0
        jmp @cell
@restore:
@rcell: lda OB_LEND
        cmp #8
        bcc :+
        lda #8
:       sta @rcp+1
@rl:    lda $FFFF,y             ; (patched) the clean room's cell
        sta (DSTP),y
        iny
@rcp:   cpy #8
        bne @rl
        lda OB_LEND
        sec
        sbc #8
        bcc @rts
        beq @rts
        sta OB_LEND
        jsr OB_NEXT
        inc @rl+2
        inc @rl+2
        ldy #0
        jmp @rcell
@rts:   rts

OB_NEXT:
        clc
        lda DSTP
        adc #<320
        sta DSTP
        lda DSTP+1
        adc #>320
        sta DSTP+1
        rts

; cell row * 320
ROWOFFLO: .repeat 25, I
        .byte <(I*320)
        .endrepeat
ROWOFFHI: .repeat 25, I
        .byte >(I*320)
        .endrepeat

; ---------------------------------------------------------------- band and floating score
; Called by SPRPOS (every sprite update): the rubber band is sprite 6 (16 x 7, one of three phases), the
; floating score sprite 7 (up to 4 digits of the strip font, black).  They are positioned like the glider.
OB_SPR: lda SHOWN
        sta OB_BUF
        jsr OB_VIEW             ; OB_VX (cells), OB_VY8
        lda OB_VX
        sta OB_VX8
        lda #0
        asl OB_VX8
        rol
        asl OB_VX8
        rol
        asl OB_VX8
        rol
        sta OB_VX8+1
        jsr BURNHOOK            ; (burn.s) C=1: the burning glider took all the sprites
        bcc :+
        rts
:       lda BANDON
        bne :+
        jmp OB_FLT
:       lda BANDPH
        cmp OB_BMK
        beq @pos
        sta OB_BMK
        asl
        asl
        asl
        asl
        tax
        ldy #0
:       lda BANDIMG,x
        sta SLOT6A,y
        sta SLOT6B,y
        lda BANDIMG+1,x
        sta SLOT6A+1,y
        sta SLOT6B+1,y
        inx
        inx
        iny
        iny
        iny
        cpy #21
        bne :-
@pos:   lda BANDX
        sta SPT
        lda BANDX+1
        sta SPT+1
        lda BANDY
        sta OB_PY
        lda BANDY+1
        sta OB_PY+1
        ldx #6
        jsr OB_PLACE
        jmp OB_FLT

; (low RAM, the cassette buffer: IOCODE ran out of room under the I/O area)
.segment "IOCODE2"
OB_FLT: lda FLTT
        bne :+
        rts
:       lda FLTVER
        cmp OB_FMK
        bne :+
        jmp @pos
:
        sta OB_FMK
        ldx #26
        lda #0
:       sta SLOT7A,x
        sta SLOT7B,x
        dex
        bpl :-
        lda #1                  ; the digits from pixel 1, line 1
        sta OB_FX
        ldx FLTN
@ch:    dex
        bmi @pos
        stx OB_FC
        lda FLTD,x              ; glyph '0' + d: FONTD + (16 + d) * 8
        clc
        adc #16
        sta OB_FR
        asl
        asl
        asl
        clc
        adc #<FONTD
        sta P2
        lda #>FONTD
        adc #0
        sta P2+1
        ldy #7
@row:   lda (P2),y
        beq @nr
        sta T0                  ; T0 T1 T2 = the line at pixel OB_FX
        lda #0
        sta T1
        sta T2
        ldx OB_FX
:       lsr T0
        ror T1
        ror T2
        dex
        bne :-
        sty OB_TMP              ; line + 1: byte (y * 3) + 3
        tya
        asl
        adc OB_TMP
        tax
        lda SLOT7A+3,x
        ora T0
        sta SLOT7A+3,x
        sta SLOT7B+3,x
        lda SLOT7A+4,x
        ora T1
        sta SLOT7A+4,x
        sta SLOT7B+4,x
        lda SLOT7A+5,x
        ora T2
        sta SLOT7A+5,x
        sta SLOT7B+5,x
@nr:    dey
        bpl @row
        ldx OB_FR               ; next character: + width + 1, clipped at 24
        sec
        lda FONTW,x
        adc OB_FX
        sta OB_FX
        cmp #24
        bcs @pos
        ldx OB_FC
        jmp @ch
@pos:   lda FLTX
        sta SPT
        lda FLTX+1
        sta SPT+1
        lda FLTY
        sta OB_PY
        lda FLTY+1
        sta OB_PY+1
        ldx #7
        jmp OB_PLACE
@rts:   rts

; (high RAM under the KERNAL ROM, free: the bitmap B ends at $FF3F)
.segment "IOCODE3"
; X = sprite, SPT = room x, OB_PY = room y: the sprite registers (shadow) as for the glider
OB_PLACE:
        stx OB_SI
        sec
        lda SPT
        sbc OB_VX8
        sta SPT
        lda SPT+1
        sbc OB_VX8+1
        sta SPT+1
        clc
        lda SPT
        adc #24
        sta SPT
        bcc :+
        inc SPT+1
:       jsr SETX
        sec
        lda OB_PY
        sbc OB_VY8
        tax
        lda OB_PY+1
        sbc OB_VY8+1
        jsr SETY
        ldx OB_SI
        bcc @off
        sta SPY,x
        rts
@off:   lda BITS,x
        eor #$FF
        and SPEN
        sta SPEN
        rts

.segment "RODATA"
.include "band_data.inc"
