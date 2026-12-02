; ===================================================================== BBC rendering
; ===================================================================== rendering
; X = room cell row, Y = room cell column -> SCR.  Clobbers A.
CELLADDR:
        clc
        lda ROWLO,x
        adc COL8LO,y
        sta SCR
        lda ROWHI,x
        adc COL8HI,y
        cmp #$80
        bcc :+
        sbc #$28                ; carry is set
:       sta SCR+1
        rts

; X = room cell row, Y = room cell column -> VP = start of that cell in the clean room copy
VIRADDR:
        clc
        lda VCOLLO,y
        adc R8LO,x
        sta VP
        lda VCOLHI,y
        adc R8HI,x
        sta VP+1
        rts

RENDER:
        sei
        lda ACCCON
        and #$FB
        ldx BACK
        beq :+
        ora #4
:       sta ACCCON
        cli
        lda BVALID,x
        beq @full
        sec
        lda CAMX
        sbc BCX,x
        clc
        adc #2
        cmp #5
        bcs @full
        sec
        lda CAMY
        sbc BCY,x
        clc
        adc #2
        cmp #5
        bcs @full
        jsr ERASE
        ldx BACK
        lda CAMX
        cmp BCX,x
        bne @moved
        lda CAMY
        cmp BCY,x
        bne @moved
        lda SVER,x              ; camera still: strip only if its text changed
        eor STRIPVER
        sta SDIRTY
        jmp @spr
@moved: jsr STRIPS
        ldx BACK                ; put the room back where the strip was
        lda BCY,x
        jsr OLDSTRIPROW
        lda #1
        sta SDIRTY
        bne @spr
@full:  jsr FULLDRAW
        ldx BACK
        lda #1
        sta BVALID,x
        sta SDIRTY
@spr:   jsr DOREFRESH
        ldx BACK
        lda CAMX
        sta BCX,x
        lda CAMY
        sta BCY,x
        lda #0
        sta EL_N,x
        jsr DRAWALL
        lda SDIRTY
        beq :+
        jsr DRAWSTRIP
        ldx BACK
        lda STRIPVER
        sta SVER,x
:       sei
        lda ACCCON
        and #$FB
        sta ACCCON
        cli
        rts

; A = room row the strip occupied: copy it back from the room if it is in the window
OLDSTRIPROW:
        sec
        sbc CAMY
        cmp #32
        bcs :+
        adc CAMY
        jmp COPYROW
:       rts

FULLDRAW:
        lda CAMX
        sta T5
        clc
        adc #40
        sta T6
:       lda T5
        jsr COPYCOL
        inc T5
        lda T5
        cmp T6
        bne :-
        rts

; newly exposed columns/rows for this buffer (its previous window BCX/BCY)
STRIPS:
        ldx BACK
        lda CAMX
        cmp BCX,x
        beq @rows
        bcc @lft
        lda BCX,x               ; moved right: columns old+40 .. new+39
        clc
        adc #40
        sta T5
        lda CAMX
        clc
        adc #40
        sta T6
        jmp @cols
@lft:   lda CAMX                ; moved left: columns new .. old-1
        sta T5
        lda BCX,x
        sta T6
@cols:  lda T5
        jsr COPYCOL
        inc T5
        lda T5
        cmp T6
        bne @cols
@rows:  ldx BACK
        lda CAMY
        cmp BCY,x
        beq @done
        bcc @up
        lda BCY,x
        clc
        adc #32
        sta T5
        lda CAMY
        clc
        adc #32
        sta T6
        jmp @rl
@up:    lda CAMY
        sta T5
        lda BCY,x
        sta T6
@rl:    lda T5
        jsr COPYROW
        inc T5
        lda T5
        cmp T6
        bne @rl
@done:  rts

; A = room column: copy the 32 window cells of that column from the clean room
COPYCOL:
        sta CC_COL
        tay
        lda VCOLBANK,y
        jsr HAL_PAGE
        lda #32
        sta CC_N
        ldx CAMY
@cell:  ldy CC_COL
        jsr CELLADDR
        jsr VIRADDR
        ldy #7
:       lda (VP),y
        sta (SCR),y
        dey
        bpl :-
        inx
        dec CC_N
        bne @cell
        rts

; A = room cell row: copy the 40 window cells of that row
COPYROW:
        tax
        lda CAMX
        sta CC_COL
        lda #40
        sta CC_N
@cell:  ldy CC_COL
        lda VCOLBANK,y
        jsr HAL_PAGE
        jsr CELLADDR
        jsr VIRADDR
        ldy #7
:       lda (VP),y
        sta (SCR),y
        dey
        bpl :-
        inc CC_COL
        dec CC_N
        bne @cell
        rts

; SY (room line, 16 bit), SH -> CL_SKIP, CL_START (window line), CL_N.  C=1: not visible.
; Sprites may use window lines 16-255 (lines 0-15 are the status strip).
CLIPROWS:
        ldx CAMY
        sec
        lda SY
        sbc R8LO,x
        sta T0
        lda SY+1
        sbc R8HI,x
        sta T1
        sec
        lda T0
        sbc #STRIP_LINES
        sta T0
        lda T1
        sbc #0
        bmi @neg
        bne @off
        lda T0                  ; 0 .. below the strip
        cmp #WIN_ROWS*8-STRIP_LINES
        bcs @off
        lda #0
        sta CL_SKIP
        lda T0
        adc #STRIP_LINES        ; C=0
        sta CL_START
        lda #WIN_ROWS*8-STRIP_LINES
        sec
        sbc T0
        cmp SH
        bcc @setn
        lda SH
@setn:  sta CL_N
        clc
        rts
@neg:   cmp #$FF
        bne @off
        lda T0
        beq @off
        eor #$FF
        clc
        adc #1                  ; lines hidden above
        cmp SH
        bcs @off
        sta CL_SKIP
        lda SH
        sec
        sbc CL_SKIP
        sta CL_N
        lda #STRIP_LINES
        sta CL_START
        clc
        rts
@off:   sec
        rts

; HAL: clean room changed at columns CC_COL .. +SW-1, lines Y16 .. +SH-1 (a collected
; item, the grease spill line): both buffers copy it on their next RENDER.  A second
; change before both have: the union of the two (both buffers again), or, if that is
; over 255 lines high, redraw both in full.
; (Bank 5, far code: main RAM is full.  Callers - REMOVEITEM, HLINE2 - call it after FARRESTORE.)
.segment "FARCODE"
HAL_REFRESH:
        lda REFPEND
        bne :+
        jmp @new
:       clc                     ; columns: T0 = max(old end, new end), REF_BX = min
        lda REF_BX
        adc REF_W
        sta T0
        clc
        lda CC_COL
        adc SW
        cmp T0
        bcc :+
        sta T0
:       lda CC_COL
        cmp REF_BX
        bcs :+
        sta REF_BX
:       sec
        lda T0
        sbc REF_BX
        sta REF_W
        clc                     ; lines: T0/T1 = max(old end, new end), REF_Y = min
        lda REF_Y
        adc REF_H
        sta T0
        lda REF_Y+1
        adc #0
        sta T1
        clc
        lda Y16
        adc SH
        sta T2
        lda Y16+1
        adc #0
        cmp T1
        bcc @ymin
        bne :+
        lda T2
        cmp T0
        bcc @ymin
        lda T1
:       sta T1                  ; (A = new end high byte or T1)
        lda T2
        sta T0
@ymin:  lda Y16
        cmp REF_Y
        lda Y16+1
        sbc REF_Y+1
        bcs :+
        lda Y16
        sta REF_Y
        lda Y16+1
        sta REF_Y+1
:       sec
        lda T0
        sbc REF_Y
        sta REF_H
        lda T1
        sbc REF_Y+1
        bne @all
        lda #3
        sta REFPEND
        rts
@all:   lda #0
        sta REFPEND
        sta BVALID
        sta BVALID+1
        rts
@new:   lda CC_COL
        sta REF_BX
        lda SW
        sta REF_W
        lda Y16
        sta REF_Y
        lda Y16+1
        sta REF_Y+1
        lda SH
        sta REF_H
        lda #3
        sta REFPEND
        rts

.code
; this buffer's share of a pending HAL_REFRESH (window clipped like a sprite column)
DOREFRESH:
        ldx BACK
        lda REFPEND
        and REFBIT,x
        beq @rts
        lda REFBIT,x
        eor #$FF
        and REFPEND
        sta REFPEND
        lda #0
        sta CJ
@col:   clc
        lda REF_BX
        adc CJ
        sta CC_COL
        sec
        sbc CAMX
        cmp #40
        bcs @next
        lda REF_Y
        sta SY
        lda REF_Y+1
        sta SY+1
        lda REF_H
        sta SH
        jsr CLIPROWS
        bcs @next
        ldy CC_COL
        lda VCOLBANK,y
        jsr HAL_PAGE
        jsr RESTCOL
@next:  inc CJ
        lda CJ
        cmp REF_W
        bne @col
@rts:   rts
REFBIT: .byte 1, 2

; X = BACK: restore everything drawn into this buffer last time
ERASE:
        lda BACK                ; entries from BACK * EL_MAX
        beq :+
        lda #EL_MAX
:       sta T5                  ; entry index
        clc
        adc EL_N,x
        sta T6
@e:     lda T5
        cmp T6
        beq @done
        tax
        lda EL_BX,x
        sta SBX
        lda EL_YL,x
        sta SY0
        lda EL_YH,x
        sta SY0+1
        lda EL_IMG,x
        sta SIDX
        jsr RESTORE
        inc T5
        jmp @e
@done:  rts

; Y = image -> SW = byte columns, DESC = its per-column (top, count) list (copied out
; so that the room banks can be paged while it is used), COLB = its column bytes, and
; their bank left paged.  Images 0-$7F: glider / shadow (bank 6, IMG_* tables);
; $80 + n: cache image n (a cycle object picture, CHDR in bank 5).
SETDESC:
        cpy #BURNIMG
        bne :+
        lda #CACHEBANK
        jsr HAL_PAGE
        lda BURNW
        sta SW
        lda #<BURNBUF
        sta PTR
        lda #>BURNBUF
        sta PTR+1
        jmp @bytes
:       tya
        bmi @cache
        lda #6
        jsr HAL_PAGE
        lda IMG_W,y
        sta SW
        lda IMG_LO,y
        sta COLB
        lda IMG_HI,y
        sta COLB+1
        lda IMG_DLO,y
        sta PTR
        lda IMG_DHI,y
        sta PTR+1
        jmp @copy
@cache: asl                     ; n * 4 (bit 7 drops out)
        asl
        tay
        lda #CACHEBANK
        jsr HAL_PAGE
        lda CHDR,y
        sta SW
        lda CHDR+2,y
        sta PTR
        lda CHDR+3,y
        sta PTR+1
        lda CHDR+1,y
        jsr HAL_PAGE
@bytes: lda SW                  ; bytes after the 2 * W descriptor bytes
        asl
        clc
        adc PTR
        sta COLB
        lda PTR+1
        adc #0
        sta COLB+1
@copy:  lda SW
        asl
        tay
        dey
:       lda (PTR),y
        sta DESC,y
        dey
        bpl :-
        rts

; SBX, SY0, SIDX: put back the clean room under each drawn column of that image
RESTORE:
        ldy SIDX
        cpy #$F0
        bcc @sd                 ; a real image
        lda #7                  ; BURNIMG: BURNBUF holds this frame's picture by now: restore the
        ldx #36                 ;   whole 7 x 36 box it can cover
        cpy #BURNIMG
        beq :+
        tya                     ; $F1 ..: a vent marker (bbcmark.s): SIDX - $F0 byte columns of 6 lines
        and #$0F
        ldx #6
:       sta SW
        stx T0
        asl
        tay
        dey
:       lda T0                  ; DESC: (first row 0, rows) per column
        sta DESC,y
        dey
        lda #0
        sta DESC,y
        dey
        bpl :-
        bmi @go
@sd:    jsr SETDESC
@go:    lda #0
        sta CJ
@col:   lda CJ
        asl
        tay
        lda DESC,y
        sta T3
        lda DESC+1,y
        sta SH
        beq @next
        clc
        lda SBX
        adc CJ
        sta CC_COL
        sec
        sbc CAMX
        cmp #40
        bcs @next
        clc
        lda SY0
        adc T3
        sta SY
        lda SY0+1
        adc #0
        sta SY+1
        jsr CLIPROWS
        bcs @next
        ldy CC_COL
        lda VCOLBANK,y
        jsr HAL_PAGE
        jsr RESTCOL
@next:  inc CJ
        lda CJ
        cmp SW
        bne @col
        rts

; column CC_COL, window lines CL_START .. +CL_N: clean room -> screen
RESTCOL:
        ldy CC_COL
        ldx CAMY
        clc
        lda VCOLLO,y
        adc R8LO,x
        sta T0
        lda VCOLHI,y
        adc R8HI,x
        sta T1
        clc
        lda T0
        adc CL_START
        sta @v+1
        lda T1
        adc #0
        sta @v+2
        lda CL_START
        lsr
        lsr
        lsr
        clc
        adc CAMY
        tax
        jsr CELLADDR            ; Y still = CC_COL
        lda CL_START
        and #7
        tay
        clc
        adc CL_N
        sta LEND
        ldx #0
@cell:  lda LEND
        cmp #8
        bcc :+
        lda #8
:       sta @c+1
@v:     lda $FFFF,x
        sta (SCR),y
        inx
        iny
@c:     cpy #8
        bne @v
        lda LEND
        sec
        sbc #8
        bcc @done
        beq @done
        sta LEND
        jsr NEXTCELL
        ldy #0
        jmp @cell
@done:  rts

; SCR += 320, wrapped into the 10 KB screen
NEXTCELL:
        clc
        lda SCR
        adc #<320
        sta SCR
        lda SCR+1
        adc #>320
        cmp #$80
        bcc :+
        sbc #$28
:       sta SCR+1
        rts

; remember SBX/SY0/SIDX as drawn into buffer BACK
ADDERASE:
        ldx BACK
        lda EL_N,x
        cmp #EL_MAX
        bcs @full               ; (cannot happen: 14 cycle objects + shadow + glider)
        lda BACK
        beq :+
        lda #EL_MAX
:       clc
        adc EL_N,x
        inc EL_N,x
        tax
        lda SBX
        sta EL_BX,x
        lda SY0
        sta EL_YL,x
        lda SY0+1
        sta EL_YH,x
        lda SIDX
        sta EL_IMG,x
@full:  rts

; SX (signed 16), SY (16), SIMG = frame*8 (+ group): masked, clipped, column-trimmed draw.
; SIMG >= $80: a cache image, already shifted for SX (no shift added).
; FADE <> 0: draw through the fade pattern PATR (glider fading in/out).
; CLIPON <> 0: only room lines CLT .. CLB-1 (SetClip of the toast).
DRAWSPR:
        lda SY
        sta SY0
        lda SY+1
        sta SY0+1
        lda SX
        and #7
        sta T2                  ; shift
        lda SIMG
        bmi :+
        clc
        adc T2
:       sta SIDX
        lda SX                  ; SBX = SX >> 3, arithmetic
        sta T1
        lda SX+1
        sta T0
        ldx #3
:       lda T0
        cmp #$80
        ror T0
        ror T1
        dex
        bne :-
        lda T1
        sta SBX
        jsr ADDERASE
        ldy SIDX
        jsr SETDESC             ; leaves the image's bank paged, COLB set
        lda #0
        sta CJ
@col:   lda CJ
        asl
        tay
        lda DESC,y
        sta T3                  ; first opaque row of this column
        lda DESC+1,y
        sta SH                  ; opaque rows (0: nothing stored)
        beq @next
        clc
        lda SBX
        adc CJ
        sta CC_COL
        sec
        sbc CAMX
        cmp #40
        bcs @adv
        lda CLIPX               ; only the byte columns CLXL .. CLXR
        beq :+
        lda CC_COL
        cmp CLXL
        bcc @adv
        cmp CLXR
        beq :+
        bcs @adv
:       clc
        lda SY0
        adc T3
        sta SY
        lda SY0+1
        adc #0
        sta SY+1
        lda CLIPON
        beq @nocl
        jsr VCLIP               ; SY / SH cut to CLT .. CLB-1 (SHFULL, CUT)
        bcs @adv
        jsr CLIPROWS
        php
        lda SHFULL              ; the column's byte count again (stride, @adv)
        sta SH
        clc
        lda CL_SKIP
        adc CUT
        sta CL_SKIP
        plp
        bcs @adv
        bcc @draw
@nocl:  jsr CLIPROWS
        bcs @adv
@draw:  clc
        lda COLB
        adc CL_SKIP
        sta SRC
        lda COLB+1
        adc #0
        sta SRC+1
        jsr SPRCOL
@adv:   lda SH                  ; next column's bytes
        asl
        clc
        adc COLB
        sta COLB
        bcc @next
        inc COLB+1
@next:  inc CJ
        lda CJ
        cmp SW
        beq :+
        jmp @col
:       rts

; DRAWSPR column SY (room line), SH lines -> cut to CLT .. CLB-1: SY += CUT, SH less
; the lines cut, SHFULL = SH before.  C=1: nothing left (SH unchanged).
VCLIP:  lda #0
        sta CUT
        lda SH
        sta SHFULL
        sec                     ; lines above CLT
        lda CLT
        sbc SY
        sta T0
        lda CLT+1
        sbc SY+1
        bmi @bot
        bne @hide
        lda T0
        beq @bot
        cmp SH
        bcs @hide
        sta CUT
        clc
        adc SY
        sta SY
        bcc :+
        inc SY+1
:       sec
        lda SH
        sbc CUT
        sta SH
@bot:   sec                     ; lines from SY to CLB
        lda CLB
        sbc SY
        sta T0
        lda CLB+1
        sbc SY+1
        bmi @hide
        bne @ok
        lda T0
        beq @hide
        cmp SH
        bcs @ok
        sta SH
@ok:    clc
        rts
@hide:  lda SHFULL
        sta SH
        sec
        rts

SPRCOL:
        lda SRC                 ; patch the keep / data stream bases (X = line within the sprite)
        sta @m+1
        sta @fm+1
        lda SRC+1
        sta @m+2
        sta @fm+2
        clc
        lda SRC
        adc SH
        sta @d+1
        sta @fd+1
        lda SRC+1
        adc #0
        sta @d+2
        sta @fd+2
        lda CL_START
        lsr
        lsr
        lsr
        clc
        adc CAMY
        tax
        ldy CC_COL
        jsr CELLADDR
        lda CL_START
        and #7
        tay                     ; Y = line within the first cell
        clc
        adc CL_N
        sta LEND
        lda T3                  ; pattern row of the first drawn line (fade draws)
        clc
        adc CL_SKIP
        sta RBASE
        ldx #0
@cell:  lda LEND
        cmp #8
        bcc :+
        lda #8
:       sta @c+1
        sta @fc+1
        lda FADE
        bne @f
@l:     lda (SCR),y
@m:     and $FFFF,x
@d:     ora $FFFF,x
        sta (SCR),y
        inx
        iny
@c:     cpy #8
        bne @l
@cdone: lda LEND
        sec
        sbc #8
        bcc @done
        beq @done
        sta LEND
        jsr NEXTCELL
        ldy #0
        jmp @cell
@done:  rts
; screen = (screen AND (keep OR NOT pat)) OR (data AND pat)
@f:     stx XS
        txa
        clc
        adc RBASE
        and #7
        tax
        lda NPATR,x
        sta TMP
        lda PATR,x
        sta T0
        ldx XS
@fm:    lda $FFFF,x
        ora TMP
        and (SCR),y
        sta TMP
@fd:    lda $FFFF,x
        and T0
        ora TMP
        sta (SCR),y
        inx
        iny
@fc:    cpy #8
        bne @f
        beq @cdone

; ===================================================================== status strip
; 320-byte image in bank 5 (one cell row x 40 cells, screen layout), white on black
HAL_STRIPCLEAR:
        lda #FONTBANK
        jsr HAL_PAGE
        lda #$FF
        ldx #0
:       sta STRIPIMG,x
        sta STRIPIMG+64,x
        inx
        bne :-
        rts

; copy the strip image to the top cell row of the window (buffer BACK, X set)
DRAWSTRIP:
        lda #FONTBANK
        jsr HAL_PAGE
        lda #<STRIPIMG
        sta VP
        lda #>STRIPIMG
        sta VP+1
        lda CAMX
        sta CC_COL
        lda #40
        sta CC_N
@cell:  ldx CAMY
        ldy CC_COL
        jsr CELLADDR
        ldy #7
:       lda (VP),y
        sta (SCR),y
        dey
        bpl :-
        clc
        lda VP
        adc #8
        sta VP
        bcc :+
        inc VP+1
:       inc CC_COL
        dec CC_N
        bne @cell
        rts

; HAL: A = character -> strip image at pixel x TX in the strip font; TX += width + 1.
; Ink clears bits (the strip is black, 1 = black).  Clipped at the right edge.
HAL_PUTCH:
        sec
        sbc #32
        bcc @out
        cmp #94                 ; 32-125 (font.py FIRST..LAST)
        bcc :+
@out:   rts
:       tax
        lda #FONTBANK
        jsr HAL_PAGE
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
        bcc @rts
        inc TX+1
@rts:   rts


; DrawScene (G-PlayActive.p 1932), B&W: the cycle objects (core CYDRAWLIST: DR_*),
; shadow, then the glider (core GLIDERIMG decides which picture; a fading glider is
; drawn through its fade pattern)
DRAWALL:
        lda #0
        sta FADE
        FARCALL MARKENTRY       ; (vent markers: under everything else)
        FARCALL BOLTDRAW        ; (far7.s: the windows' lightning, under the objects as on the Mac)
        lda MIRROR
        beq :+
        jsr MIRRORDRAW
:       ldx #0
@cy:    cpx CY_N
        beq @cyd
        lda DR_FRAME,x
        cmp #$FF
        beq @cyn
        stx CYD
        lda #CACHEBANK
        jsr HAL_PAGE
        lda CBASE,x
        clc
        adc DR_FRAME,x
        ora #$80
        sta SIMG
        lda DR_XL,x
        sta SX
        lda DR_XH,x
        sta SX+1
        lda DR_YL,x
        sta SY
        lda DR_YH,x
        sta SY+1
        lda DR_CTL,x
        sta CLT
        lda DR_CTH,x
        sta CLT+1
        lda DR_CBL,x
        sta CLB
        lda DR_CBH,x
        sta CLB+1
        cmp #$7F                ; CYDRAWLIST: $7FFF = no clip
        beq :+
        lda #1
        sta CLIPON
:       jsr DRAWSPR
        lda #0
        sta CLIPON
        ldx CYD
@cyn:   inx
        bne @cy
@cyd:
        lda GX
        sta SX
        lda GX+1
        sta SX+1
        lda CAMY                ; shadoDest.top = kFloorVert - or, the floor below the window (the height cue,
        asl                     ;   user 2026-12-01), the window's last 11 lines: CAMY * 8 + 245
        asl
        asl
        clc
        adc #245
        sta SY
        lda #0
        adc #0
        sta SY+1
        cmp #>FLOORY
        bcc :++
        bne :+
        lda SY
        cmp #<FLOORY
        bcc :++
:       lda #<FLOORY
        sta SY
        lda #>FLOORY
        sta SY+1
:
        lda #G_SHADOW
        ldy ISRIGHT
        bne :+
        lda #G_SHADOW+8
:       sta SIMG
        jsr DRAWSPR
        lda GX
        sta SX
        lda GX+1
        sta SX+1
        lda GY
        sta SY
        lda GY+1
        sta SY+1
        lda MODE
        cmp #M_BURN
        bne :+
        jmp BURNDRAW
:       cmp #M_SHRED
        bne :+
        jmp SHREDDRAW
:       jsr GLIDERIMG
        asl
        asl
        asl
        sta SIMG
        lda FADE
        beq @draw
        ldx FADEIDX             ; PATR = pattern rows rotated right by the shift
        lda SX
        and #7
        sta T2
        ldy #0
@pr:    lda FADEPAT,x
        sta T0
        lda T2
        sta T1
        beq @pst
@rot:   lda T0
        lsr
        bcc :+
        ora #$80
:       sta T0
        dec T1
        bne @rot
@pst:   lda T0
        sta PATR,y
        eor #$FF
        sta NPATR,y
        inx
        iny
        cpy #8
        bne @pr
@draw:  jsr DRAWSPR
        lda #0
        sta FADE
        jmp BANDDRAW

; burning glider: glideRct[srcNum] (24-27) at SX/SY, shift SX & 7, from shadow RAM
BURNDRAW:
        lda SRCNUM
        sec
        sbc #24
        asl
        asl
        asl
        sta T0
        lda SX
        and #7
        ora T0
        jsr BURNFETCH
        lda #BURNIMG
        sta SIMG
        jsr DRAWSPR
        jmp BANDDRAW

; A = burn image -> BURNBUF / BURNW.  Shadow RAM is paged in for the copy (ACCCON X),
; then X is put back as RENDER set it (BACK).
BURNFETCH:
        asl
        asl
        tay
        lda #CACHEBANK
        jsr HAL_PAGE
        lda #<BURNBUF
        sta DP
        lda #>BURNBUF
        sta DP+1
        sei
        lda ACCCON
        ora #4
        sta ACCCON
        lda BURNHDR,y
        sta BURNW
        lda BURNHDR+1,y
        sta SRC
        lda BURNHDR+2,y
        sta SRC+1
        lda BURNHDR+3,y         ; length / 2
        tax
        ldy #0
@cp:    lda (SRC),y
        sta (DP),y
        iny
        lda (SRC),y
        sta (DP),y
        iny
        bne :+
        inc SRC+1
        inc DP+1
:       dex
        bne @cp
        lda ACCCON
        and #$FB
        ldx BACK
        beq :+
        ora #4
:       sta ACCCON
        cli
        rts

; shredding (DoSpecial): the bottom SHREDH lines of the shredded glider, top at GY, from
; the room cache (SHREDI by shift) - drawn SHREDH - 36 lines higher, clipped at GY
SHREDDRAW:
        lda #CACHEBANK
        jsr HAL_PAGE
        lda SX
        and #7
        tax
        lda SHREDI,x
        cmp #$FF
        beq @rts
        ora #$80
        sta SIMG
        lda SY
        sta CLT
        lda SY+1
        sta CLT+1
        lda #$FF
        sta CLB
        lda #$7F
        sta CLB+1
        lda SHREDH              ; SY += SHREDH - 36 (<= 0)
        sec
        sbc #36
        sta T0
        lda #$FF
        bcc :+
        lda #0
:       sta T1
        clc
        lda SY
        adc T0
        sta SY
        lda SY+1
        adc T1
        sta SY+1
        lda #1
        sta CLIPON
        jsr DRAWSPR
        lda #0
        sta CLIPON
@rts:   jmp BANDDRAW

; the enemies (DrawScene: after the glider, before the band), from the room cache
; (ANBASE + DA_FRAME: each picture is stored at the shift it is always drawn at)
BANDDRAW:
        ldx #0
@n:     cpx AN_N
        beq BANDONLY
        lda DA_FRAME,x
        cmp #$FF
        beq @next
        stx CYD
        lda #CACHEBANK
        jsr HAL_PAGE
        lda ANBASE
        clc
        adc DA_FRAME,x
        ora #$80
        sta SIMG
        lda AN_XL,x
        sta SX
        lda AN_XH,x
        sta SX+1
        lda AN_YL,x
        sta SY
        lda AN_YH,x
        sta SY+1
        jsr DRAWSPR
        ldx CYD
@next:  inx
        bne @n

; the rubber band in flight (DrawScene draws it after the enemies)
BANDONLY:
        lda BANDON
        beq @rts
        lda BANDX
        and #7
        cmp BANDSH
        beq :+
        jsr BANDMAKE
:       lda BANDX
        sta SX
        lda BANDX+1
        sta SX+1
        lda BANDY
        sta SY
        lda BANDY+1
        sta SY+1
        lda BANDPH
        ora #$80
        sta SIMG
        jsr DRAWSPR
@rts:   ; fall into FLOATDRAW

; floatPoints, on top of everything
FLOATDRAW:
        lda FLTT
        beq @rts
        lda FLTVER
        cmp FLTBUILT
        beq :+
        sta FLTBUILT
        jsr FLOATMAKE
:       lda FLTX
        sta SX
        lda FLTX+1
        sta SX+1
        lda FLTY
        sta SY
        lda FLTY+1
        sta SY+1
        lda #$83
        sta SIMG
        jmp DRAWSPR
@rts:   rts

; FLTD -> FLTBUF (cache image 3), shifted for FLTX: the digits in the strip font from
; pixel 1, line 1 of a 40 x 10 box (FLTBM), black (data), and their outline: mask =
; digits grown by one pixel every way (keep = NOT mask, white elsewhere in it)
FLOATMAKE:
        ldx #49
        lda #0
:       sta FLTBM,x
        dex
        bpl :-
        lda #CACHEBANK          ; font and FLTBUF
        jsr HAL_PAGE
        lda FLTX
        and #7
        sta FLPX
        inc FLPX
        ldx FLTN
@ch:    dex
        bmi @mask
        stx FLC
        lda FLTD,x              ; glyph '0' + d: FONTD + (16 + d) * 8
        clc
        adc #16
        sta FLR                 ; (font index)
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
        sta T0                  ; T0/T1 = glyph line >> (FLPX & 7)
        lda #0
        sta T1
        lda FLPX
        and #7
        tax
        beq :++
:       lsr T0
        ror T1
        dex
        bne :-
:       lda FLPX                ; byte = (line + 1) * 5 + FLPX / 8
        lsr
        lsr
        lsr
        sta T2
        clc
        adc ROW5+1,y
        tax
        lda T0
        ora FLTBM,x
        sta FLTBM,x
        lda T2
        cmp #4
        bcs @nr
        lda T1
        ora FLTBM+1,x
        sta FLTBM+1,x
@nr:    dey
        bpl @row
        ldx FLR                 ; next character: + width + 1, clipped at 32
        sec
        lda FONTW-32+32,x       ; (FONTW is indexed by character - 32)
        adc FLPX
        sta FLPX
        cmp #32
        bcs @mask
        ldx FLC
        jmp @ch
@mask:  lda #<(FLTBUF+10)
        sta DP
        lda #>(FLTBUF+10)
        sta DP+1
        lda #0
        sta FLC
@c:     lda #0
        sta FLR
@r:     ldx FLR                 ; mask = H(line - 1) OR H(line) OR H(line + 1)
        dex
        ldy FLC
        jsr HDIL
        sta FLM
        ldx FLR
        ldy FLC
        jsr HDIL
        ora FLM
        sta FLM
        ldx FLR
        inx
        ldy FLC
        jsr HDIL
        ora FLM
        eor #$FF
        ldy FLR
        sta (DP),y              ; keep
        ldx FLR
        lda ROW5,x
        clc
        adc FLC
        tax
        lda FLTBM,x
        pha
        tya
        clc
        adc #10
        tay
        pla
        sta (DP),y              ; data
        inc FLR
        lda FLR
        cmp #10
        bne @r
        clc
        lda DP
        adc #20
        sta DP
        bcc :+
        inc DP+1
:       inc FLC
        lda FLC
        cmp #5
        bne @c
        rts

; X = line (-1 .. 10), Y = byte column 0-4 -> A = that FLTBM byte grown one pixel left
; and right (0 outside the box).  Uses T0, T1, T2.
HDIL:   cpx #10
        bcs @z
        sty T2
        lda ROW5,x
        clc
        adc T2
        tax
        lda FLTBM,x
        sta T0
        lsr
        ora T0
        sta T1
        lda T0
        asl
        ora T1
        sta T1
        cpy #0
        beq :+
        lda FLTBM-1,x           ; bit 0 of the byte to the left -> bit 7
        lsr
        lda #0
        ror
        ora T1
        sta T1
:       cpy #4
        beq :+
        lda FLTBM+1,x           ; bit 7 of the byte to the right -> bit 0
        asl
        lda #0
        rol
        ora T1
        sta T1
:       lda T1
        rts
@z:     lda #0
        rts
ROW5:   .byte 0, 5, 10, 15, 20, 25, 30, 35, 40, 45


; A = shift: build the three band frames in BANDBUF from BANDSRC (bank 6): each line
; (mask, data) 16 -> 24 bits, shifted right; keep = NOT mask.  Column c of a frame:
; keep bytes at 14c + line, data bytes at 14c + 7 + line (after the descriptors).
BANDMAKE:
        sta BANDSH
        lda #CACHEBANK
        jsr HAL_PAGE
        lda #<(BANDBUF+6)
        sta DP
        lda #>(BANDBUF+6)
        sta DP+1
        ldx #0                  ; BANDSRC index
        lda #3
        sta T0                  ; frames
@fr:    lda #0
        sta T1                  ; line
@ln:    lda #6
        jsr HAL_PAGE
        lda BANDSRC,x           ; PATR 0-2 = mask, 3-5 = data (scratch here)
        sta PATR
        lda BANDSRC+1,x
        sta PATR+1
        lda BANDSRC+2,x
        sta PATR+3
        lda BANDSRC+3,x
        sta PATR+4
        lda #CACHEBANK
        jsr HAL_PAGE
        lda #0
        sta PATR+2
        sta PATR+5
        ldy BANDSH
        beq @put
:       lsr PATR
        ror PATR+1
        ror PATR+2
        lsr PATR+3
        ror PATR+4
        ror PATR+5
        dey
        bne :-
@put:   ldx #0                  ; three columns
        lda T1
        tay
@col:   lda PATR,x
        eor #$FF
        sta (DP),y              ; keep
        tya
        clc
        adc #7
        tay
        lda PATR+3,x
        sta (DP),y              ; data
        tya
        adc #7                  ; (C=0)
        tay
        inx
        cpx #3
        bne @col
        lda T1                  ; next BANDSRC line: 4 * (frame * 7 + line + 1)
        clc
        adc #1
        sta T1
        jsr BANDIDX
        lda T1
        cmp #7
        bne @ln
        clc
        lda DP
        adc #48
        sta DP
        dec T0
        beq :+
        jmp @fr
:       rts
; X = BANDSRC offset of line T1 of frame 3 - T0
BANDIDX:
        lda #3
        sec
        sbc T0
        sta T2
        asl
        asl
        asl
        sec
        sbc T2                  ; frame * 7
        clc
        adc T1
        asl
        asl
        tax
        rts

; the glider's reflection in the room's mirror (G-PlayActive.p DrawScene: glideRct[srcNum] 16 px
; left and 32 px up of the glider, clipped to the mirror rectangle).  Whole byte columns inside the
; rectangle only; not while burning (srcNum past the pictures we have).
MIRRORDRAW:
        lda SRCNUM
        cmp #10
        bcc :+
        rts
:       asl
        asl
        asl
        sta SIMG
        sec
        lda GX
        sbc #16
        sta SX
        lda GX+1
        sbc #0
        sta SX+1
        sec
        lda GY
        sbc #32
        sta SY
        lda GY+1
        sbc #0
        sta SY+1
        lda MIRT                ; lines MIRT .. MIRB-1
        sta CLT
        lda MIRT+1
        sta CLT+1
        lda MIRB
        sta CLB
        lda MIRB+1
        sta CLB+1
        clc                     ; byte columns (MIRL + 7) >> 3 .. (MIRR >> 3) - 1
        lda MIRL
        adc #7
        sta T0
        lda MIRL+1
        adc #0
        sta T1
        ldx #3
:       lsr T1
        ror T0
        dex
        bne :-
        lda T0
        sta CLXL
        lda MIRR
        sta T0
        lda MIRR+1
        sta T1
        ldx #3
:       lsr T1
        ror T0
        dex
        bne :-
        dec T0
        lda T0
        sta CLXR
        lda #1
        sta CLIPON
        sta CLIPX
        jsr DRAWSPR
        lda #0
        sta CLIPON
        sta CLIPX
@rts:   rts
