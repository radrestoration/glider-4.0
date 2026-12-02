; (title_idle.s) its variables: the includer expands IDLEVARS in a BSS segment
.macro IDLEVARS
IDLEON: .res 1                  ; idle tips: 1 = up
IDLEW:  .res 2                  ; loop passes left without a key
DEMOM:  .res 1                  ; the Mac's demoMode (1-11)
DEMOC:  .res 1                  ; the Mac's demoCount
RNG:    .res 1
EK:     .res 1                  ; enemy: 0 balloon, 1 copter, 2 dart (modes 1-3)
EPH:    .res 1                  ; phase 0-7
EY:     .res 1                  ; top line
EOLD:   .res 1
EV:     .res 1                  ; vertOff (signed)
ECOL:   .res 1
EHT:    .res 1
EBOT:   .res 1
EEND:   .res 1
ELN:    .res 1
BW:     .res 1                  ; PUTLINE: bytes
BCNT:     .res 1
BSRC:   .res 1                  ; PUTLINE: $80 = all black, 0 = from (SRC)
BYS:    .res 1
BCOL:   .res 1
SNUM:   .res 1                  ; About: the icon set shown (the Mac's screenNum)
ICK:    .res 1                  ; About: the icon (0-8)
ABT:    .res 1                  ; About: frames to the next set
.endmacro
