; shared by the game-over overlay (gover.s) and the title program (title/title.s):
; text and pixel drawing (gfx.s) and the high-score table (scores.s).  The includer
; defines the zero page names of core/vars.s (SRC DP P2 PTR SCR VP T0 T1 T2 T5 T6), the
; tables of bbc_data.inc (ROWLO ROWHI), HAL_PAGE, and the font of platform.inc, expands
; GFXVARS / SCOREVARS in a BSS segment, and includes gfx.s / scores.s in a code segment.
OSRDCH  = $FFE0
BRKV    = $0202
SCLEN   = 20*56                 ; SCORES: per entry score 4, level 2, name 25, room 25

.macro PSTR s
        .byte .strlen(s), s
.endmacro


; variables of gfx.s
.macro GFXVARS
TGTOFF: .res 1                  ; 0: the screen (&5800), $28: bank 4 (&8000)
INK:    .res 1                  ; 0 black, 1 white
SCALE:  .res 1                  ; 1-4
PX:     .res 2
PY:     .res 1
PX0:    .res 2                  ; text pen (left, top)
PY0:    .res 1
XMAX:   .res 2                  ; text clipped at this x
GLY:    .res 8
GW:     .res 1
GC:     .res 1
GR:     .res 1
GB:     .res 1
GCOL:   .res 1
ADV:    .res 1
BX:     .res 2
BY:     .res 1
DX:     .res 1
DY:     .res 1
SLEN:   .res 1
SI:     .res 1
NI:     .res 1
NTMP:   .res 8
NSTR:   .res 9
.endmacro
; variables of scores.s
.macro SCOREVARS
GO_SP:  .res 1
OLDBRK: .res 2
GOBLK:  .res 18
GO_RANK: .res 1
GO_I:   .res 1
GO_K:   .res 1
SCBUF:  .res SCLEN
.endmacro
