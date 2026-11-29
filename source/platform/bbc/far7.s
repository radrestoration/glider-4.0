; ===================================================================== code in bank 7 (BBC)
; Bank 7 is free apart from the packed background at the end (platform.inc BGPACK) and the LZSA2 decoder
; (&BED0): file FAR7, *SRLOADed at &8000 by !BOOT, kept when the title program runs (it uses bank 4 only).
; Reached through FARCALL like bank 5's code: FARJSR picks the bank by the target (below &A400: bank 7).
; The code here may use the shadow RAM bit of ACCCON (it is not fetched from &3000-&7FFF) but must page no bank
; (it would page itself away): a routine that does needs main RAM or bank 5 (NEARCALL / FARRESTORE).
.segment "FAR7"

; shadow screen: white (the first room build shows it)
CLRSHADOW:
        sei
        lda ACCCON
        ora #4
        sta ACCCON
        cli
        lda #$58
        sta PTR+1
        ldy #0
        sty PTR
        tya
:       sta (PTR),y
        iny
        bne :-
        inc PTR+1
        bpl :-
        sei
        lda ACCCON
        and #$FB
        sta ACCCON
        cli
        rts

; (PTR) in main RAM -> (P2) in the shadow RAM, T1:T0 bytes (at least 1)
COPYSH: ldy #0
@l:     lda (PTR),y
        tax
        sei
        lda ACCCON              ; X: the shadow RAM
        ora #4
        sta ACCCON
        txa
        sta (P2),y
        lda ACCCON
        and #$FB
        sta ACCCON
        cli
        iny
        bne @c
        inc PTR+1
        inc P2+1
@c:     lda T0
        bne @d
        dec T1
@d:     dec T0
        lda T0
        ora T1
        bne @l
        rts

; ===================================================================== the windows' lightning
; The Mac (G-PlayActive.p MonitorStorm, DrawFlipScene): in a room with a window, every Randomize(300) ticks (the
; first after 120 + Randomize(120)) a bolt is drawn in the panes for three frames, then the panes go black and
; the thunder sounds.  The BBC flickers the whole screen instead: the paper and ink swap for the 1st and 3rd
; update of the flash (a bolt in the panes would need a drawing path of its own: bank 7 has the room for it, main
; RAM does not).  STORM: once per update (core LOGICEND); STORMINIT: at the end of a room's build.
STPH:   .res 1                  ; 0 waiting, 1-3 flashing
STWT:   .res 2                  ; the tick of the next flash
STB:    .res 1
STDL:   .res 2

STORMINIT:
        lda #0
        sta STPH
        lda HASWIN
        beq STORMRTS
        lda #120
        ldx #120
; A = base ticks, X = range: the next flash at GTICK + base + Randomize(range)
STSCHED:
        sta STB
        txa
        FARCALL RANDOMIZE
        clc
        adc STB
        sta STDL
        lda #0
        rol a
        sta STDL+1
        clc
        lda GTICK
        adc STDL
        sta STWT
        lda GTICK+1
        adc STDL+1
        sta STWT+1
STORMRTS:
        rts

STORM:  lda HASWIN
        beq STORMRTS
        lda ROOMON              ; (not while the room fades in or out)
        beq STORMRTS
        lda STPH
        bne @ph
        lda STWT                ; waiting: TickCount > time -> the flash
        cmp GTICK
        lda STWT+1
        sbc GTICK+1
        bcs STORMRTS
@ph:    inc STPH
        lda STPH
        cmp #4
        bcs @end
        and #1                  ; 1, 3: swapped; 2: as it was
        beq STORMNORM
        lda #7                  ; paper black, ink white
        ldx #0
        beq STPAL
@end:   lda #0
        sta STPH
        lda #0                  ; the next one: Randomize(300) (255 here) ticks on
        ldx #255
        jsr STSCHED
        SOUND 17                ; Thunder, as the Mac after the bolt
STORMNORM:
        lda #0                  ; paper white, ink black
        ldx #7
; A = the paper's physical colour EOR 7, X = the ink's: all 16 palette entries (logical colour 0: entries 0-7, 1: 8-15)
STPAL:  stx STDL
        ldy #8
:       sta ULAPAL
        clc
        adc #$10
        dey
        bne :-
        lda STDL
        ora #$80
        ldy #8
:       sta ULAPAL
        clc
        adc #$10
        dey
        bne :-
        rts

; (HAL_LOADING) the paper back to white, no flash going on
STORMOFF:
        lda #0
        sta STPH
        beq STORMNORM

; ===================================================================== no sound during disc access
; The vsync event's sound engine pages ROMs and the shadow RAM; while the DFS reads or writes that hung the Master
; (the high-score save, with the carriage return's sound still playing).  QUIET: wait up to ~1 s for the sound
; to end, then stop it; returns with the engine idle (or after a timeout: the vsync event may be off).
QUIET:  lda #4
        sta QTN
@try:   ldx #0
        ldy #0
@w:     lda SNDNEW
        ora SNDCUR
        beq @rts
        dex
        bne @w
        dey
        bne @w
        dec QTN
        beq @rts
        lda QTN
        cmp #1
        bne @try
        lda #SNDID_99           ; the last try: stop it
        sta SNDNEW
        bne @try
@rts:   rts
QTN:    .res 1

; ---------------------------------------------------------------- chain to the title, with a fault catcher
; (user 2026-11-29: "Bad program" after the high scores - BASIC says that for any BRK once the game has
; overwritten its program, so the real error is lost.)  CHAIN7 (from gover.s, the game over) points BRKV at
; gover.s CATCHS (main RAM, pages this bank, CATCH7) and runs the title; title.s STARTGAME puts the old vector
; back (PREF_OLDBRK) before the game loads.  Any error in *RUN TITLE or in the title shows its number, message
; and the address of the BRK (a message from a sideways ROM may read as garbage: the MOS pages the language).
CHAIN7: sei
        lda BRKV
        sta PREF_OLDBRK
        lda BRKV+1
        sta PREF_OLDBRK+1
        lda #<CATCHS
        sta BRKV
        lda #>CATCHS
        sta BRKV+1
        cli
        ldx #<CMDT
        ldy #>CMDT
        jsr OSCLI
        ldx #MSGRET-MSGS        ; (the title returned: should not happen)
        jsr CPRINT
        jmp CHALT
CMDT:   .byte "RUN TITLE",13

CATCH7: ldx #$FF
        txs
        lda ACCCON              ; main RAM for the CPU and the display
        and #$FA
        sta ACCCON
        ldx #MSGERR-MSGS
        jsr CPRINT
        ldy #0
        lda ($FD),y             ; the error number
        jsr CHEX
        ldx #MSGAT-MSGS
        jsr CPRINT
        lda $FD                 ; the BRK itself: one before the error number
        sec
        sbc #1
        tax
        lda $FE
        sbc #0
        jsr CHEX
        txa
        jsr CHEX
        ldx #MSGNL-MSGS
        jsr CPRINT
        ldy #1                  ; the message
:       lda ($FD),y
        beq :+
        jsr OSWRCH
        iny
        bne :-
:       ldx #MSGEND-MSGS
        jsr CPRINT
CHALT:  jmp CHALT

CHEX:   pha
        lsr a
        lsr a
        lsr a
        lsr a
        jsr @dig
        pla
        and #15
@dig:   cmp #10
        bcc :+
        adc #6
:       adc #'0'
        jmp OSWRCH

; X = offset of a 0-terminated message in MSGS
CPRINT: lda MSGS,x
        beq :+
        jsr OSWRCH
        inx
        bne CPRINT
:       rts

MSGS:
MSGERR: .byte 22,7,"Glider: error &",0
MSGAT:  .byte " at &",0
MSGNL:  .byte 13,10,0
MSGEND: .byte 13,10,10,"Please note this down for the port.",0
MSGRET: .byte 22,7,"Glider: the title program returned.",0
