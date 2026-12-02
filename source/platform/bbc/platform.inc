; BBC Master platform constants (see core/core.inc for the contract)
WIN_COLS = 40                   ; Mode 4: 320 x 256
WIN_ROWS = 32
STRIP_LINES = 8                 ; status strip: top cell row
LOADBUF = $3000                 ; group file: main RAM &3000-&57FF (below the screen), cached
BGROWS  = $7E00                 ; room build scratch: bottom of the main screen (shadow shown)
BGSRC   = $5800                 ; the background's PackBits rows, one half at a time: the main screen's RAM (shadow shown)
BGBANK  = 4                     ; (a bank to page while its rows are scattered: any room bank)
BGPACK  = $A6D0                 ; the packed background (tools/bbc_assets.py bg_file) stays in bank 7 up to the decoder
BGEND   = $7A00                 ; (its disc file is loaded to end here, then copied to BGPACK)
; bank 5: guard &8000-&8001, room columns 40-63 &8002-&A041, then:
STRIPIMG = $A100                ; 320-byte strip image (one cell row, screen layout)
FONTD   = $A400                 ; strip font (build/data/FONT, *SRLOADed at boot): glyph rows
FONTW   = FONTD + 752           ;   and widths (tools/font.py: 94 characters)
FONTBANK = 5
; picture cache (tools/bbc_assets.py, filled by the room build): bank 5 &BF60-&BFFF (CBASE, SHREDI, CHDR: 34
; entries), pictures in bank 4 &B5C2-&BFFF and bank 7 &9E00-&A3EF (CACHE7)
CBASE   = $BF60                 ; per cycle slot: cache image of its picture 0;
ANBASE  = CBASE+14              ;   then the room's enemy picture 0
SHREDI  = $BF70                 ; per x & 7: cache image of the shredded glider ($FF none)
CHDR    = $BF78                 ; per cache image: W, bank, address (desc, then bytes)
CACHE7  = $9E00                 ; (FAR7's code and data end below it: link.cfg FAR7M)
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
ROOMSPERFILE = 1                ; one room a block of the house file (core rooms.s BUILDROOM; far7.s HROOM)
ROOMPACKEND = $7E00             ; a room's packed block ends here (main screen RAM, not shown while a room is built),
                                ;   unpacked to LOADBUF: its data ends by &5800, its picture list may run on past it
.macro FARRESTORE
        lda #FARBANK
        jsr HAL_PAGE
.endmacro

OSWRCH  = $FFEE
OSBYTE  = $FFF4
OSWORD  = $FFF1
OSCLI   = $FFF7
OSFILE  = $FFDD
OSFIND  = $FFCE
OSARGS  = $FFDA
OSBGET  = $FFD7
OSBPUT  = $FFD4
EVNTV   = $0220
; SOUND n: a sound effect (the Mac's DoTheSound(n)); changes A

.include "sound_ids.inc"
.macro SOUND n
        lda #.ident(.sprintf("SNDID_%d", n))
        sta SNDNEW
.endmacro
; SOUNDFREE n: SOUND n unless a sound is asked for already in this update (keeps C)
.macro SOUNDFREE n
        lda SNDNEW
        bne *+6                 ; (SOUND is 4 bytes)
        SOUND n
.endmacro
; BACKGROUND (core rooms.s): the background is unpacked a half at a time (io.s HAL_BGDEC)
.macro BGFIRST
        lda #0
        jsr HAL_BGDEC
.endmacro
.macro BGSWITCH
        dec BGBLKS              ; (set to the split block + 1 by the first half)
        bne :+
        lda #1
        jsr HAL_BGDEC
:
.endmacro
; SOUNDMUSIC: the room's music (the Mac's DoTheMusic) unless the title's switch says effects only / off
.macro SOUNDMUSIC
        lda PREF_SOUND
        bne *+6                 ; (SOUND is 4 bytes)
        SOUND 29
.endmacro
; the Mac's 30-tick "Time Bonus = n" box (far7.s TBBOX), drawn over the old room; no strip message (BONUST)
.macro BONUSBOX
        FARCALL TBBOX
.endmacro
; the windows' lightning (far7.s): HASWIN = the room has a window; the panes (tools/bbc_assets.py: a chunk of the room's
; list, top pane l t r b, bottom pane l t r b, words) at WININFO in bank 7, above FAR7 (link.cfg)
WININFO = $A3F0
.macro STORMFLAG
        sta HASWIN
.endmacro
.macro STORMSTART
        FARCALL STORMINIT
.endmacro
.macro STORMTICK
        FARCALL STORM
.endmacro
; SOUNDBASS: once per update, the Mac's duh-dum (sound 30)
.macro SOUNDBASS
        jsr SNDBASS
.endmacro
HAS_SOUND = 1
; SOUNDBYTE n: a table byte for SOUNDY (the engine's id for the Mac's sound n, 0: none)
.macro SOUNDBYTE n
.if n = 0
        .byte 0
.else
        .byte .ident(.sprintf("SNDID_%d", n))
.endif
.endmacro
; SOUNDY table: the sound table,Y (SOUNDBYTEs); changes A
; SOUNDQUIET: wait for the sound to end before a disc access (BBC far7.s QUIET; the C64 needs none)
.macro SOUNDQUIET
        FARCALL QUIET
.endmacro
.macro SOUNDROOM                 ; (the C64: is the sound window in this room's file)
.endmacro
.macro SOUNDY table
        lda table,y
        sta SNDNEW
.endmacro
SND_SHADOW = $5608              ; the sound engine and scripts: shadow RAM tail (link.cfg SNDM)
SND_SHADOW_N = $1F8
; preferences, set by the title program (key and sound screens) and kept here for the game: FARBSS ends
; at &0AF3, the OS does not use these pages without the serial / cassette; valid when PREF_MAGIC = $A5
PREF_HOUSE = $0AF4              ; the house chosen on the title (its chain: 0 = The House, file names H<A+n><k>)
PREF_HDRV  = $0AF5              ;   bit k: its file k is on drive 2 (else 0)
PREF_KEYS  = $0AF8              ; the keys: left, right, energy (battery), band: internal key numbers (INKEY)
PREF_SOUND = $0AFC              ; 0 sound and music on, 1 off, 2 effects only
PREF_MAGIC = $0AFF
PREF_OLDBRK = $0AFD             ; (2 bytes) BRKV before gover.s CHAIN's fault catcher; title.s STARTGAME puts it back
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
