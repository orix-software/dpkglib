;----------------------------------------------------------------------
; dpkglib : remove an installed package
;
; C   : unsigned char __fastcall__ dpkg_remove(const char *name, unsigned char flags);
; Asm : see include/dpkglib.inc (dpkg_name, jsr dpkg_erase)
;
; The package is "half installed" in the database until the end : if the
; machine stops, the removal can be started again.
;----------------------------------------------------------------------

.include "telestrat.inc"
.include "zeropage.inc"

DPKGLIB_INTERNAL = 1
.include "dpkglib.inc"
.include "dpkg_int.inc"

.import dpkg_db_find
.import dpkg_db_write
.import dpkg_list_exists
.import dpkg_list_remove

.export dpkg_erase

.segment "CODE"

;----------------------------------------------------------------------
; In : A = flags (DPKG_VERBOSE), dpkg_name (ptr1)
; Out: A = DPKG_OK or an error code, X = 0, Z=1 if DPKG_OK
;      dpkg_new = record of the package
;----------------------------------------------------------------------
.proc dpkg_erase
    sta     dpkg_flags

    ; Truncated like in the database. dpkg_name -= DPKG_REC_NAME : same Y for both
    sec
    lda     dpkg_name
    sbc     #DPKG_REC_NAME
    sta     dpkg_name
    bcs     @name_ok
    dec     dpkg_name+1
@name_ok:
    ldy     #DPKG_REC_NAME
@copy_name:
    lda     (dpkg_name),y
    sta     (dpkg_mem),y
    beq     @find
    iny
    cpy     #DPKG_REC_NAME+DPKG_NAME_LENGTH-1
    bne     @copy_name
    lda     #$00
    sta     (dpkg_mem),y

@find:
    jsr     dpkg_db_find
    bcs     @error_db
    tax
    bne     @found
    lda     #DPKG_ERR_NOPKG
    bne     @return                 ; Always

@found:
    ; dpkg_rec -> dpkg_new
    ldy     #DPKG_REC+DPKG_REC_LENGTH-1
@copy_record:
    lda     (dpkg_mem),y
    tax
    tya
    and     #$7F
    tay
    txa
    sta     (dpkg_mem),y
    tya
    ora     #DPKG_REC
    tay
    dey
    bmi     @copy_record

    jsr     dpkg_list_exists
    lda     #DPKG_ERR_NOLIST
    bcs     @return

    lda     #DPKG_HALF_INSTALLED
    jsr     @write_status
    bcs     @error_db
    jsr     dpkg_list_remove
    bcs     @error_db
    lda     #DPKG_REMOVED
    jsr     @write_status
    bcs     @error_db
    lda     #DPKG_OK
    beq     @return                 ; Always

@error_db:
    lda     #DPKG_ERR_DB
@return:
    ldx     #$00
    cmp     #$00
    rts

@write_status:
    ldy     #DPKG_NEW+DPKG_REC_STATUS
    sta     (dpkg_mem),y
    jmp     dpkg_db_write
.endproc
.assert DPKG_NEW = 0 && DPKG_REC = $80, error, "dpkg_erase"
