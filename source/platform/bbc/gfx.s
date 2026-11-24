; ===================================================================== text / pixel drawing
; (shared: see gfx.inc)  Target: the screen (&5800) or bank 4 (&8000, TGTOFF = $28).
; X = cell row -> all white
WHITEROW:
        lda ROWLO,x
        sta SCR
        lda ROWHI,x
        sta SCR+1
        lda #0
        ldy #0
:       sta (SCR),y
        iny
        bne :-
        inc SCR+1
        ldy #63
:       sta (SCR),y
        dey
        bpl :-
        rts

; NSTR right-aligned to end at x = A, top GO_K
RALIGN: sta T0
        jsr STRW
        sta T1
        sec
        lda T0
        sbc T1
        tax
        ldy GO_K
        jsr PEN
        jmp OPNSTR

; line Y (0-255) across the screen: black / inverted (keeps X, Y)
HLINE:  lda #0
        beq LN
INVLINE: lda #1
LN:     sta GB
        stx GC
        sty GR
        tya
        lsr
        lsr
        lsr
        tax
        lda ROWLO,x
        sta SCR
        lda ROWHI,x
        sta SCR+1
        tya
        and #7
        tay
        ldx #40
@c:     lda GB
        beq :+
        lda (SCR),y
        eor #$FF
        jmp :++
:       lda #$FF
:       sta (SCR),y
        tya
        clc
        adc #8
        tay
        bcc :+
        inc SCR+1
:       dex
        bne @c
        ldx GC
        ldy GR
        rts

; ---------------------------------------------------------------- drawing
; A = byte: the whole target (screen / bank 4)
FILL:   pha
        jsr SETTGT
        lda #$58
        clc
        adc TGTOFF
        sta VP+1
        lda #0
        sta VP
        ldx #40
        pla
        ldy #0
:       sta (VP),y
        iny
        bne :-
        inc VP+1
        dex
        bne :-
        rts

SETTGT: lda TGTOFF
        beq :+
        lda #4
        jsr HAL_PAGE
:       rts

XMAXALL:
        lda #<320
        sta XMAX
        lda #>320
        sta XMAX+1
        rts

; X = left, Y = top -> text pen
PEN:    stx PX0
        lda #0
        sta PX0+1
        sty PY0
        rts

; PX (0-319), PY in INK on the target
PLOT:   lda PX+1
        beq @ok
        cmp #1
        bne @out
        lda PX
        cmp #64
        bcs @out
@ok:    lda PY
        lsr
        lsr
        lsr
        tax
        lda PX
        and #$F8
        clc
        adc ROWLO,x
        sta SCR
        lda ROWHI,x
        adc PX+1
        clc
        adc TGTOFF
        sta SCR+1
        lda PX
        and #7
        tax
        lda PY
        and #7
        tay
        lda BITTAB,x
        ldx INK
        bne @white
        ora (SCR),y
        sta (SCR),y
        rts
@white: eor #$FF
        and (SCR),y
        sta (SCR),y
@out:   rts
BITTAB: .byte $80, $40, $20, $10, $08, $04, $02, $01

; A = character at the pen (strip font, SCALE times), pen moves on.  C=1: it would pass
; XMAX (not drawn).
OPUTCH: sec
        sbc #32
        bcc :+
        cmp #100
        bcc @go
:       clc
        rts
@go:    sta GC
        tax
        lda #CACHEBANK          ; the font is in bank 5
        jsr HAL_PAGE
        lda FONTW,x
        sta GW
        lda #0
        sta P2+1
        lda GC
        asl
        rol P2+1
        asl
        rol P2+1
        asl
        rol P2+1
        adc #<FONTD
        sta P2
        lda P2+1
        adc #>FONTD
        sta P2+1
        ldy #7
:       lda (P2),y
        sta GLY,y
        dey
        bpl :-
        lda GW                  ; advance (width + 1) * scale
        clc
        adc #1
        jsr MULSC
        sta ADV
        clc
        adc PX0
        sta T0
        lda PX0+1
        adc #0
        sta T1
        lda XMAX
        cmp T0
        lda XMAX+1
        sbc T1
        bcc @clip
        jsr SETTGT
        lda #0
        sta GR
@r:     ldx GR
        lda GLY,x
        sta GB
        beq @nr
        lda #0
        sta GCOL
@c:     asl GB
        bcc :+
        jsr GBLOCK
:       inc GCOL
        lda GB
        bne @c
@nr:    inc GR
        lda GR
        cmp #8
        bne @r
        clc
        lda PX0
        adc ADV
        sta PX0
        bcc :+
        inc PX0+1
:       clc
        rts
@clip:  sec
        rts
@no:    clc
        rts

; A = A * SCALE (1-4); keeps Y, clobbers X and T2
MULSC:  ldx SCALE
        dex
        beq @r
        sta T2
:       clc
        adc T2
        dex
        bne :-
@r:     rts

; the glyph pixel GCOL, GR: a SCALE x SCALE block
GBLOCK: lda GCOL
        jsr MULSC
        clc
        adc PX0
        sta BX
        lda PX0+1
        adc #0
        sta BX+1
        lda GR
        jsr MULSC
        clc
        adc PY0
        sta BY
        lda #0
        sta DY
@y:     lda #0
        sta DX
@x:     clc
        lda BX
        adc DX
        sta PX
        lda BX+1
        adc #0
        sta PX+1
        clc
        lda BY
        adc DY
        sta PY
        jsr PLOT
        inc DX
        lda DX
        cmp SCALE
        bne @x
        inc DY
        lda DY
        cmp SCALE
        bne @y
        rts

; A/X = length-prefixed string at the pen
OPSTRA: sta PTR
        stx PTR+1
        ldy #0
        lda (PTR),y
        sta SLEN
        beq @rts
        lda #1
        sta SI
@l:     ldy SI
        lda (PTR),y
        jsr OPUTCH
        bcs @rts
        inc SI
        lda SLEN
        cmp SI
        bcs @l
@rts:   rts

OPNSTR: lda #<NSTR
        ldx #>NSTR
        jmp OPSTRA

; NUM (24 bits) -> NSTR in decimal
NUMSTR: ldx #0
@d:     stx NI
        jsr DIV10
        ldx NI
        ora #'0'
        sta NTMP,x
        inx
        lda NUM
        ora NUM+1
        ora NUM+2
        bne @d
        stx NSTR
        ldy #1
:       dex
        lda NTMP,x
        sta NSTR,y
        iny
        cpx #0
        bne :-
        rts
DIV10:  ldx #24
        lda #0
:       asl NUM
        rol NUM+1
        rol NUM+2
        rol
        cmp #10
        bcc :+
        sbc #10
        inc NUM
:       dex
        bne :--
        rts

; NSTR's width in pixels (SCALE 1) -> A
STRW:   lda #CACHEBANK
        jsr HAL_PAGE
        lda #0
        sta T2
        ldy NSTR
        beq @rts
:       lda NSTR,y
        sec
        sbc #32
        tax
        sec
        lda FONTW,x
        adc T2
        sta T2
        dey
        bne :-
@rts:   lda T2
        rts

