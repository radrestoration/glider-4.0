; core variables (the platform clears BSS at start-up)
.zeropage
SRC:    .res 2                  ; stream pointer
DP:     .res 2                  ; room pointer
P2:     .res 2
PTR:    .res 2
; the most used variables (zero page: shorter and faster code).  Not cleared by
; STATEINIT (its SUPP .. DIGITS block stays in BSS); the platform clears zero page.
CAMX:   .res 1                  ; window position in room cells
CAMY:   .res 1
BIAS:   .res 2
ROOM:   .res 1                  ; roomAt, 1-based
LINE_X0: .res 2                 ; HLINE2
LINE_X1: .res 2
LINE_Y: .res 2
NUM:    .res 3                  ; PUTDEC
TX:     .res 2                  ; strip text: pixel x of the next character
GX:     .res 2
GY:     .res 2
MODE:   .res 1
PHASE:  .res 1
ISRIGHT: .res 1
ISFWD:  .res 1
SRCNUM: .res 1
FORVEL: .res 1
LIFT:   .res 1
SHIFT:  .res 1
HOTL:   .res 2
HOTT:   .res 2
HOTR:   .res 2
HOTB:   .res 2
KEYS_NOW: .res 1
FADE:   .res 1
T0:     .res 1
T1:     .res 1
T2:     .res 1
T5:     .res 1
T6:     .res 1
SW:     .res 1
SH:     .res 1
CJ:     .res 1
CC_COL: .res 1
Y16:    .res 2
CNT:    .res 2

.bss
CAMTY:  .res 1                  ; camera.s: the cell row the camera is heading for
STRIPVER: .res 1                ; bumped whenever the strip text changes
; house / room
MORTALS: .res 1
ENTLEFT: .res 1
AIROUT: .res 1
LIGHTSOUT: .res 1
NEV:    .res 1
ROOMCHG: .res 1                 ; set when SearchRects changed room (stop scanning)
COLLECTED: .res 80              ; 16 bits per room: collectibles taken (objects 1-16)
CONDNOW: .res MAXROOMS          ; conditionCode per room (lights / air switched on stays)
HOUSE:  .res 1                  ; house file in the chain (0 = the first; HAL_LOADHOUSE)
; score and counters (G-Globals.p)
SUPP:   .res 3                  ; suppScore
ROOMSC: .res 3                  ; roomScore (CalcRoomScore)
ROLL:   .res 3                  ; rollScore: what the strip shows
TOT:    .res 3                  ; scratch: roomScore + suppScore
ROLLING: .res 1                 ; scoreIsRolling
BANDS:  .res 1
ENERGY: .res 2
PASSED: .res 2                  ; roomsPassed (signed)
VISITS: .res 5                  ; roomVisits, bit per room 1-40
LOOPS:  .res 2                  ; loopsThruRoom
SIDENO: .res 1                  ; sideYouCantExit
DIDNT:  .res 1                  ; didntExitEntrance
WINOPEN: .res 1                 ; a window in this room is open: MoveGlider blows the glider about
MIRROR: .res 1                  ; the room has a mirror: the platform draws the reflection
MIRL:   .res 2                  ;   its rectangle (the object inset 5), room pixels
MIRT:   .res 2
MIRR:   .res 2
MIRB:   .res 2
PAUSED: .res 1                  ; the game is paused: the strip says so (the platform stops the logic)
BONUST: .res 1                  ; time bonus message: updates left in the strip
BONUSV: .res 3                  ; its value
GTICK:  .res 2                  ; TickCount: +2 per update (cycles.s)
BINFLIP: .res 1                 ; binaryFlip
SLIDING: .res 1                 ; slideIt: no vertical move next MoveGlider
BURNT:  .res 2                  ; burning: timeStamp
SHREDH: .res 1                  ; shredding: glider height so far
; theBand (FireBand / HandleBand): drawn by the platform when BANDON, picture bandRct
; [BANDPH] (16 x 7) at BANDX, BANDY
BANDON: .res 1                  ; bandBorne
BANDPH: .res 1
BANDV:  .res 1                  ; velocity, +-16
BANDX:  .res 2                  ; dest.left
BANDY:  .res 2                  ; dest.top
BANDWL: .res 2                  ; whole.left
; floatPoints (FloatTheScore): while FLTT > 0 the platform shows the amount FLTD (FLTN
; decimal digits, least significant first) at FLTX, FLTY; FLTVER changes per new one
FLTT:   .res 1                  ; updates left (Mac: 120 ticks)
; enemies (anim.s): AN_N of kind AN_KIND, DA_FRAME = picture ($FF none) at AN_X, AN_Y
AN_N:   .res 1
AN_KIND: .res 1
AN_XL:  .res 10
AN_XH:  .res 10
AN_YL:  .res 10
AN_YH:  .res 10
DA_FRAME: .res 10
FLTVER: .res 1
FLTN:   .res 1
FLTD:   .res 5
FLTX:   .res 2
FLTY:   .res 2
RNDL:   .res 1                  ; RANDOMIZE
RNDH:   .res 1
DIGITS: .res 8
RECORD: .res 256
SRCIDX: .res 64                 ; per room column: byte of the background row
SRCY:   .res 1                  ; BACKGROUND: source index between blocks
ENDX:   .res 1
; glider (destRect left/top; touchRect = dest inset 10,5)
FADEIDX: .res 1
; scratch (also used by the platform between core calls)
MULF:   .res 1                  ; camera.s MULSH10 (proportional camera)
MULM:   .res 3
MULP:   .res 3
; the house file's header (tools/make_data.py Hk, loaded by HAL_LOADHOUSE)
.segment "BSS2"
HDR:    .res HDR_SIZE
HNROOMS = HDR                   ; numberORooms
HNEXT   = HDR+1                 ; nextFile: another house file follows
ROOMBG  = HDR+2                 ; per room: background 0-9, $FF none
ROOMCOND = ROOMBG+MAXROOMS      ; per room: conditionCode
ROOMTILES = ROOMCOND+MAXROOMS   ; per room: tileOrder, 8 x 3 bits in 3 bytes (panel 0 low)
.code
