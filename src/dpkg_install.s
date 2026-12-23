;----------------------------------------------------------------------
; dpkglib : install an Orix package
;
; C   : unsigned char __fastcall__ dpkg_install(const char *file, unsigned char flags);
; Asm : see include/dpkglib.inc (dpkg_file, jsr dpkg_unpack)
;
; 1. zx02lib : package -> /tmp/dpkg.tar
; 2. dpkg_info : name, version... read in the archive
; 3. The list of its files is written (dpkg_list), then the package is
;    registered as "half installed"
; 4. tarlib : /tmp/dpkg.tar -> /
; 5. DEBIAN/postinst, if the package has one : the package is registered as
;    "half configured", then the script is run with bash and deleted
; 6. The package is registered as "installed"
;
; Like dpkg on Debian : if the machine stops during the extraction or the
; script, the database says that the package is not complete.
;----------------------------------------------------------------------

.include "telestrat.inc"
.include "fcntl.inc"
.include "errno.inc"
.include "zeropage.inc"

.include "SDK.mac"

DPKGLIB_INTERNAL = 1
.include "dpkglib.inc"
.include "dpkg_int.inc"
.include "zx02lib.inc"
.include "tarlib.inc"

.import tar_mkdir_p                 ; tarlib : mkdir -p, absolute path in AY
.import dpkg_info
.import dpkg_db_find
.import dpkg_db_write
.import dpkg_list_write
.import dpkg_pbar_start
.import dpkg_pbar_goto
.import dpkg_pbar_end
.import dpkg_pbar_abort

.export dpkg_unpack

AR_MAGIC_LENGTH = 7

; Kernel (kernel.inc and process.inc)
XVARS_KERNEL_PROCESS                = 0     ; Address of kernel_process_struct
XVARS_KERNEL_MAX_PROCESS            = 8
KERNEL_ERRNO_MAX_PROCESS_REACHED    = 22

; Position of the progress bar (%) at the end of each step
PBAR_OPENED     = 3
PBAR_UNPACKED   = 48
PBAR_REGISTERED = 54
PBAR_EXTRACTED  = 99

BANK_MASK       = %00000111         ; Bank selected at $C000, in VIA2::PRA

; Memory of the C programs, at the same address for all of them (cc65, telestrat.cfg)
C_ZP            = $B0
C_ZP_LENGTH     = $3A
C_STACK_START   = $9000
C_STACK_END     = $9800             ; The stack goes down from this address
; Copy made by save_program : zero page, length of the stack (2 bytes), stack
SAVED_LENGTH    = C_ZP_LENGTH
SAVED_STACK     = C_ZP_LENGTH+2

.segment "RODATA"
tmp_dir:        .asciiz "/tmp"
root:           .asciiz "/"
ar_magic:       .byte   "!<arch>"   ; Debian .deb

; DPKG_STEPS
msg_unpack:     .asciiz "Decompressing (zx02) "
msg_info:       .asciiz "Reading bpm.tml"
msg_register:   .asciiz "Registering "
msg_extract:    .asciiz "Extracting the files (untar)"
msg_postinst:   .asciiz "Running postinst"
msg_installed:  .asciiz "Updating the database"

; dpkg_file is ptr1 : copied here until the end of the decompression
file            := dpkg_lpos

.segment "CODE"

;----------------------------------------------------------------------
; In : A = flags, dpkg_file (ptr1)
; Out: A = DPKG_OK or an error code, X = 0, Z=1 if DPKG_OK
;----------------------------------------------------------------------
.proc dpkg_unpack
    and     #DPKG_VERBOSE|DPKG_PBAR|DPKG_STEPS
    sta     dpkg_flags
    and     #DPKG_PBAR
    beq     @flags_ok
    sta     dpkg_flags                 ; Any text would be printed over the bar
@flags_ok:
    lda     dpkg_file
    sta     file
    lda     dpkg_file+1
    sta     file+1
    lda     #$00
    jsr     set_detail

    jsr     check_file
    bne     @return                 ; Nothing created yet

    lda     #<tmp_dir
    ldy     #>tmp_dir
    jsr     tar_mkdir_p
    lda     #DPKG_ERR_TMP
    bcs     @return

    lda     dpkg_flags
    and     #DPKG_PBAR
    beq     @install
    jsr     dpkg_pbar_start
    lda     #PBAR_OPENED
    jsr     dpkg_pbar_goto
@install:
    jsr     install
    pha
    jsr     dpkg_pbar_abort         ; Only if the bar is not finished : error
    lda     #N_TAR
    jsr     dpkg_ram_name
    .byte   $00, XRM
    pla
@return:
    ldx     #$00
    cmp     #$00
    rts
.endproc

;----------------------------------------------------------------------
; Keeps A and the flags Z and N of A
;----------------------------------------------------------------------
.proc set_detail
    ldy     #DPKG_AUX_DETAIL
    sta     (dpkg_aux),y
    cmp     #$00
    rts
.endproc

; A = status of the package
.proc write_status
    ldy     #DPKG_NEW+DPKG_REC_STATUS
    sta     (dpkg_mem),y
    jmp     dpkg_db_write
.endproc

;----------------------------------------------------------------------
; Out: A = result
;----------------------------------------------------------------------
.proc install
    lda     #<msg_unpack
    ldy     #>msg_unpack
    jsr     print_step
    bcc     @unpack
    print   (file)
    crlf
@unpack:
    lda     #N_TAR
    jsr     dpkg_ram_name
    sta     zx02_dst
    stx     zx02_dst+1
    lda     file
    sta     zx02_src
    lda     file+1
    sta     zx02_src+1
    jsr     zx02_unpack
    jsr     set_detail
    cmp     #ZX02_OK
    beq     @info
    lda     #DPKG_ERR_ZX02
    rts

@info:
    lda     #PBAR_UNPACKED
    jsr     dpkg_pbar_goto
    lda     #<msg_info
    ldy     #>msg_info
    jsr     print_step_line
    jsr     dpkg_info
    cmp     #DPKG_OK
    beq     @info_ok
    rts

@info_ok:

    lda     #<msg_register
    ldy     #>msg_register
    jsr     print_step
    bcc     @register
    lda     #DPKG_REC_NAME
    jsr     print_record
    print   #' '
    lda     #DPKG_REC_VERSION
    jsr     print_record
    crlf
@register:
    jsr     dpkg_db_find
    bcs     @error_db
    jsr     dpkg_list_write
    bcs     @error_db
    lda     #DPKG_HALF_INSTALLED
    jsr     write_status
    bcs     @error_db
    lda     #PBAR_REGISTERED
    jsr     dpkg_pbar_goto
    lda     #<msg_extract
    ldy     #>msg_extract
    jsr     print_step_line

    lda     #N_TAR
    jsr     dpkg_ram_name
    sta     tar_archive
    stx     tar_archive+1
    lda     #<root
    sta     tar_destdir
    lda     #>root
    sta     tar_destdir+1
    lda     dpkg_flags
    and     #DPKG_VERBOSE           ; = TAR_VERBOSE
    ora     #TAR_OVERWRITE
    jsr     tar_extract
    jsr     set_detail
    cmp     #TAR_OK
    beq     @extracted
    lda     #DPKG_ERR_EXTRACT
    rts

@extracted:
    lda     #PBAR_EXTRACTED
    jsr     dpkg_pbar_goto
    jsr     dpkg_pbar_end           ; Before the messages of the script
    lda     dpkg_has_postinst
    beq     @installed

    lda     #DPKG_HALF_CONFIGURED
    jsr     write_status
    bcs     @error_db
    lda     #<msg_postinst
    ldy     #>msg_postinst
    jsr     print_step_line
    jsr     run_postinst
    bne     @end

@installed:
    lda     #<msg_installed
    ldy     #>msg_installed
    jsr     print_step_line
    ; dpkg_index is still the one of dpkg_db_find
    lda     #DPKG_INSTALLED
    jsr     write_status
    bcs     @error_db
    lda     #DPKG_OK
@end:
    rts

@error_db:
    lda     #DPKG_ERR_DB
    rts
.endproc

;----------------------------------------------------------------------
; Print a string of dpkg_new
; In : A = offset in the record
;----------------------------------------------------------------------
.proc print_record
    clc
    adc     dpkg_mem
    ldy     dpkg_mem+1
    bcc     @print
    iny
@print:
    .byte   $00, XWSTR0
    rts
.endproc

;----------------------------------------------------------------------
; DPKG_STEPS : print the message AY
; Out: C=1 if it was printed, C=0 if DPKG_STEPS is not set
;----------------------------------------------------------------------
.proc print_step
    tax
    lda     dpkg_flags
    and     #DPKG_STEPS
    clc
    beq     @end
    txa
    .byte   $00, XWSTR0
    sec
@end:
    rts
.endproc

; The same, followed by a new line
.proc print_step_line
    jsr     print_step
    bcc     @end
    crlf
@end:
    rts
.endproc

;----------------------------------------------------------------------
; Run DEBIAN/postinst with bash, then delete it
; Out: A = DPKG_OK or DPKG_ERR_POSTINST (code in dpkg_detail), Z=1 if DPKG_OK
;
; The kernels before 2025.2 have 4 processes (init, shell, dpkg, bash) and stop
; the machine when there is no free one : it is checked before XEXEC. With them,
; the script can only use the commands of the bash ROM, not the ones of /bin.
;
; Since 2025.2 there are 8 processes : the script can launch a C program. It uses
; the same zero page and the same C stack as our program, and the kernel only
; saves 16 bytes ($8C-$9B) : both are saved here.
;----------------------------------------------------------------------
.proc run_postinst
    ldx     #XVARS_KERNEL_MAX_PROCESS
    .byte   $00, XVARS
    sta     tmp1                    ; Max number of processes
    ldx     #XVARS_KERNEL_PROCESS
    .byte   $00, XVARS
    sta     ptr1
    sty     ptr1+1

    ldy     #$00
@find_free:
    lda     (ptr1),y                ; kernel_pid_list : 0 if free
    beq     @run
    iny
    cpy     tmp1
    bne     @find_free
    lda     #KERNEL_ERRNO_MAX_PROCESS_REACHED
    bne     @detail                 ; Always

@run:
    jsr     save_program
    bcc     @saved
    lda     #ENOMEM
    bne     @detail                 ; Always

@saved:
    pha                             ; Address of the copy : the zero page will be lost
    tya
    pha

    ; XEXEC returns with the bank 5 selected when it is called from a program in
    ; RAM, instead of the bank 7 (see 'Shell by default' in kernel/xexec.asm).
    ; The bank must be restored : the program ends with a rts into the kernel
    lda     VIA2::PRA
    and     #BANK_MASK
    pha

    ; X = 0 : fork, XEXEC returns here at the end of the script
    lda     #N_COMMAND
    jsr     dpkg_ram_name
    sta     tmp1
    txa
    tay
    lda     tmp1
    ldx     #$00
    .byte   $00, XEXEC
    cpy     #EOK
    beq     @bash_run
    tya                             ; bash not found : Y = error
@bash_run:
    tay                             ; Return code of bash

    pla
    sta     tmp1
    lda     VIA2::PRA
    and     #<~BANK_MASK
    ora     tmp1
    sta     VIA2::PRA

    pla
    sta     RES+1
    pla
    sta     RES
    tya
    pha
    jsr     restore_program
    pla
@detail:
    pha
    jsr     set_detail
    lda     #N_POSTINST
    jsr     dpkg_ram_name
    .byte   $00, XRM
    pla
    beq     @end                    ; A = DPKG_OK
    lda     #DPKG_ERR_POSTINST
@end:
    rts
.endproc

;----------------------------------------------------------------------
; Copy the zero page and the C stack of the program in an allocated block
; Out: C=0, AY = address of the block. C=1 : not enough memory
; Modify RES and RESB
;----------------------------------------------------------------------
.proc save_program
    ; Length of the C stack. 0 if c_sp is not in the stack : program in assembly
    lda     #$00
    sta     tmp1
    sta     tmp2
    lda     c_sp+1
    cmp     #>C_STACK_START
    bcc     @allocate
    cmp     #>C_STACK_END
    bcs     @allocate
    sec
    lda     #<C_STACK_END
    sbc     c_sp
    sta     tmp1
    lda     #>C_STACK_END
    sbc     c_sp+1
    sta     tmp2

@allocate:
    lda     tmp1
    clc
    adc     #SAVED_STACK
    ldy     tmp2
    bcc     @malloc
    iny
@malloc:
    .byte   $00, XMALLOC
    cpy     #$00
    bne     @allocated
    sec
    rts

@allocated:
    sta     ptr1                    ; In the copy too, for restore_program
    sty     ptr1+1
    sta     RES
    sty     RES+1
    ldy     #C_ZP_LENGTH-1
@copy:
    lda     C_ZP,y
    sta     (RES),y
    dey
    bpl     @copy
    ldy     #SAVED_LENGTH
    lda     tmp1
    sta     (RES),y
    iny
    lda     tmp2
    sta     (RES),y

    lda     RES
    clc
    adc     #SAVED_STACK
    sta     RESB
    lda     RES+1
    adc     #$00
    sta     RESB+1
    lda     c_sp
    sta     RES
    lda     c_sp+1
    sta     RES+1
    jsr     copy_stack
    lda     ptr1
    ldy     ptr1+1
    clc
    rts
.endproc

;----------------------------------------------------------------------
; Restore what save_program has saved, and free the block
; In : RES = address of the block
; Modify RES and RESB : they are not in the zero page which is restored
;----------------------------------------------------------------------
.proc restore_program
    ldy     #C_ZP_LENGTH-1
@copy:
    lda     (RES),y
    sta     C_ZP,y
    dey
    bpl     @copy
    ldy     #SAVED_LENGTH
    lda     (RES),y
    sta     tmp1
    iny
    lda     (RES),y
    sta     tmp2

    lda     RES
    clc
    adc     #SAVED_STACK
    sta     RES
    bcc     @destination
    inc     RES+1
@destination:
    lda     c_sp
    sta     RESB
    lda     c_sp+1
    sta     RESB+1
    jsr     copy_stack

    lda     ptr1                    ; Set by save_program before the copy
    ldy     ptr1+1
    .byte   $00, XFREE
    rts
.endproc

; Copy tmp2:tmp1 bytes from (RES) to (RESB)
.proc copy_stack
    ldy     #$00
    ldx     tmp2
    beq     @rest
@page:
    lda     (RES),y
    sta     (RESB),y
    iny
    bne     @page
    inc     RES+1
    inc     RESB+1
    dex
    bne     @page
@rest:
    cpy     tmp1
    beq     @end
    lda     (RES),y
    sta     (RESB),y
    iny
    bne     @rest                   ; Always
@end:
    rts
.endproc

.assert DPKG_VERBOSE = TAR_VERBOSE, error, "DPKG_VERBOSE must be equal to TAR_VERBOSE"

;----------------------------------------------------------------------
; Check that the package exists and is not a Debian .deb (ar archive)
; Out: A = DPKG_OK, DPKG_ERR_OPEN or DPKG_ERR_FORMAT, Z=1 if DPKG_OK
;----------------------------------------------------------------------
.proc check_file
    lda     file
    ldx     file+1
    ldy     #O_RDONLY
    jsr     dpkg_open
    bcc     @read
    lda     #DPKG_ERR_OPEN
    rts

@read:
    fread   (dpkg_buf), AR_MAGIC_LENGTH, 1, dpkg_fd
    jsr     dpkg_close

    ldy     #AR_MAGIC_LENGTH-1
@compare:
    lda     (dpkg_buf),y
    cmp     ar_magic,y
    bne     @ok
    dey
    bpl     @compare
    lda     #DPKG_ERR_FORMAT
    rts
@ok:
    lda     #DPKG_OK
    rts
.endproc
