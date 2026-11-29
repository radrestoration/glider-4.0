; ===================================================================== the clean room in cell rows (C64)
; platform.inc ROOMBASE / CLEAN_ROWS: the room's picture is stored in the bitmap's own layout - cell (row r, column c),
; its 8 lines, at ROOMBASE + r * 512 + c * 8, 43 rows of 64 cells - so a window row of the view is one block of 320
; bytes in both (main.s SLICE), instead of 24 pieces of 8 per column.  The shared core builds and patches the room in
; columns (the BBC still does); the C64 versions of those routines (rooms.s, pickups.s under CLEAN_ROWS) go through
; CELLP / PUTCOL / GETCLEAN here.

; X = room column (0-63), A:Y = line (16 bit, 0-343) -> DP = the address of that cell, A = the line in the cell (0-7).
; Keeps X and Y.
CELLP:  pha
        lsr
        lsr
        lsr                     ; (line low byte) >> 3
        sta DP
        tya
        asl
        asl
        asl
        asl
        asl                     ; (line high byte) << 5
        ora DP                  ; cell row 0-42
        asl                     ; * 2: a row is two pages
        clc
        adc #>ROOMBASE
        sta DP+1
        txa
        lsr
        lsr
        lsr
        lsr
        lsr                     ; column >> 5
        clc
        adc DP+1
        sta DP+1
        txa
        asl
        asl
        asl                     ; column * 8 (low byte)
        sta DP
        pla
        and #7
        rts

; the SH bytes at SRC -> the clean room, column CC_COL from line Y16 (down: the next cell of the column is 512 on)
PUTCOL: lda SH
        beq @rts
        ldx CC_COL
        lda Y16
        ldy Y16+1
        jsr CELLP
        clc
        adc DP                  ; + the line in the cell (the low byte is column * 8 + line: no carry)
        sta DP
        ldx #0
        ldy #0
@b:     lda (SRC),y
        sta (DP,x)
        inc DP
        bne :+
        inc DP+1
:       lda DP
        and #7
        bne :+
        clc                     ; the line after the cell's last: 8 on is the next column's cell, +512 - 8
        lda DP
        adc #<504
        sta DP
        lda DP+1
        adc #>504
        sta DP+1
:       iny
        cpy SH
        bne @b
@rts:   rts

; X = room column, A:Y = line -> A = the clean room's byte there
GETCLEAN:   jsr CELLP
        tay
        lda (DP),y
        rts
