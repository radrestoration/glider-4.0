; ===================================================================== sound effects (C64)
; The Mac's sounds on SID voice 1 (tools/c64_sound.py: the BBC's 20 ms frames with SID frequencies).  No resident
; room for the engine: it comes with every room file, in the play-time window at SNDWIN (the top of it, link.cfg
; SNDMEM), with the room's script table (STAB) after it and the scripts in the window's gaps (tools/c64_assets.py:
; the ones the room can make first, then as many others as fit, c64_sound.PRIORITY first).  Its state lives in the
; window too, so every room load starts it afresh.
;   SOUND n (platform.inc)  lda #SNDC_n / sta SNDNEW (every sound has an id; one not in this room plays nothing)
;   SNDROOM (room build, CYINIT)  SNDV / SNDBV := jmp to the engine whose signature byte is there, or rts
;   the raster IRQ (main.s IRQBODY)  jsr SNDV: a frame every 20 ms (NTSC: 5 IRQs of 6)
;   SOUNDBASS (core LOGICEND)  jsr SNDBV; SOUNDMUSIC (the room built): SOUND 29
;   HAL_LOADING: the volume to 0 (the IRQ is off during a load); the overlay (title / game over): SNDV := rts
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

; ---------------------------------------------------------------- the engine
.segment "SNDCODE"
.scope SNDA
.include "sndeng.s"
.endscope

; ---------------------------------------------------------------- the music: every room's (the copy
; at $C800, wipe.s WIPECOPY; tools/c64_sound.py: build/c64/sndcommon.bin, its script; tools/c64_assets.py points
; each room's table at them)
.segment "PLAYCOPY"
SNDCOM: .incbin "sndcommon.bin"

; ---------------------------------------------------------------- room build (the build window)
.segment "BUILDWIN"
; SNDV / SNDBV (zero page: jsr from the IRQ / once an update) := jmp to this room file's engine, or rts (no engine:
; the window holds something else)
SNDROOM:
        lda SNDWIN
        cmp #SNDSIG
        beq @set
        lda #$60
        sta SNDV
        sta SNDBV
        rts
@set:   lda #$4C
        sta SNDV
        sta SNDBV
        lda #<SNDA::SNDIRQ
        sta SNDV+1
        lda #>SNDA::SNDIRQ
        sta SNDV+2
        lda #<SNDA::BASS
        sta SNDBV+1
        lda #>SNDA::BASS
        sta SNDBV+2
        rts
.code
