;----------------------------------------------------------------------
; dpkglib : database of the installed packages (/var/lib/dpkg/status.db)
;
; Binary file made of blocks of 128 bytes :
;   block 0   : "DPKG", format version (1), record length (128),
;               number of packages (16 bits), then zeros
;   block 1.. : one record per package (see DPKG_REC_xxx in dpkglib.inc)
;
; The record of a removed package stays in the file with the status
; DPKG_REMOVED. It is used again for the next new package.
;
; A record never crosses a sector. A new record is written before the
; counter : if the machine stops between both, the base stays valid.
; Only one file is open at a time. dpkg_first and dpkg_next keep the database
; open until the last package : each XOPEN mounts the disk again.
;----------------------------------------------------------------------

.include "telestrat.inc"
.include "fcntl.inc"
.include "zeropage.inc"

.include "SDK.mac"

DPKGLIB_INTERNAL = 1
.include "dpkglib.inc"
.include "dpkg_int.inc"

.import tar_mkdir_p                 ; tarlib : mkdir -p, absolute path in AY

.export dpkg_read
.export dpkg_first
.export dpkg_next
.export dpkg_stop = dpkg_close
.export dpkg_db_find
.export dpkg_db_write

DB_VERSION      = 1
DB_MAGIC_LENGTH = 6                 ; "DPKG", version, record length
DB_COUNT        = DB_MAGIC_LENGTH   ; 2 bytes

; In dpkg_db_find. dpkg_remain is not used any more after dpkg_info
free            := dpkg_remain      ; 2 bytes : first record of a removed package
has_free        := dpkg_remain+2
found           := tmp2

.segment "RODATA"
db_dir:         .asciiz "/var/lib/dpkg"
db_magic:       .byte   "DPKG", DB_VERSION, DPKG_REC_LENGTH

.segment "CODE"

;----------------------------------------------------------------------
; Read a record in dpkg_rec
; In : AX = index
; Out: A = DPKG_OK, DPKG_ERR_END or DPKG_ERR_DB, X = 0, Z=1 if DPKG_OK
;----------------------------------------------------------------------
.proc dpkg_read
    sta     dpkg_index
    stx     dpkg_index+1

    jsr     db_open
    bcs     @error
    lda     dpkg_db_exists
    beq     @no_more

    ; index < count ?
    lda     dpkg_index
    cmp     dpkg_count
    lda     dpkg_index+1
    sbc     dpkg_count+1
    bcs     @close_no_more

    jsr     seek_index
    bcs     @close_error
    jsr     read_record
    bcs     @close_error
    jsr     dpkg_close
    lda     #DPKG_OK
    beq     @return

@close_no_more:
    jsr     dpkg_close
@no_more:
    lda     #DPKG_ERR_END
    bne     @return

@close_error:
    jsr     dpkg_close
@error:
    lda     #DPKG_ERR_DB
@return:
    ldx     #$00
    cmp     #$00
    rts
.endproc

;----------------------------------------------------------------------
; Read the first package, or the next one, in dpkg_rec. The removed packages
; are skipped. The database stays open while A = DPKG_OK : no other function of
; the library can be called before the end of the list or dpkg_stop.
; Out: A = DPKG_OK, DPKG_ERR_END or DPKG_ERR_DB, X = 0, Z=1 if DPKG_OK
; dpkg_new is not modified
;----------------------------------------------------------------------
.proc dpkg_next
    lda     dpkg_index
    cmp     dpkg_count
    lda     dpkg_index+1
    sbc     dpkg_count+1
    bcs     close_end

    jsr     read_record
    bcs     close_error
    inc     dpkg_index
    bne     status
    inc     dpkg_index+1
status:
    ldy     #DPKG_REC+DPKG_REC_STATUS
    lda     (dpkg_mem),y
    beq     dpkg_next               ; Removed
    lda     #DPKG_OK
    beq     return                  ; Always

close_end:
    jsr     dpkg_close
end_of_list:
    lda     #DPKG_ERR_END
    bne     return                  ; Always

close_error:
    jsr     dpkg_close
error:
    lda     #DPKG_ERR_DB
return:
    ldx     #$00
    cmp     #$00
    rts
.endproc

.proc dpkg_first
    lda     #$00
    sta     dpkg_index
    sta     dpkg_index+1
    jsr     db_open
    bcs     dpkg_next::error
    lda     dpkg_db_exists
    beq     dpkg_next::end_of_list
    bne     dpkg_next               ; Always
.endproc

;----------------------------------------------------------------------
; Find the package with the name of dpkg_new
; Out: C=0 Ok :
;        A = 1 : dpkg_index = its number, dpkg_rec = its record
;        A = 0 : dpkg_index = place for a new record, the one of a removed
;                package or the end of the database
;      C=1 the database is corrupted
;----------------------------------------------------------------------
.proc dpkg_db_find
    lda     #$00
    sta     dpkg_index
    sta     dpkg_index+1
    sta     has_free

    jsr     db_open
    bcs     @end
    lda     dpkg_db_exists
    beq     @ok

@loop:
    lda     dpkg_index
    cmp     dpkg_count
    bne     @read
    lda     dpkg_index+1
    cmp     dpkg_count+1
    beq     @not_found

@read:
    jsr     read_record
    bcs     @close_error

    ldy     #DPKG_REC+DPKG_REC_STATUS
    lda     (dpkg_mem),y
    beq     @removed

    ldx     #DPKG_NEW+DPKG_REC_NAME
@compare:
    txa
    tay
    lda     (dpkg_mem),y
    sta     tmp1
    tya
    ora     #DPKG_REC
    tay
    lda     (dpkg_mem),y
    cmp     tmp1
    bne     @next
    inx
    cmp     #$00
    bne     @compare
    lda     #$01                    ; Same name
    bne     @close                  ; Always

@removed:
    lda     has_free
    bne     @next
    inc     has_free
    lda     dpkg_index
    sta     free
    lda     dpkg_index+1
    sta     free+1

@next:
    inc     dpkg_index
    bne     @loop
    inc     dpkg_index+1
    bne     @loop

@not_found:
    lda     has_free
    beq     @close
    lda     free
    sta     dpkg_index
    lda     free+1
    sta     dpkg_index+1
    lda     #$00
@close:
    pha
    jsr     dpkg_close
    pla
@ok:
    clc
@end:
    rts

@close_error:
    jmp     dpkg_close              ; C=1
.endproc
.assert DPKG_NEW = 0 && DPKG_REC = $80, error, "dpkg_db_find"

;----------------------------------------------------------------------
; Write dpkg_new at dpkg_index (set by dpkg_db_find). Creates the database if
; needed, increments the counter if it is a new record.
; Out: C=0 Ok, C=1 error
;----------------------------------------------------------------------
.proc dpkg_db_write
    lda     dpkg_db_exists
    bne     @record

    ; New database
    lda     #<db_dir
    ldy     #>db_dir
    jsr     tar_mkdir_p
    bcs     @end
    lda     #$00
    sta     dpkg_count
    sta     dpkg_count+1
    jsr     write_header
    bcs     @end
    inc     dpkg_db_exists

@record:
    lda     #N_DB
    ldy     #O_WRONLY
    jsr     dpkg_open_name
    bcs     @end
    jsr     seek_index
    bcs     @close
    fwrite  (dpkg_mem), DPKG_REC_LENGTH, 1, dpkg_fd
    cmp     #DPKG_REC_LENGTH
    sec
    bne     @close
    clc
@close:
    jsr     dpkg_close
    bcs     @end

    ; New record ?
    lda     dpkg_index
    cmp     dpkg_count
    bne     @ok
    lda     dpkg_index+1
    cmp     dpkg_count+1
    bne     @ok
    inc     dpkg_count
    bne     @count_ok
    inc     dpkg_count+1
@count_ok:
    jmp     write_header

@ok:
    clc
@end:
    rts
.endproc

;----------------------------------------------------------------------
; Write block 0, create the file if it does not exist
; Out: C=0 Ok, C=1 error
;----------------------------------------------------------------------
.proc write_header
    ldy     #DPKG_REC_LENGTH-1
    lda     #$00
@clear:
    sta     (dpkg_buf),y
    dey
    bpl     @clear
    ldy     #DB_MAGIC_LENGTH-1
@magic:
    lda     db_magic,y
    sta     (dpkg_buf),y
    dey
    bpl     @magic
    ldy     #DB_COUNT
    lda     dpkg_count
    sta     (dpkg_buf),y
    iny
    lda     dpkg_count+1
    sta     (dpkg_buf),y

    lda     #N_DB
    ldy     #O_CREAT|O_WRONLY
    jsr     dpkg_open_name
    bcs     @end
    fwrite  (dpkg_buf), DPKG_REC_LENGTH, 1, dpkg_fd
    cmp     #DPKG_REC_LENGTH
    clc
    beq     @close
    sec
@close:
    jmp     dpkg_close
@end:
    rts
.endproc

;----------------------------------------------------------------------
; Open the database for reading and check block 0
; Out: C=0 : db_exists = 1, the file is open after block 0
;            db_exists = 0, no database, no file open
;      C=1 : bad database, no file open
; Modify : dpkg_buf
;----------------------------------------------------------------------
.proc db_open
    lda     #$00
    sta     dpkg_db_exists

    lda     #N_DB
    ldy     #O_RDONLY
    jsr     dpkg_open_name
    bcs     @missing

    fread   (dpkg_buf), DPKG_REC_LENGTH, 1, dpkg_fd
    cmp     #DPKG_REC_LENGTH
    bne     @error

    ldy     #DB_MAGIC_LENGTH-1
@magic:
    lda     (dpkg_buf),y
    cmp     db_magic,y
    bne     @error
    dey
    bpl     @magic

    ldy     #DB_COUNT
    lda     (dpkg_buf),y
    sta     dpkg_count
    iny
    lda     (dpkg_buf),y
    sta     dpkg_count+1
    inc     dpkg_db_exists
@missing:
    clc
    lda     #$00
    rts

@error:
    sec
    jmp     dpkg_close
.endproc

;----------------------------------------------------------------------
; Read the next record in dpkg_rec
; Out: C=0 Ok, C=1 error
;----------------------------------------------------------------------
.proc read_record
    clc
    lda     dpkg_mem
    adc     #DPKG_REC
    sta     ptr1
    lda     dpkg_mem+1
    adc     #$00
    sta     ptr1+1
    fread   (ptr1), DPKG_REC_LENGTH, 1, dpkg_fd
    cmp     #DPKG_REC_LENGTH
    clc
    beq     @end
    sec
@end:
    rts
.endproc

;----------------------------------------------------------------------
; Go to the record dpkg_index : position = (dpkg_index + 1) * 128
; Out: C=0 Ok, C=1 error
;----------------------------------------------------------------------
.proc seek_index
    position := ptr3                ; 4 bytes, with ptr4

    ; (dpkg_index + 1) * 256 / 2
    clc
    lda     dpkg_index
    adc     #$01
    sta     position+1
    lda     dpkg_index+1
    adc     #$00
    sta     position+2
    lda     #$00
    sta     position
    sta     position+3
    lsr     position+2
    ror     position+1
    ror     position
    ldx     #position
    jmp     dpkg_seek
.endproc
.assert ptr4 = ptr3+2, lderror, "seek_index : ptr4 must follow ptr3"
