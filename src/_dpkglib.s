;----------------------------------------------------------------------
; dpkglib : C entry points (see include/dpkglib.h)
;----------------------------------------------------------------------

.include "zeropage.inc"

.include "dpkglib.inc"

.import popax

.export _dpkg_install
.export _dpkg_remove
.export _dpkg_get
.export _dpkg_first
.export _dpkg_next
.export _dpkg_stop = dpkg_stop

; unsigned char __fastcall__ dpkg_install(const char *file, unsigned char flags);
.proc _dpkg_install
    pha
    jsr     popax
    sta     dpkg_file
    stx     dpkg_file+1
    pla
    jmp     dpkg_unpack
.endproc

; unsigned char __fastcall__ dpkg_remove(const char *name, unsigned char flags);
.proc _dpkg_remove
    pha
    jsr     popax
    sta     dpkg_name
    stx     dpkg_name+1
    pla
    jmp     dpkg_erase
.endproc

; unsigned char __fastcall__ dpkg_get(unsigned int index, struct dpkg_package *pkg);
.proc _dpkg_get
    pha
    txa
    pha
    jsr     popax
    jsr     dpkg_read
    jmp     copy_record
.endproc

; unsigned char __fastcall__ dpkg_first(struct dpkg_package *pkg);
.proc _dpkg_first
    pha
    txa
    pha
    jsr     dpkg_first
    jmp     copy_record
.endproc

; unsigned char __fastcall__ dpkg_next(struct dpkg_package *pkg);
.proc _dpkg_next
    pha
    txa
    pha
    jsr     dpkg_next
    ; Fall through
.endproc

; Copy dpkg_rec if A = DPKG_OK. In the stack : address of the struct
.proc copy_record
    tay
    pla
    sta     ptr2+1
    pla
    sta     ptr2
    tya
    bne     @end

    lda     dpkg_mem
    clc
    adc     #DPKG_REC
    sta     ptr1
    lda     dpkg_mem+1
    adc     #$00
    sta     ptr1+1
    ldy     #DPKG_REC_LENGTH-1
@copy:
    lda     (ptr1),y
    sta     (ptr2),y
    dey
    bpl     @copy
    lda     #DPKG_OK
@end:
    ldx     #$00
    rts
.endproc
