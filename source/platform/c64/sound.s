; ===================================================================== sound effects (C64)
; Some of the Mac's sounds on SID voice 1 (tools/c64_sound.py: the BBC's 20 ms frames with SID frequencies; the
; ones that fit).  No resident room for the engine: it and the scripts are a window of every room file without a
; mirror, at SNDWIN ($9D80-$9FFF, link.cfg SNDMEM; tools/c64_assets.py room_file), above the vent markers' code.
; Its state lives in the window too, so every room load starts it afresh.
;   SOUND n (platform.inc)  lda #SNDC_n / sta SNDNEW: only the sounds that are in (build/c64/sound_ids.inc)
;   SNDROOM (room build, CYINIT)  SNDOK := the window holds this engine (its signature byte: a mirror room's
;                           window is mirror.s; tools/c64_assets.py checks the byte differs)
;   the raster IRQ (main.s IRQBODY)  jsr SNDWIN+1 while SNDOK: a frame every 20 ms (NTSC: 5 IRQs of 6)
;   HAL_LOADING: the volume to 0 (the IRQ is off during a load); the overlay (title / game over): SNDOK := 0
; Request rules as the BBC: the same sound goes on, the low ones (Little Tick, Click) are dropped while another
; plays, anything else cuts the sound off.
V1FL    = $D400
V1FH    = $D401
V1PWL   = $D402
V1PWH   = $D403
V1CTL   = $D404
V1AD    = $D405
V1SR    = $D406
SIDVOL  = $D418
SNDSIG  = $5A                   ; SNDWIN+0

.segment "SNDCODE"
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

.include "sound_data.inc"

; ---------------------------------------------------------------- room build (the build window)
.segment "BUILDWIN"
SNDROOM:
        ldx #0
        lda SNDWIN
        cmp #SNDSIG
        bne :+
        inx
:       stx SNDOK
        rts
.code
