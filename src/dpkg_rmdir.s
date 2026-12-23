;----------------------------------------------------------------------
; dpkglib : delete a directory if it is empty
;
; The kernel has no rmdir : the CH376 is driven directly, like in tar_mkdir_p
; of tarlib. CH376_FILE_ERASE is only sent after having read the directory :
; nothing says that the chip refuses to delete a directory which is not empty.
;
; /!\ No file must be open when calling it
;----------------------------------------------------------------------

.include "telestrat.inc"
.include "zeropage.inc"

DPKGLIB_INTERNAL = 1
.include "dpkglib.inc"
.include "dpkg_int.inc"

.export dpkg_rmdir

; CH376 commands and status (see orix-sdk/include/ch376.inc)
CH376_GET_STATUS        = $22
CH376_RD_USB_DATA0      = $27
CH376_SET_FILENAME      = $2F
CH376_FILE_OPEN         = $32
CH376_FILE_ENUM_GO      = $33
CH376_FILE_ERASE        = $35
CH376_FILE_CLOSE        = $36
CH376_USB_INT_SUCCESS   = $14
CH376_USB_INT_DISK_READ = $1D
CH376_ERR_OPEN_DIR      = $41
CH376_ERR_MISS_FILE     = $42

pos             := tmp2
first_char      := tmp3

.segment "CODE"

;----------------------------------------------------------------------
; In : (dpkg_aux) = absolute path, without '/' at the end, names in 8.3 format
; Out: C=0 deleted, C=1 not deleted (not empty, missing, error...)
; Modify : A, X, Y
;----------------------------------------------------------------------
.proc dpkg_rmdir
    jsr     open_dir
    bcs     @end

    ; Read the entries : only "." and ".." in an empty directory
    lda     #CH376_SET_FILENAME
    sta     CH376_COMMAND
    lda     #'*'
    sta     CH376_DATA
    lda     #$00
    sta     CH376_DATA
    lda     #CH376_FILE_OPEN
@next_entry:
    sta     CH376_COMMAND
    jsr     wait_response
    cmp     #CH376_USB_INT_DISK_READ
    bne     @no_entry

    lda     #CH376_RD_USB_DATA0
    sta     CH376_COMMAND
    ldy     CH376_DATA              ; Length of the entry : 32
    beq     @error
    lda     CH376_DATA
    sta     first_char
    bne     @skip                   ; Always
@read:
    lda     CH376_DATA
@skip:
    dey
    bne     @read

    lda     first_char
    cmp     #'.'
    bne     @error                  ; Not empty
    lda     #CH376_FILE_ENUM_GO
    bne     @next_entry             ; Always

@no_entry:
    cmp     #CH376_ERR_MISS_FILE    ; No more entry
    beq     @empty
    cmp     #CH376_ERR_OPEN_DIR     ; The same, in Oricutron
    bne     @error

@empty:
    jsr     open_dir
    bcs     @end
    lda     #CH376_FILE_ERASE
    sta     CH376_COMMAND
    jsr     wait_response
    cmp     #CH376_USB_INT_SUCCESS
    bne     @error
    jsr     close
    clc
@end:
    rts

@error:
    jsr     close
    sec
    rts
.endproc

;----------------------------------------------------------------------
; Open the directory (dpkg_aux), from the root
; Out: C=0 Ok, C=1 error (closed)
;----------------------------------------------------------------------
.proc open_dir
    lda     #CH376_SET_FILENAME
    sta     CH376_COMMAND
    lda     #'/'
    sta     CH376_DATA
    ldy     #$00

@open:
    ; Y = position of the '/' after the name which was sent (or of the final \0)
    sty     pos
    lda     #$00
    sta     CH376_DATA
    lda     #CH376_FILE_OPEN
    sta     CH376_COMMAND
    jsr     wait_response
    cmp     #CH376_ERR_OPEN_DIR
    bne     @error                  ; Missing, or it is a file

    ldy     pos
    lda     (dpkg_aux),y
    beq     @ok
    lda     #CH376_SET_FILENAME
    sta     CH376_COMMAND
@send:
    iny
    lda     (dpkg_aux),y
    beq     @open
    cmp     #'/'
    beq     @open
    cmp     #'a'
    bcc     @upper
    cmp     #'z'+1
    bcs     @upper
    and     #$DF                    ; Upper case (CH376 short names)
@upper:
    sta     CH376_DATA
    bne     @send                   ; Always

@ok:
    clc
    rts

@error:
    jsr     close
    sec
    rts
.endproc

;----------------------------------------------------------------------
.proc close
    lda     #CH376_FILE_CLOSE
    sta     CH376_COMMAND
    lda     #$00                    ; Don't update the size
    sta     CH376_DATA
    ; Fall through
.endproc

;----------------------------------------------------------------------
; Wait the end of a CH376 command and return its status in A
; Modify : A, X, Y
;----------------------------------------------------------------------
.proc wait_response
    ldy     #$FF
@loop1:
    ldx     #$FF
@loop2:
    lda     CH376_COMMAND
    bmi     @wait
    lda     #CH376_GET_STATUS
    sta     CH376_COMMAND
    lda     CH376_DATA
    rts
@wait:
    dex
    bne     @loop2
    dey
    bne     @loop1
    lda     #$FF                    ; Timeout
    rts
.endproc
