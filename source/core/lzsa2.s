; ===================================================================== LZSA2 decoder
; Raw LZSA2 block (Emmanuel Marty's lzsa, `lzsa -r -f2`; format: BlockFormat_LZSA2.md in
; github.com/emmanuel-marty/lzsa).  Written for this port from that format description
; (tools/lzsa2.py has the same decoder in Python, checked against lzsa's C expander).
;
; in:  SRC = start of the block, DP = where it goes
; out: DP = end of the output
; Uses T0 T1 T2 T5 T6 P2 PTR (core scratch).  Unpacking in place is safe when the block
; ends at the end of the output buffer (tools/lzsa2.py pack(): checked per file).
; A packed disc file is that block + its length (2 bytes): the loader puts the file's
; end at the top of the buffer, so the block starts at (end - 2) - length.

; (the includer defines LZSEG: the segment this goes to)
.segment LZSEG
LZSA2:  ldy #0
        lda #$FF                ; no nibble pending
        sta T0
@tok:   jsr GETB                ; token XYZ LL MMM
        sta T1
        and #$18
        beq @mt                 ; no literals
        lsr
        lsr
        lsr
        cmp #3
        bne @ll
        lda #3
        jsr LZLEN
        jmp @lit
@ll:    sta T5
        sty T6
@lit:   jsr GETB
        sta (DP),y
        inc DP
        bne :+
        inc DP+1
:       jsr LZDEC
        bne @lit
@mt:    lda T1                  ; match offset by XYZ
        asl
        bcs @x1
        asl
        bcs @m9
        jsr GETNIB              ; 00Z: 5 bits
        asl
        sta T2
        jsr ZBIT
        ora T2
        eor #$E1
        sta PTR
        lda #$FF
        bne @h
@m9:    jsr GETB                ; 01Z: 9 bits
        sta PTR
        jsr ZBIT
        eor #$FF
@h:     sta PTR+1
        jmp @len
@x1:    asl
        bcs @m11
        jsr GETNIB              ; 10Z: 13 bits
        asl
        sta T2
        jsr ZBIT
        ora T2
        eor #$E1
        sec
        sbc #2
        sta T2
        jsr GETB
        sta PTR
        lda T2
        bne @h                  ; (never 0: $E1 - 2 or more)
@m11:   jsr ZBIT                ; 111: the same offset again
        bne @len
        jsr GETB                ; 110: 16 bits
        sta PTR+1
        jsr GETB
        sta PTR
@len:   lda T1                  ; match length
        and #7
        cmp #7
        bne @ml
        lda #9
        jsr LZLEN
        lda T5
        ora T6
        beq @end                ; length 0: end of the block
        bne @copy
@ml:    clc
        adc #2
        sta T5
        sty T6
@copy:  clc                     ; from DP + offset (offset is negative)
        lda DP
        adc PTR
        sta P2
        lda DP+1
        adc PTR+1
        sta P2+1
@mc:    lda (P2),y
        sta (DP),y
        inc P2
        bne :+
        inc P2+1
:       inc DP
        bne :+
        inc DP+1
:       jsr LZDEC
        bne @mc
        jmp @tok
@end:   rts

; A = base length (3 literals, 9 match) -> T5/T6 = length: base + nibble, 15: + a byte;
; that sum >= 256: 256 is 0 (end), 257 is a 16-bit length
LZLEN:  sta T5
        sty T6
        jsr GETNIB
        cmp #15
        php
        clc
        adc T5
        sta T5
        plp
        bne @rts
        jsr GETB
        clc
        adc T5
        sta T5
        bcc @rts
        beq @zero
        jsr GETB
        sta T5
        jsr GETB
        sta T6
@zero:
@rts:   rts

; T5/T6 -= 1, Z = now zero
LZDEC:  lda T5
        bne :+
        dec T6
:       dec T5
        lda T5
        ora T6
        rts

; token bit Z -> A = 0 / 1
ZBIT:   lda T1
        and #$20
        cmp #1
        lda #0
        rol
        rts

; next byte of the block (Y stays 0)
GETB:   lda (SRC),y
        inc SRC
        bne :+
        inc SRC+1
:       rts

; next nibble: the high half of a new byte, then the low half of it
GETNIB: lda T0
        bpl @pend
        jsr GETB
        pha
        and #15
        sta T0
        pla
        lsr
        lsr
        lsr
        lsr
        rts
@pend:  ldx #$FF
        stx T0
        rts
.code
