;----------------------------------------------------------------------
; dpkglib : progress bar (pbarlib) of dpkg_unpack
;
; zx02lib and tarlib return only at the end of their work : the bar moves
; forward between the steps of the installation, not during them.
;
; The bar is drawn on the current line of the screen : nothing must be
; printed between dpkg_pbar_start and dpkg_pbar_end (or dpkg_pbar_abort).
;----------------------------------------------------------------------

.include "telestrat.inc"
.include "zeropage.inc"
.include "pbar.inc"

DPKGLIB_INTERNAL = 1
.include "dpkglib.inc"
.include "dpkg_int.inc"

.import pbarInit
.import pbarRun
.import pbarEnd

.export dpkg_pbar_start
.export dpkg_pbar_goto
.export dpkg_pbar_end
.export dpkg_pbar_abort

PBAR_STEP       = 3                 ; % added by each call of pbarRun
SCREEN_COLUMNS  = 40

.segment "CODE"

;----------------------------------------------------------------------
; Display the bar at 0%. No bar if there is no memory left (not an error)
;----------------------------------------------------------------------
.proc dpkg_pbar_start
    ldy     #AUX_PERCENT
    lda     #$00
    sta     (dpkg_aux),y
    ldy     #DPKG_AUX_PBAR_TYPE
    lda     (dpkg_aux),y
    jsr     pbarInit
    ; Fall through
.endproc

; AX = bar
.proc set_bar
    ldy     #AUX_BAR
    sta     (dpkg_aux),y
    iny
    txa
    sta     (dpkg_aux),y
    rts
.endproc

; Out : AX = bar, Z=1 if there is no bar
.proc get_bar
    ldy     #AUX_BAR+1
    lda     (dpkg_aux),y
    tax
    dey
    lda     (dpkg_aux),y
    cpx     #$00
    rts
.endproc

;----------------------------------------------------------------------
; Move the bar forward. Does nothing if there is no bar
; In : A = percentage to reach (0 to 99)
;----------------------------------------------------------------------
.proc dpkg_pbar_goto
    pha                             ; Target
@next:
    jsr     get_bar
    beq     @end
    ldy     #AUX_PERCENT
    lda     (dpkg_aux),y
    clc
    adc     #PBAR_STEP
    sta     tmp1
    pla
    pha
    cmp     tmp1
    bcc     @end
    lda     tmp1
    sta     (dpkg_aux),y
    jsr     get_bar
    ldy     #PBAR_STEP
    jsr     pbarRun
    jmp     @next
@end:
    pla
    rts
.endproc

;----------------------------------------------------------------------
; Display 100%, go to the next line and free the bar
;----------------------------------------------------------------------
.proc dpkg_pbar_end
    jsr     get_bar
    jsr     pbarEnd                 ; Does nothing with a NULL ptr
    jmp     forget
.endproc

;----------------------------------------------------------------------
; After an error : the bar stays as it is. Free it and go to the next line.
; Does nothing if there is no bar
;----------------------------------------------------------------------
.proc dpkg_pbar_abort
    jsr     get_bar
    beq     forget
    pha
    txa
    tay
    pla
    .byte   $00, XFREE
    lda     #SCREEN_COLUMNS-1       ; XCRLF erases the character under the cursor
    sta     SCRX
    .byte   $00, XCRLF
    ; Fall through
.endproc

.proc forget
    lda     #$00
    tax
    jmp     set_bar
.endproc
