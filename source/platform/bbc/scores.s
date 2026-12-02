; ===================================================================== high scores
; (shared: see gfx.inc)  SCORES = 20 entries of 56 bytes: score (4), rooms passed (2),
; name (length + 24), room name (length + 24).
.ifdef PLATFORM_C64
.macro ROWY                     ; A = 16 + GO_I * 9
        lda GO_I
        asl
        asl
        asl
        adc GO_I
        adc #16
.endmacro
.macro INVY                     ; Y = the first line, X = lines to invert for row GO_RANK
        lda GO_RANK
        asl
        asl
        asl
        adc GO_RANK
        adc #15
        tay
        ldx #HIROWH
.endmacro
.else
.macro ROWY                     ; A = 16 + GO_I * 12
        lda GO_I
        asl
        adc GO_I
        asl
        asl
        adc #16
.endmacro
.macro INVY
        lda GO_RANK
        asl
        adc GO_RANK
        asl
        asl
        adc #14
        tay
        ldx #12
.endmacro
.endif

; X = entry -> PTR = SCBUF + X * 56
SCENT:  lda #<SCBUF
        sta PTR
        lda #>SCBUF
        sta PTR+1
        cpx #0
        beq @rts
:       clc
        lda PTR
        adc #56
        sta PTR
        bcc :+
        inc PTR+1
:       dex
        bne :--
@rts:   rts

; ---------------------------------------------------------------- SCORES file
LOADSC:
.ifdef PLATFORM_C64
        jsr SCLOADP             ; (ovl.s: KERNAL LOAD) C=1: no file
.else
        lda #$40
        jsr SCBLK
.endif
        bcc :+
        ldx #0                  ; no file: an empty table
        txa
@z:     sta SCBUF,x
        sta SCBUF+$100,x
        sta SCBUF+$200,x
        sta SCBUF+$300,x
        sta SCBUF+$360,x
        inx
        bne @z
:       rts

.ifdef PLATFORM_C64
SAVESC = SCSAVEP                ; (ovl.s: KERNAL SAVE)
.else
SAVESC: lda #$C0                ; (open for update)
        ; fall into SCBLK
; A = $40: SCBUF <- the house's high scores, $C0: SCBUF -> them.  They are the first SCLEN bytes of the chain's
; first house file (H<chain letter>0, on the drive PREF_HDRV bit 0 says: far7.s HOPEN; tools/bbc_assets.py
; house_files).  C=1: no file, or a disc error (write protected ...) instead of a BRK.
SCBLK:  sta GO_K
        jsr SCSETN
        lda #<SCIO
        ldx #>SCIO
        jmp SAFE
; SCNAME := the chosen house's first file
SCSETN: lda PREF_HOUSE
        clc
        adc #'A'
        sta SCNAME+4
        lda PREF_HDRV
        and #1
        asl a
        ora #'0'
        sta SCNAME+1
        rts
; A/X = a routine: called with BRKV caught - C=1 back if it ended in a BRK (the error is dropped)
SAFE:   sta SAFEJ+1
        stx SAFEJ+2
        lda BRKV
        sta OLDBRK
        lda BRKV+1
        sta OLDBRK+1
        sei
        lda #<GOBRK
        sta BRKV
        lda #>GOBRK
        sta BRKV+1
        cli
        tsx
        stx GO_SP
        jsr SAFEJ
GORET:  php
        sei
        lda OLDBRK
        sta BRKV
        lda OLDBRK+1
        sta BRKV+1
        cli
        lda #$FF
        sta CURBANK
        plp
        rts
GOBRK:  ldx GO_SP
        txs
        sec
        bcs GORET
SAFEJ:  jmp $FFFF

; (SAFE) the file open, SCLEN bytes read / written, closed: C=1 if there is no such file
SCIO:   lda GO_K
        ldx #<SCNAME
        ldy #>SCNAME
        jsr OSFIND
        tay
        bne :+
        sec
        rts
:       sty GO_I
        lda #<SCBUF
        sta PTR
        lda #>SCBUF
        sta PTR+1
@b:     ldy GO_I
        bit GO_K
        bmi @w
        jsr OSBGET
        ldy #0
        sta (PTR),y
        jmp @n
@w:     ldy #0
        lda (PTR),y
        ldy GO_I
        jsr OSBPUT
@n:     inc PTR
        bne :+
        inc PTR+1
:       lda PTR
        cmp #<(SCBUF+SCLEN)
        bne @b
        lda PTR+1
        cmp #>(SCBUF+SCLEN)
        bne @b
        lda #0
        ldy GO_I
        jsr OSFIND
        clc
        rts
SCNAME: .byte ":0.HA0",13

BLKSC:  lda #<SCBUF
        ldy #>SCBUF
; A/Y = address -> GOBLK+X (4 bytes, high word &FFFF)
BLKADR: sta GOBLK,x
        tya
        sta GOBLK+1,x
        lda #$FF
        sta GOBLK+2,x
        sta GOBLK+3,x
        rts
.endif

; ---------------------------------------------------------------- DrawHiScores
HDCOLS: .byte 2, 22, 120, 168, 212      ; Rank, Name, Room #, Score, Room Name
DRAWHI: lda #0
        sta TGTOFF
        sta INK
        jsr FILL
        lda #1
        sta SCALE
        jsr XMAXALL
        ldx #0
@h:     stx GO_K
        lda HDCOLS,x
        tax
        ldy #2
        jsr PEN
        ldx GO_K
        lda HDLO,x
        pha
        lda HDHI,x
        tax
        pla
        jsr OPSTRA
        ldx GO_K
        inx
        cpx #5
        bne @h
        ldy #12                 ; a line under the headings
        jsr HLINE
        lda #0
        sta GO_I
@row:   ROWY                    ; y = 16 + i * HIROWH
        sta GO_K
        ldx GO_I                ; rank, right-aligned at 16
        inx
        stx NUM
        lda #0
        sta NUM+1
        sta NUM+2
        jsr NUMSTR
        lda #16
        jsr RALIGN
        ldx GO_I
        jsr SCENT
        ldx #22                 ; name (to 116)
        ldy GO_K
        jsr PEN
        lda #116
        sta XMAX
        lda #0
        sta XMAX+1
        lda PTR
        clc
        adc #6
        pha
        lda PTR+1
        adc #0
        tax
        pla
        jsr OPSTRA
        jsr XMAXALL
        ldx GO_I                ; rooms passed ('+': completed)
        jsr SCENT
        ldy #4
        lda (PTR),y
        sta NUM
        iny
        lda (PTR),y
        sta NUM+1
        lda #0
        sta NUM+2
        ora NUM
        ora NUM+1
        bne :+
        lda #1
        sta NSTR
        lda #'+'
        sta NSTR+1
        bne :++
:       jsr NUMSTR
:       lda #150
        jsr RALIGN
        ldx GO_I                ; score, right-aligned at 204
        jsr SCENT
        ldy #2
:       lda (PTR),y
        sta NUM,y
        dey
        bpl :-
        jsr NUMSTR
        lda #204
        jsr RALIGN
        ldx GO_I                ; room name (to 319)
        jsr SCENT
        ldx #212
        ldy GO_K
        jsr PEN
        lda PTR
        clc
        adc #31
        pha
        lda PTR+1
        adc #0
        tax
        pla
        jsr OPSTRA
        inc GO_I
        lda GO_I
        cmp #20
        beq :+
        jmp @row
:       lda GO_RANK             ; the new entry (20+: none): InvertRect
        cmp #20
        bcc :+
        rts
:       INVY                    ; its row, inverted
:       jsr INVLINE
        iny
        dex
        bne :-
        rts
HDLO:   .byte <STR_RANK, <STR_NAMEH, <STR_ROOMN, <STR_SCORE, <STR_ROOMNAME
HDHI:   .byte >STR_RANK, >STR_NAMEH, >STR_ROOMN, >STR_SCORE, >STR_ROOMNAME
STR_RANK: PSTR "Rank"
STR_NAMEH: PSTR "Name"
STR_ROOMN: PSTR "Room #"
STR_SCORE: PSTR "Score"
STR_ROOMNAME: PSTR "Room Name"

