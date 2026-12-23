;----------------------------------------------------------------------
; dpkglib : list of the files of a package (/var/lib/dpkg/info/xxxx.lst)
;
; xxxx is the number of the record in the database, in hexadecimal.
; Text file : one absolute path per line, in the order of the archive. The
; directories end with '/'.
;
; Only one file is open at a time.
;----------------------------------------------------------------------

.include "telestrat.inc"
.include "fcntl.inc"
.include "zeropage.inc"

.include "SDK.mac"

DPKGLIB_INTERNAL = 1
.include "dpkglib.inc"
.include "dpkg_int.inc"

.import tar_mkdir_p                 ; tarlib : mkdir -p, absolute path in AY
.import dpkg_rmdir

; Reader of the archive (dpkg_info.s)
.import dpkg_tar_first
.import dpkg_tar_open
.import dpkg_tar_next
.import dpkg_tar_name

.export dpkg_list_write
.export dpkg_list_exists
.export dpkg_list_remove

TAR_NAME_LENGTH = 100
HDR_TYPE        = 156

OUT_LENGTH      = 256
OUT_MAX_LINE    = TAR_NAME_LENGTH + 3 ; '/', name, '/', \n
LF              = $0A

.segment "RODATA"
info_dir:       .asciiz "/var/lib/dpkg/info"

LIST_NUMBER     = 19                ; Position of 0000 in the name of the list

; Zero page
list_pos        := dpkg_lpos        ; 4 bytes : position in the list
out             := ptr2             ; Ptr : lines to write
out_length      := dpkg_length
; dpkg_list_remove : the archive is not read
bytes           := dpkg_pos         ; 2 bytes : bytes in (dpkg_buf)
buf_pos         := dpkg_pos+2       ; 2 bytes
line_end        := dpkg_remain      ; 2 bytes : end of the last complete line in (dpkg_buf)
path_length     := dpkg_length

.segment "CODE"

;----------------------------------------------------------------------
; Write the list of the files of /tmp/dpkg.tar
; In : dpkg_index = number of the record
; Out: C=0 Ok, C=1 error
;----------------------------------------------------------------------
.proc dpkg_list_write
    jsr     start
    lda     #<info_dir
    ldy     #>info_dir
    jsr     tar_mkdir_p
    bcs     @end
    jsr     list_name
    .byte   $00, XRM                ; List of the previous version
    ldy     #O_CREAT|O_WRONLY
    jsr     open_list
    bcs     @end
    jsr     dpkg_close

    jsr     dpkg_tar_first
    bcs     @end

@next_entry:
    jsr     dpkg_tar_next
    bcs     @error
    beq     @last

    ; File or directory ?
    ldy     #HDR_TYPE
    lda     (dpkg_buf),y
    beq     @add
    cmp     #'0'
    beq     @add
    cmp     #'5'
    bne     @next_entry

@add:
    jsr     dpkg_tar_name           ; Y = first char of the name
    lda     (dpkg_buf),y
    beq     @next_entry             ; "./"

    lda     #'/'
    jsr     add_char
@copy:
    lda     (dpkg_buf),y
    beq     @copied
    sta     tmp1                    ; Last char
    jsr     add_char
    iny
    cpy     #TAR_NAME_LENGTH
    bne     @copy
@copied:
    ldy     #HDR_TYPE
    lda     (dpkg_buf),y
    cmp     #'5'
    bne     @line_end
    lda     #'/'
    cmp     tmp1
    beq     @line_end
    jsr     add_char
@line_end:
    lda     #LF
    jsr     add_char

    lda     out_length
    cmp     #<(OUT_LENGTH-OUT_MAX_LINE)
    bcc     @next_entry
    ; The archive is closed during the write
    jsr     dpkg_close
    jsr     flush
    bcs     @end
    jsr     dpkg_tar_open
    bcc     @next_entry
@end:
    rts

@last:
    jsr     dpkg_close
    jmp     flush

@error:
    jmp     dpkg_close              ; C=1
.endproc

; Add the char A to the lines. Keeps Y
.proc add_char
    sty     tmp2
    ldy     out_length
    sta     (out),y
    inc     out_length
    ldy     tmp2
    rts
.endproc

;----------------------------------------------------------------------
; Append the lines to the list
; Out: C=0 Ok, C=1 error
;----------------------------------------------------------------------
.proc flush
    lda     out_length
    beq     @ok

    ldy     #O_WRONLY
    jsr     open_list
    bcs     @end
    ldx     #list_pos
    jsr     dpkg_seek
    bcs     @error
    lda     out
    sta     PTR_READ_DEST
    lda     out+1
    sta     PTR_READ_DEST+1
    lda     out_length
    ldy     #$00
    ldx     dpkg_fd
    .byte   $00, XFWRITE
    cmp     out_length
    sec
    bne     @error
    jsr     dpkg_close

    lda     out_length
    ldx     #$00
    stx     out_length
    jsr     add_pos
@ok:
    clc
@end:
    rts

@error:
    jmp     dpkg_close              ; C=1
.endproc

;----------------------------------------------------------------------
; Is there a list for the record dpkg_index ?
; Out: C=0 yes, C=1 no
;----------------------------------------------------------------------
.proc dpkg_list_exists
    ldy     #O_RDONLY
    jsr     open_list
    bcs     @end
    jsr     dpkg_close
@end:
    rts
.endproc

;----------------------------------------------------------------------
; Delete the files of the list of the record dpkg_index, the directories that
; become empty, then the list. The missing files are ignored.
; In : dpkg_flags = DPKG_VERBOSE to print the deleted files
; Out: C=0 Ok, C=1 error : the list is not deleted
;----------------------------------------------------------------------
.proc dpkg_list_remove
    jsr     start

@read:
    ldy     #O_RDONLY
    jsr     open_list
    bcs     @failed
    ldx     #list_pos
    jsr     dpkg_seek
    bcs     @error
    fread   (dpkg_buf), BLOCK_SIZE, 1, dpkg_fd
    sta     bytes
    stx     bytes+1
    jsr     dpkg_close

    lda     #$00
    sta     buf_pos
    sta     buf_pos+1
    sta     line_end
    sta     line_end+1
    sta     path_length

@char:
    lda     buf_pos
    cmp     bytes
    bne     @get
    lda     buf_pos+1
    cmp     bytes+1
    beq     @end_of_buffer
@get:
    clc
    lda     dpkg_buf
    adc     buf_pos
    sta     ptr1
    lda     dpkg_buf+1
    adc     buf_pos+1
    sta     ptr1+1
    inc     buf_pos
    bne     @load
    inc     buf_pos+1
@load:
    ldy     #$00
    lda     (ptr1),y
    cmp     #LF
    beq     @end_of_line
    ldy     path_length
    cpy     #MAX_PATH
    beq     @char                   ; Too long : see remove_path
    sta     (dpkg_aux),y
    inc     path_length
    bne     @char                   ; Always

@error:
    jsr     dpkg_close              ; C=1
@failed:
    rts

@end_of_line:
    jsr     remove_path
    lda     #$00
    sta     path_length
    lda     buf_pos
    sta     line_end
    lda     buf_pos+1
    sta     line_end+1
    jmp     @char

@end_of_buffer:
    ; The next read starts after the last complete line
    lda     line_end
    ldx     line_end+1
    jsr     add_pos
    lda     line_end
    ora     line_end+1
    beq     @done                   ; End of the list
    jmp     @read

@done:
    jsr     list_name
    .byte   $00, XRM
    clc
    rts
.endproc

; Delete the file (path_length chars in (dpkg_aux), without \0), or the directory
; if it ends with '/', then the parent directories that are empty
;----------------------------------------------------------------------
.proc remove_path
    ldy     path_length
    beq     @end
    cpy     #MAX_PATH
    beq     @end                    ; Too long, tarlib can not have created it
    lda     #$00
    sta     (dpkg_aux),y

    dey
    lda     (dpkg_aux),y
    cmp     #'/'
    bne     @file
    lda     #$00
    sta     (dpkg_aux),y
    jsr     check_path
    bcc     @directory
@end:
    rts

@file:
    jsr     check_path
    bcs     @end
    unlink  (dpkg_aux)
    cmp     #$00
    bne     @parent                 ; Missing
    jsr     print_path

@parent:
    ; Cut at the last '/'
    ldy     #$FF
@strlen:
    iny
    lda     (dpkg_aux),y
    bne     @strlen
@slash:
    dey
    lda     (dpkg_aux),y
    cmp     #'/'
    bne     @slash                  ; The path starts with '/' : always found
    lda     #$00
    sta     (dpkg_aux),y

@directory:
    ; The directories of the root are kept, even if they are empty
    ldy     #$00
    lda     (dpkg_aux),y
    beq     @end
@find_slash:
    iny
    lda     (dpkg_aux),y
    beq     @end
    cmp     #'/'
    bne     @find_slash

    jsr     dpkg_rmdir
    bcs     @end                    ; Not empty
    jsr     print_path
    jmp     @parent
.endproc

;----------------------------------------------------------------------
; Check that all the names of the path are in 8.3 format. Another name (or
; "..") could be changed by the CH376 in the name of another file.
; Out: C=0 Ok, C=1 bad path
;----------------------------------------------------------------------
.proc check_path
    ldy     #$00
    lda     (dpkg_aux),y
    cmp     #'/'
    bne     @bad

@name:
    ldx     #$00                    ; Length of the name
@name_char:
    iny
    lda     (dpkg_aux),y
    beq     @name_end
    cmp     #'/'
    beq     @name_end
    cmp     #'.'
    beq     @extension
    inx
    cpx     #8+1
    bne     @name_char
@bad:
    sec
    rts

@extension:
    cpx     #$00
    beq     @bad                    ; Starts with '.'
    ldx     #$00
@extension_char:
    iny
    lda     (dpkg_aux),y
    beq     @name_end
    cmp     #'/'
    beq     @name_end
    cmp     #'.'
    beq     @bad
    inx
    cpx     #3+1
    bne     @extension_char
    beq     @bad                    ; Always

@name_end:
    cpx     #$00
    beq     @bad
    cmp     #'/'
    beq     @name
    clc
    rts
.endproc

;----------------------------------------------------------------------
.proc print_path
    lda     dpkg_flags
    and     #DPKG_VERBOSE
    beq     @end
    print   (dpkg_aux)
    crlf
@end:
    rts
.endproc

;----------------------------------------------------------------------
; No line to write, go to the beginning of the list
;----------------------------------------------------------------------
.proc start
    lda     dpkg_aux
    sta     out
    ldx     dpkg_aux+1
    inx
    stx     out+1
    lda     #$00
    sta     out_length
    sta     list_pos
    sta     list_pos+1
    sta     list_pos+2
    sta     list_pos+3
    rts
.endproc

;----------------------------------------------------------------------
; Open the list of the record dpkg_index
; In : Y = mode
; Out: C=0 Ok, C=1 error
;----------------------------------------------------------------------
.proc open_list
    tya
    pha
    jsr     list_name
    sta     tmp1
    pla
    tay
    lda     tmp1
    jmp     dpkg_open
.endproc

;----------------------------------------------------------------------
; Name of the list of the record dpkg_index
; Out: AX = ptr to the name
;----------------------------------------------------------------------
.proc list_name
    lda     #N_LIST
    jsr     dpkg_ram_name
    pha
    ldy     #AUX_NAME+LIST_NUMBER
    lda     dpkg_index+1
    jsr     @byte
    lda     dpkg_index
    jsr     @byte
    pla
    rts

@byte:
    pha
    lsr
    lsr
    lsr
    lsr
    jsr     @digit
    pla
    and     #$0F
@digit:
    cmp     #$0A
    bcc     @store
    adc     #'a'-'0'-$0A-1          ; C=1
@store:
    adc     #'0'                    ; C=0
    sta     (dpkg_aux),y
    iny
    rts
.endproc

;----------------------------------------------------------------------
; list_pos += AX
;----------------------------------------------------------------------
.proc add_pos
    clc
    adc     list_pos
    sta     list_pos
    txa
    adc     list_pos+1
    sta     list_pos+1
    bcc     @end
    inc     list_pos+2
@end:
    rts
.endproc
