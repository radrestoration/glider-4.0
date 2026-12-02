; ===================================================================== BBC disc I/O (HAL)
; HAL_LOADING: show the shadow buffer while main RAM is the load buffer (main screen
; untouched, but the room is about to change anyway)
HAL_LOADING:
        FARCALL FADEOUT         ; (far7.s) the old room stays (a wipe / cut follows) or fades to white
; the shadow buffer shown (a flip queued and waited for); also far7.s BONUSBOX
SHOWSHADOW:
        lda SHOWN
        bne LOADOK
        lda #1
        sta SHOWN
        sta PEND_D
        ldx BCY+1
        clc
        lda ST40LO,x
        adc BCX+1
        sta PEND_LO
        lda ST40HI,x
        adc #0
        sta PEND_HI
        lda TICKS
        sta TARGET
        lda #1
        sta PENDING
LOADWAIT:
:       lda PENDING             ; (the headless test flips here)
        bne :-
LOADOK: rts

; ---- disc files.  All the big ones are LZSA2-packed (tools/lzsa2.py, source/core/lzsa2.s):
; loaded so that they end at PACKEND, then unpacked in place (groups, to LOADBUF) or into
; bank 7 (backgrounds).  The decoder lives in bank 7 above the backgrounds (file DEC7).
; Names ":<d>.G<house><nn>", ":<d>.H<house>", ":<d>.B<n>": d is the drive (side)
; (houses: one file per house file, far7.s HOPEN; backgrounds: drive 0 of every disc)
PACKEND = $5800                 ; (the last 2 bytes of a packed file: its block's length)

; A = room - 1 -> its block of the house file, unpacked to LOADBUF (far7.s HROOM), unless it is there already
HAL_LOADGROUP:
        FARCALL HROOM
        rts

; NAMEBUF = a packed file: load it (it ends at PACKEND) and unpack to X/Y.  Bank 7 stays
; paged.
PACKLOAD:
        jsr PACKLD
        lda #7
        jsr HAL_PAGE
        jmp LZSA2

; ... the load only: SRC = the block, DP = X / Y
PACKLD: stx DP
        sty DP+1
        ldx #0
        ldy #0
        lda #1                  ; at its own address
        jsr OSLOAD
        sec                     ; the block starts at (end - 2) - its length
        lda #<(PACKEND-2)
        sbc PACKEND-2
        sta SRC
        lda #>(PACKEND-2)
        sbc PACKEND-1
        sta SRC+1
        rts

; A = prefix, X = drive, Y = number (ASCII): NAMEBUF := ":<X>.<A><Y>" CR
FNAME:  sta NAMEBUF+3
        stx NAMEBUF+1
        sty NAMEBUF+4
        lda #':'
        sta NAMEBUF
        lda #'.'
        sta NAMEBUF+2
        lda #13
        sta NAMEBUF+5
        lda #<NAMEBUF
        sta FILEBLK
        lda #>NAMEBUF
        sta FILEBLK+1
        rts

; OSFILE load of the name at FILEBLK: A = 0: to X/Y, else to the file's own address
OSLOAD: stx FILEBLK+2
        sty FILEBLK+3
        sta FILEBLK+6
        lda #$FF                ; high words &FFFF: I/O processor memory
        sta FILEBLK+4
        sta FILEBLK+5
        ldx #<FILEBLK
        ldy #>FILEBLK
        jsr OSFILE
        lda #$FF                ; the filing system paged its ROM
        sta CURBANK
        rts

; HAL: the game is over (core GAMEEND): the game-over overlay (gover.s, file GOVER) into
; the load buffer, and run.  The room build after it loads everything again.
HAL_GAMEOVER:
        FARCALL QUIET           ; (far7.s) no sound while the disc is read
        FARCALL HCLOSE          ; (the house file: gover.s opens it for the scores)
        lda #<GOVNAME
        sta FILEBLK
        lda #>GOVNAME
        sta FILEBLK+1
        lda #$FF                ; the group cache is gone
        sta CACHEDGRP
        ldx #<GOVERRUN
        ldy #>GOVERRUN
        lda #0
        jsr OSLOAD
        jsr GOVERRUN
        ldx #<CMD_TITLE         ; back to the title program: it loads over this one, nothing returns
        ldy #>CMD_TITLE
        jmp OSCLI
GOVNAME: .byte "GOVER",13       ; (drive 0: the default drive)
CMD_TITLE: .byte "RUN TITLE",13

; HAL: A = house file of the chain -> its header at HDR (core vars.s), its room index (far7.s HOPEN)
HAL_LOADHOUSE:
        sta HOUSE
        FARCALL HOPEN
        rts

; A = background 0-9 -> its packed file *SRLOADed into bank 7 (BGPACK), unless it is there already.
HAL_LOADBG:
        cmp CACHEDBG
        beq @rts
        sta CACHEDBG
        ora #'0'                ; (every disc has the backgrounds on drive 0)
        sta BGCMD+11
        ldx #<BGCMD
        ldy #>BGCMD
        jsr OSCLI
        lda #$FF                ; the filing system paged its ROM
        sta CURBANK
@rts:   rts
BGCMD:  .byte "SRLOAD :0.B0 "
        .byte .sprintf("%04X", BGPACK), " 7", 13

; A = 0 / 1: that half of the background in bank 7 -> unpacked to BGSRC; SRC / SRCY at its start
HAL_BGDEC:
        pha
        lda #7
        jsr HAL_PAGE
        sec                     ; the split block + 1: BGSWITCH counts the blocks down to it
        lda BGPACK
        adc #0
        sta BGBLKS
        clc
        lda #<(BGPACK+3)
        sta SRC
        lda #>(BGPACK+3)
        sta SRC+1
        pla
        beq :+
        lda BGPACK+1            ; the second half follows the first
        adc SRC
        sta SRC
        lda BGPACK+2
        adc SRC+1
        sta SRC+1
:       lda #<BGSRC
        sta DP
        lda #>BGSRC
        sta DP+1
        jsr LZSA2
        lda #<BGSRC
        sta SRC
        lda #>BGSRC
        sta SRC+1
        lda #0
        sta SRCY
        rts

; the room's cycle pictures into the cache: the chunk list the cycle block points at
; (tools/bbc_assets.py: [bank, address, length, bytes]..., 0)
HAL_ROOMREADY:
        lda #0
        sta BVALID
        sta BVALID+1
        sta EL_N
        sta EL_N+1
        lda CYBLK+1
        beq @rts
        sta PTR+1
        lda CYBLK
        sta PTR
        ldy #1
        lda (PTR),y
        sta SRC
        iny
        lda (PTR),y
        sta SRC+1
        ora SRC
        beq @rts
        clc
        lda SRC
        adc #<LOADBUF
        sta SRC
        lda SRC+1
        adc #>LOADBUF
        sta SRC+1
@chunk: ldy #0
        lda (SRC),y
        beq @rts
        jsr HAL_PAGE
        iny
        lda (SRC),y
        sta DP
        iny
        lda (SRC),y
        sta DP+1
        iny
        lda (SRC),y
        sta T0
        iny
        lda (SRC),y
        sta T1
        clc
        lda SRC
        adc #5
        sta SRC
        bcc :+
        inc SRC+1
:       ldy #0
@b:     lda T0
        bne :+
        lda T1
        beq @next
        dec T1
:       dec T0
        lda (SRC),y
        sta (DP),y
        iny
        bne @b
        inc SRC+1
        inc DP+1
        bne @b
@next:  tya
        clc
        adc SRC
        sta SRC
        bcc @chunk
        inc SRC+1
        bne @chunk
@rts:   rts
