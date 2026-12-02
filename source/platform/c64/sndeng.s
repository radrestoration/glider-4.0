; the C64 sound engine (sound.s), at SNDWIN
        .byte SNDSIG
; (from the raster IRQ, $01 = $36)
SNDIRQ: lda ISNTSC
        beq @go
        dec SSKIP
        bpl @go
        lda #5
        sta SSKIP
        rts
@go:    lda SNDNEW
        beq @run
        ldx #0
        stx SNDNEW
        ldx SCUR
        beq @start              ; nothing playing
        cmp SCUR
        beq @run
        cmp #SND_LOWN+1         ; a low one: dropped
        bcc @run
@start: sta SCUR
        asl a
        tax
        lda STAB-2,x            ; (the byte before the script: RDB steps first)
        sta RDA+1
        lda STAB-1,x
        sta RDA+2
        lda #0
        sta SHOLD
        sta V1AD                ; attack 0, decay 0, sustain 15, release 0: the volume is $D418's
        lda #$F0
        sta V1SR
@run:   lda SCUR
        beq @rts
        lda SHOLD
        beq @tok
        dec SHOLD
@rts:   rts
@tok:   jsr RDB
        tax
        bmi @nt
        and #$40                ; pulse: the frequency if new
        beq :+
        jsr RDB
        sta V1FL
        jsr RDB
        sta V1FH
:       lda #$00                ; 50 %
        ldy #$08
@pulse: sta V1PWL
        sty V1PWH
        lda #$41
@ctl:   sta V1CTL
        txa
        and #15
        tay
        lda VOLT,y
        sta SIDVOL
        rts
@nt:    cpx #$B0
        bcc @noise
        beq @end
        cpx #$C0
        bcs @c
        jsr RDB                 ; bass: pulse 1/15 (273 / 4096), the frequency
        sta V1FL
        jsr RDB
        sta V1FH
        dex                     ; ($B1 + attenuation)
        lda #$11
        ldy #$01
        bne @pulse
@noise: txa
        lsr a
        lsr a
        lsr a
        lsr a
        and #3
        tay
        lda NZF,y
        sta V1FL
        lda #0
        sta V1FH
        lda #$81
        bne @ctl
@c:     txa
        and #$1F                ; $C0 silence / $E0 hold: this frame and NNNNN more
        sta SHOLD
        cpx #$E0
        bcs @rts
        lda #0
        sta SIDVOL
        rts
@end:   lda #0
        sta SCUR
        sta SIDVOL
        lda #$40
        sta V1CTL               ; gate off
        rts

; A = the next script byte (flags set); X, Y kept
RDB:    inc RDA+1
        bne RDA
        inc RDA+2
RDA:    lda $FFFF
        rts

SCUR:   .byte 0                 ; (the window's own state: fresh with every room file)
SHOLD:  .byte 0
SSKIP:  .byte 5

; SNDBASS (the Mac's DoTheBass, as the BBC's sound.s): once an update, the duh-dum (30) every
; (256 - loopsThruRoom) / 8 + 14 updates, 14 once the room has taken 256
BASS:   inc SNDBASSN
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
SNDBASSN: .byte 0

.include "sound_data.inc"
; the room's table: a word per id (its script - 1), written by tools/c64_assets.py at SNDTAB
.assert * <= SNDTAB, error, "the sound engine runs into its table"
STAB = SNDTAB

