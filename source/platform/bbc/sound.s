; ===================================================================== sound effects (BBC)
; The Mac's sampled sounds as SN76489 scripts (tools/sound_pack.py: one frame every 20 ms, a tone
; or noise per frame).  The core asks for a sound with SOUND n (platform.inc: the number goes to
; SNDNEW); the vsync event (main.s EVT) pages bank 5 and calls SNDTICK (below, bank 5), which sets ACCCON X
; and calls SNDRUN, the engine, which lives in the shadow RAM tail (with X set the CPU fetches
; &3000-&7FFF from the shadow RAM; file SND, loaded at start-up) - bank 5 has no room for it.  SNDRUN
; starts the requested sound and writes its next frame to the chip straight from the interrupt.
; The scripts are in three places, a sound whole in one: the shadow RAM tail after the engine
; (SNDDS), the end of bank 6 (&BF50-&BFFF, file SND6, SNDD6) and bank 7 (SNDD7, after its code, in file FAR7):
; RDB pages them for each byte.
; A request while a sound plays: the same sound goes on, clicks / ticks (Mac 18, 21, 26: engine
; ids 1-3) are dropped, anything else cuts the old sound off.
SN_ORB  = $FE40                 ; system VIA: port B bits 0-3 address the latch, bit 3 the data:
SN_DDRA = $FE43                 ;   $00 = the chip's /WE low, $08 = high; port A = the data lines
SN_ORA  = $FE4F

.segment "FARCODE2"
; (called with bank 5 paged; keeps X and Y)
SNDTICK:
        lda PREF_SOUND          ; the title's sound switch: 1 = off: requests are dropped (2: no room music)
        cmp #1
        bne @on
        lda #0
        sta SNDNEW
        rts
@on:    txa
        pha
        tya
        pha
        lda ACCCON              ; X: the shadow RAM tail is the engine
        pha
        ora #4
        sta ACCCON
        jsr SNDRUN
        pla
        sta ACCCON
        pla
        tay
        pla
        tax
        rts

; BumpTheBass: the Mac's duh-dum, faster as the bonus time runs out (G-PlayActive.p 2701), once per update:
; every (256 - loopsThruRoom) div 8 + 14 updates (14 at the quickest)
; (the Mac's DoTheBass plays it only with the music on, G-GlobalUtils.p: PREF_SOUND 0 here)
SNDBASS:
        lda PREF_SOUND
        bne @rts
        inc SNDBASSN
        lda LOOPS+1
        bne @min
        lda LOOPS
        eor #$FF
        sec
        adc #0                  ; 256 - LOOPS, C = 1 for 256
        ror a
        lsr a
        lsr a
        clc
        adc #14
        bne @cmp
@min:   lda #14
@cmp:   cmp SNDBASSN
        beq :+
        bcs @rts
:       lda #0
        sta SNDBASSN
        SOUND 30
@rts:   rts

.segment "SNDCODE"
SNDRTS: rts

SNDRUN: lda SNDNEW
        beq @run
        ldx #0
        stx SNDNEW
        ldx SNDCUR
        beq @start              ; nothing playing
        cmp SNDCUR
        beq @run
        cmp #4                  ; ids 1-3: the clicks and ticks (tools/sound_pack.py)
        bcc @run
@start: sta SNDCUR
        asl a
        tax
        lda SNDTAB-2,x          ; (the byte before the script: RDB steps first)
        sta SNDPTR
        lda SNDTAB-1,x
        sta SNDPTR+1
        lda #0
        sta SNDHOLD
        lda #$FF                ; the noise rate is not set
        sta SNDNR
@run:   lda SNDCUR
        beq SNDRTS
        lda SNDHOLD
        beq @tok
        dec SNDHOLD
        rts
@tok:   lda #$FF                ; (the keyboard scan sets the data direction register to its own)
        sta SN_DDRA
        jsr RDB                 ; the next token of the script (tools/sound_pack.py)
        tax
        bmi @nt
        lda #$FF                ; tone: noise off, the period if it is new, the attenuation
        sta SNDNR
        jsr SNOUT
        txa
        and #$40
        beq @att
        stx SNDT
        jsr RDB
        pha
        and #15
        ora #$80
        jsr SNOUT
        pla
        lsr a
        lsr a
        lsr a
        lsr a
        sta SNDHI
        lda SNDT
        and #$30
        ora SNDHI
        jsr SNOUT
        ldx SNDT
@att:   txa
        and #15
        ora #$90
        jmp SNOUT
@nt:    cpx #$B0
        bcc @nz
        beq @end
        cpx #$C0
        bcs @c
        stx SNDT                ; bass ($B1 + attenuation, N): periodic noise clocked by tone 2 (silent), period N:
        lda #$9F                ;   125,000 / (15 N) Hz - the BBC chip's 15 bit register (smspower.org SN76489)
        jsr SNOUT
        jsr RDB
        pha
        and #15
        ora #$C0
        jsr SNOUT
        pla
        lsr a
        lsr a
        lsr a
        lsr a
        jsr SNOUT
        lda #3
        cmp SNDNR               ; (writing the noise control resets the register: only on a change)
        beq :+
        sta SNDNR
        lda #$DF
        jsr SNOUT
        lda #$E3                ; periodic, rate from tone 2
        jsr SNOUT
:       lda SNDT                ; $F0 | (token & 15) - 1 = the attenuation
        ora #$F0
        sec
        sbc #1
        jmp SNOUT
@nz:    lda #$9F                ; noise: tone off, the rate if it changed, the attenuation
        jsr SNOUT
        txa
        lsr a
        lsr a
        lsr a
        lsr a
        and #3
        cmp SNDNR
        beq :+
        sta SNDNR               ; the noise is shifted by tone 2 (silent), period NZPER: the low, rumbling noise of
        lda #$DF                ;   the previews the user chose (the chip's fixed rates, 7.8 / 3.9 / 2 kHz, hiss)
        jsr SNOUT
        ldy SNDNR
        lda NZLO,y
        jsr SNOUT
        ldy SNDNR
        lda NZHI,y
        jsr SNOUT
        lda #$E7                ; white noise, rate from tone 2
        jsr SNOUT
:       txa
        and #15
        ora #$F0
        jmp SNOUT
@c:     cpx #$C0
        bcc @end
        txa
        and #$1F                ; $C0 silence / $E0 hold: this frame and NNNNN more
        sta SNDHOLD
        cpx #$E0
        bcc SNDOFF
        rts
@end:   lda #0
        sta SNDCUR
SNDOFF: lda #$FF                ; all four channels off
        sta SNDNR
        ldx #$9F
:       txa
        jsr SNOUT
        txa
        clc
        adc #$20
        tax
        bcc :-
        rts

NZLO:   .byte $C0 | (512 & 15), $C0 | (1023 & 15), $C0 | (1023 & 15)    ; tone 2 periods (tools/sound_synth.py NZPER)
NZHI:   .byte 512 >> 4, 1023 >> 4, 1023 >> 4

; A = byte to the sound chip (A and X are left alone)
SNOUT:  sta SN_ORA
        ldy #0
        sty SN_ORB              ; /WE low ...
        jsr SNDRTS              ; (12 cycles)
        ldy #8
        sty SN_ORB              ; ... and high: the chip takes the byte
        rts

; A = the next script byte (flags set), from the shadow RAM (X is set), bank 7 (code area, below &A400) or the end
; of bank 6; changes X, Y
RDB:    inc SNDPTR
        bne :+
        inc SNDPTR+1
:       ldy #0
        lda SNDPTR+1
        bmi @bank
        lda (SNDPTR),y
        rts
@bank:  ldx #7
        cmp #$A4
        bcc @pg
        ldx #6
@pg:    stx ROMSEL              ; (the engine runs from the shadow RAM: any bank may be paged)
        lda (SNDPTR),y
        tay
        lda #FARBANK
        sta ROMSEL
        tya
        rts

.include "sound_data.inc"
