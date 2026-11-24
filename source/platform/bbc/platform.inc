; BBC Master platform constants (see core/core.inc for the contract)
WIN_COLS = 40                   ; Mode 4: 320 x 256
WIN_ROWS = 32
STRIP_LINES = 8                 ; status strip: top cell row
LOADBUF = $3000                 ; group file: main RAM &3000-&57FF (below the screen), cached
BGROWS  = $7E00                 ; room build scratch: bottom of the main screen (shadow shown)
BGSRC   = $8000                 ; packed (PackBits rows) background: bank 7 (unpacked there, cached)
BGBANK  = 7
; bank 5: guard &8000-&8001, room columns 40-63 &8002-&A041, then:
STRIPIMG = $A100                ; 320-byte strip image (one cell row, screen layout)
FONTD   = $A400                 ; strip font (build/data/FONT, *SRLOADed at boot): glyph rows
FONTW   = FONTD + 800           ;   and widths (tools/font.py: 100 characters)
FONTBANK = 5
; picture cache (tools/bbc_assets.py, filled by HAL_ROOMREADY): bank 5 &BC00-&BFFF
; (CBASE, SHREDI, CHDR, pictures) and bank 4 &B5C2-&BFFF (pictures)
CBASE   = $BC00                 ; per cycle slot: cache image of its picture 0;
ANBASE  = CBASE+14              ;   then the room's enemy picture 0
SHREDI  = $BC10                 ; per x & 7: cache image of the shredded glider ($FF none)
CHDR    = $BC18                 ; per cache image: W, bank, address (desc, then bytes)
CACHEBANK = 5
; burning glider (build/bbc/BURN, 32 images): loaded into shadow RAM at BURNHDR at boot;
; the one being drawn is copied to BURNBUF (bank 5, after the strip image)
BURNHDR = $3000
BURNBUF = $A240                 ; .. &A381
FLTBUF  = $A382                 ; floating score: cache image 3, 5 columns x 10 lines
                                ;   (10 descriptor bytes, 100 bytes) .. &A3EF
BURNIMG = $FF                   ; DRAWSPR / SETDESC image number of BURNBUF
; rubber band: cache images 0-2 (CHDR entries set by BANDINIT), 3 columns x 7 lines
; each at BANDBUF + 48 * frame (6 descriptor bytes, then column bytes), shifted for
; the band in flight by BANDMAKE (a band moves 16 px a pass: its shift never changes)
BANDBUF = $A042                 ; .. &A0D1 (after room column 63, before STRIPIMG)
FARBANK = 5                     ; FARCODE (shared logic) lives in bank 5 from &A7A0:
                                ; build/bbc/B5 = font + FARCODE, *SRLOADed at &A400

; core code in the FARCODE segment is reached through the trampoline (main.s FARJSR):
; A, X, Y and flags pass through both ways, the bank paged before is paged back after
.macro FARCALL target
        jsr FARJSR
        .word target
.endmacro
; far code calling main-RAM code that pages other banks (BUILDROOM, REMOVEITEM, HLINE2):
; a plain call - the callee ends with FARRESTORE, because the instruction after the jsr is
; fetched from bank 5's address range: whatever is paged when the callee returns has to
; be bank 5 already (it cannot be restored from there)
.macro NEARCALL target
        jsr target
.endmacro
ROOMSPERFILE = 2                ; room files hold two rooms (core rooms.s BUILDROOM)
.macro FARRESTORE
        lda #FARBANK
        jsr HAL_PAGE
.endmacro

OSWRCH  = $FFEE
OSBYTE  = $FFF4
OSWORD  = $FFF1
OSCLI   = $FFF7
OSFILE  = $FFDD
EVNTV   = $0220
ROMSEL  = $FE30
ROMSEL_SH = $F4
ACCCON  = $FE34
CRTC_A  = $FE00
CRTC_D  = $FE01
ULAPAL  = $FE21
UV_T2L  = $FE68
UV_T2H  = $FE69
UV_ACR  = $FE6B
UV_IFR  = $FE6D
UV_IER  = $FE6E
