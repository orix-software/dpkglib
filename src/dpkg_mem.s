;----------------------------------------------------------------------
; dpkglib : memory of the library, files
;
; C   : unsigned char dpkg_init(void);  void dpkg_end(void);
; Asm : see include/dpkglib.inc (jsr dpkg_init, jsr dpkg_end)
;----------------------------------------------------------------------

.include "telestrat.inc"
.include "stdio.inc"                ; SEEK_SET
.include "zeropage.inc"
.include "SDK.mac"

DPKGLIB_INTERNAL = 1
.include "dpkglib.inc"
.include "dpkg_int.inc"

.export dpkg_init, _dpkg_init
.export dpkg_end, _dpkg_end
.exportzp _dpkg_mem = dpkg_mem

.segment "ZEROPAGE" : zeropage
dpkg_mem:           .res    2
dpkg_aux:           .res    2
dpkg_buf:           .res    2
dpkg_index:         .res    2       ; Record to read or to write
dpkg_count:         .res    2       ; Number of records of the database
dpkg_fd:            .res    1       ; Only one file is open at a time
dpkg_flags:         .res    1
dpkg_db_exists:     .res    1
dpkg_has_postinst:  .res    1       ; 1 : DEBIAN/postinst is in the archive
dpkg_length:        .res    1       ; Length of the line, or of the path
dpkg_in_package:    .res    1       ; 1 : in the [package] section
; Their use changes with the step of the installation
dpkg_pos:           .res    4
dpkg_remain:        .res    4
dpkg_lpos:          .res    4

.segment "RODATA"
names:
name_db:            .asciiz "/var/lib/dpkg/status.db"
name_tar:           .asciiz "/tmp/dpkg.tar"
name_list:          .asciiz "/var/lib/dpkg/info/0000.lst"
name_command:       .byte   "bash "
name_postinst:      .asciiz "/DEBIAN/postinst"

.assert N_DB = name_db-names && N_TAR = name_tar-names && N_LIST = name_list-names, error, "dpkg_int.inc"
.assert N_COMMAND = name_command-names && N_POSTINST = name_postinst-names, error, "dpkg_int.inc"

.segment "CODE"

;----------------------------------------------------------------------
; Allocate the memory. Must be called before any other function
; Out: A = DPKG_OK or DPKG_ERR_MEMORY, X = 0, Z=1 if DPKG_OK
;----------------------------------------------------------------------
.proc dpkg_init
    malloc  BLOCK_LENGTH
    sta     dpkg_mem
    sty     dpkg_mem+1
    cpy     #$00
    bne     @allocated
    ldx     #$00
    lda     #DPKG_ERR_MEMORY
    rts

@allocated:
    sta     dpkg_aux
    sta     dpkg_buf
    iny
    sty     dpkg_aux+1
    iny
    iny
    sty     dpkg_buf+1

    lda     #$00
    tay
@clear:
    sta     (dpkg_mem),y
    sta     (dpkg_aux),y
    iny
    bne     @clear
    ldy     #DPKG_AUX_PBAR_TYPE
    lda     #$01                    ; PBAR_TYPE_SLIDE_EQUAL
    sta     (dpkg_aux),y
    lda     #DPKG_OK
    tax
    rts
.endproc
_dpkg_init := dpkg_init

;----------------------------------------------------------------------
; Free the memory : dpkg_new, dpkg_rec... are lost
;----------------------------------------------------------------------
.proc dpkg_end
    lda     dpkg_mem
    ldy     dpkg_mem+1
    beq     @end
    .byte   $00, XFREE
    lda     #$00
    sta     dpkg_mem+1
@end:
    rts
.endproc
_dpkg_end := dpkg_end

;----------------------------------------------------------------------
; Copy a name in RAM
; In : A = N_xxx
; Out: AX = ptr to the copy
;----------------------------------------------------------------------
.proc dpkg_ram_name
    tax
    ldy     #AUX_NAME
@copy:
    lda     names,x
    sta     (dpkg_aux),y
    inx
    iny
    cmp     #$00
    bne     @copy

    ldx     dpkg_aux+1
    lda     dpkg_aux
    clc
    adc     #AUX_NAME
    bcc     @end
    inx
@end:
    rts
.endproc

;----------------------------------------------------------------------
; Open a file. dpkg_open_name : A = N_xxx, dpkg_open : AX = path (in RAM)
; In : Y = mode
; Out: C=0 Ok, C=1 error
;----------------------------------------------------------------------
.proc dpkg_open_name
    sty     tmp1
    jsr     dpkg_ram_name
    ldy     tmp1
    ; Fall through
.endproc

.proc dpkg_open
    .byte   $00, XOPEN
    sta     dpkg_fd
    cpx     #$FF                    ; C=1 if X = $FF, the high byte of a fd is 0
    rts
.endproc

; C is not modified
.proc dpkg_close
    php
    lda     dpkg_fd
    ldy     #$00
    .byte   $00, XCLOSE
    plp
    rts
.endproc

;----------------------------------------------------------------------
; Set the position in the file
; In : X = address of the position (4 bytes in zero page)
; Out: C=0 Ok, C=1 error
;----------------------------------------------------------------------
.proc dpkg_seek
    lda     $02,x
    sta     RESB
    lda     $03,x
    sta     RESB+1
    lda     dpkg_fd
    sta     RES
    lda     #$00
    sta     RES+1
    lda     $01,x
    tay
    lda     $00,x
    ldx     #SEEK_SET
    .byte   $00, XFSEEK
    ; XFSEEK returns the position in AX (0 in the old kernels), $FFFF on error
    cmp     #$FF
    bne     @ok
    cpx     #$FF
    beq     @end                    ; C=1
@ok:
    clc
@end:
    rts
.endproc
