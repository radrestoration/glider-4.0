; shared by the game-over overlay (gover.s) and the title program (title/title.s):
; text and pixel drawing (gfx.s) and the high-score table (scores.s).  The includer
; defines the zero page names of core/vars.s (SRC DP P2 PTR SCR VP T0 T1 T2 T5 T6), the
; tables of bbc_data.inc (ROWLO ROWHI), HAL_PAGE, and the font of platform.inc, expands
; GFXVARS / SCOREVARS in a BSS segment, and includes gfx.s / scores.s in a code segment.
.ifndef GFX_INC
GFX_INC = 1
SCLEN   = 20*56                 ; SCORES: per entry score 4, level 2, name 25, room 25

.macro PSTR s
        .byte .strlen(s), s
.endmacro

; ---------------------------------------------------------------- platform
; The BBC (default): Mode 4 at &5800, 256 lines, the hidden picture in bank 4 at screen + &2800,
; the font in bank 5, 50 Hz TICKS.  The C64 overlay (platform/c64/ovl.s) defines PLATFORM_C64
; and its own values first (hires bitmap, 200 lines, all in main RAM, 60 Hz = the Mac's ticks).
.ifndef PLATFORM_C64
OSRDCH  = $FFE0
BRKV    = $0202
SCRHI   = $58                   ; the screen: high byte, pages, lines
SCRPAGES = 40
SCRH    = 256
VOFF    = $28                   ; the hidden picture = the screen + VOFF pages (bank 4)
BLKROWS = 16                    ; DissBlocks: rows of 16 x 16 blocks
HIROWH  = 12                    ; DrawHiScores: line pitch
.macro FONTPAGE                 ; make the font visible
        lda #CACHEBANK
        jsr HAL_PAGE
.endmacro
.macro TGTPAGE                  ; make the hidden picture visible
        lda #4
        jsr HAL_PAGE
.endmacro
.endif

; n Mac ticks (60 Hz) in TICKS units: 50 Hz vsyncs on the BBC
.macro TK n
.ifdef PLATFORM_C64
        lda #n
.else
        lda #(n*5+3)/6
.endif
.endmacro

; A = screen line (one byte): to label if it is not on the screen (only the C64 needs it)
.macro YCHK label
.if SCRH < 256
        cmp #SCRH
        bcs label
.endif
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
; variables of title_spr.s (the fast flyer drawing)
.macro TSPRVARS
OLDC:   .res 2                  ; each flyer's byte column on the screen ($80: none)
ANBOTH: .res 1                  ; ANIMN 0 drew both (close together)
FS_BASE: .res 1                 ; DRAWFAST: the plane over the glider (0: all on clean)
FS_LN:  .res 1
FS_I08: .res 1
FS_XR:  .res 1
FS_EC:  .res 1
FS_EI:  .res 1
FS_COL: .res 1
FS_COFF: .res 2
FS_R:   .res 1
FS_I0:  .res 1
FS_I1:  .res 1
FS_D:   .res 2
.endmacro
; variables of scores.s
.macro SCOREVARS
GO_SP:  .res 1
OLDBRK: .res 2
GOBLK:  .res 18
GO_RANK: .res 1
GO_I:   .res 1
GO_K:   .res 1
.ifdef PLATFORM_C64
SCBUF:  .res SCLEN
.else
SCBUF:  .res SCLEN + 8          ; + the preferences (title.s SCPREF)
.endif
.endmacro
.endif
