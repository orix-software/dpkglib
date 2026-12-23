;----------------------------------------------------------------------
; dpkglib : read the information of a package in its tar archive
;
; Reads all the headers of the archive to count the files and their size,
; and parses etc/bpm/<name>/<version>/bpm.tml ([package] section : name,
; version, cpu, description). If there are several bpm.tml (old versions
; left in the build folder), the last one is used.
;----------------------------------------------------------------------

.feature string_escapes

.include "telestrat.inc"
.include "fcntl.inc"
.include "zeropage.inc"

.include "SDK.mac"

DPKGLIB_INTERNAL = 1
.include "dpkglib.inc"
.include "dpkg_int.inc"

.export dpkg_info

; Used by dpkg_list.s
.export dpkg_tar_first
.export dpkg_tar_open
.export dpkg_tar_next
.export dpkg_tar_name = skip_dot_slash

; ustar header offsets
HDR_NAME        = 0
HDR_SIZE        = 124               ; 12 bytes, octal
HDR_TYPE        = 156               ; '0' or \0 : file
HDR_MAGIC       = 257               ; "ustar"

.segment "RODATA"
magic:          .byte   "ustar"
MAGIC_LENGTH    = * - magic
prefix:         .byte   "etc/bpm/"
PREFIX_LENGTH   = * - prefix
suffix:         .byte   "/bpm.tml"
SUFFIX_LENGTH   = * - suffix
postinst:       .asciiz "DEBIAN/postinst"
section:        .byte   "[package]"
SECTION_LENGTH  = * - section

; Keys of bpm.tml : name (ends with \0), offset in the record, length
keys:
    .byte   "name", 0, DPKG_REC_NAME, DPKG_NAME_LENGTH
    .byte   "version", 0, DPKG_REC_VERSION, DPKG_VERSION_LENGTH
    .byte   "cpu", 0, DPKG_REC_ARCH, DPKG_ARCH_LENGTH
    .byte   "description", 0, DPKG_REC_DESC, DPKG_DESC_LENGTH
    .byte   0                       ; End

; Zero page : dpkg_pos = position of the next header, dpkg_remain = size of the current entry
pos             := dpkg_pos
remain          := dpkg_remain
bytes           := dpkg_lpos        ; 2 bytes : bytes of the block to parse
buf_pos         := dpkg_lpos+2      ; 2 bytes

.segment "CODE"

;----------------------------------------------------------------------
; In : /tmp/dpkg.tar
; Out: A = DPKG_OK, DPKG_ERR_TAR or DPKG_ERR_NOINFO, Z=1 if DPKG_OK
;      dpkg_new = record of the package (status not set)
;----------------------------------------------------------------------
.proc dpkg_info
    ldy     #DPKG_REC_LENGTH-1
    lda     #$00
@clear:
    sta     (dpkg_mem),y
    dey
    bpl     @clear
    sta     dpkg_has_postinst

    jsr     dpkg_tar_first
    bcc     @next_entry
    lda     #DPKG_ERR_TAR
    rts

@next_entry:
    jsr     dpkg_tar_next
    bcs     @error
    beq     @end

    ldy     #HDR_TYPE
    lda     (dpkg_buf),y
    beq     @file
    cmp     #'0'
    bne     @next_entry

@file:
    ldy     #DPKG_REC_FILES
    jsr     inc_record
    bne     @add_size
    iny
    jsr     inc_record
@add_size:
    clc
    ldx     #$00
    ldy     #DPKG_REC_SIZE
@add:
    lda     (dpkg_mem),y
    adc     remain,x
    sta     (dpkg_mem),y
    iny
    inx
    txa
    eor     #$04                    ; C is kept
    bne     @add

    jsr     check_postinst
    jsr     is_bpm_tml
    bcs     @next_entry
    jsr     parse_bpm_tml
    bcc     @next_entry

@error:
    jsr     dpkg_close
    lda     #DPKG_ERR_TAR
    rts

@end:
    jsr     dpkg_close
    ldy     #DPKG_REC_NAME
    lda     (dpkg_mem),y
    beq     @no_info
    ldy     #DPKG_REC_VERSION
    lda     (dpkg_mem),y
    beq     @no_info
    lda     #DPKG_OK
    rts
@no_info:
    lda     #DPKG_ERR_NOINFO
    rts

inc_record:
    lda     (dpkg_mem),y
    clc
    adc     #$01
    sta     (dpkg_mem),y
    rts
.endproc

;----------------------------------------------------------------------
; Open the archive (dpkg_tar_first : at its first entry)
; Out: C=0 Ok, C=1 error
;----------------------------------------------------------------------
.proc dpkg_tar_first
    lda     #$00
    sta     pos
    sta     pos+1
    sta     pos+2
    sta     pos+3
    ; Fall through
.endproc

.proc dpkg_tar_open
    lda     #N_TAR
    ldy     #O_RDONLY
    jmp     dpkg_open_name
.endproc

;----------------------------------------------------------------------
; Read the header of the next entry in (dpkg_buf)
; Out: C=0, Z=0 : remain = size of the entry, its data can be read
;      C=0, Z=1 : end of the archive
;      C=1      : error
;----------------------------------------------------------------------
.proc dpkg_tar_next
    ldx     #pos
    jsr     dpkg_seek
    bcs     @error
    jsr     read_block
    bcs     @error

    ldy     #HDR_NAME
    lda     (dpkg_buf),y
    beq     @end                    ; Empty block

    inc     dpkg_buf+1              ; Second half of the header
    ldx     #MAGIC_LENGTH-1
    ldy     #<HDR_MAGIC+MAGIC_LENGTH-1
@magic:
    lda     (dpkg_buf),y
    cmp     magic,x
    bne     @magic_end
    dey
    dex
    bpl     @magic
@magic_end:
    dec     dpkg_buf+1
    txa
    bpl     @error                  ; Stopped before the end

    jsr     get_size
    jsr     next_pos
    lda     #$01
@end:
    clc
    rts
@error:
    sec
    rts
.endproc

;----------------------------------------------------------------------
; Read 512 bytes in (dpkg_buf)
; Out: C=0 Ok, C=1 error
;----------------------------------------------------------------------
.proc read_block
    fread   (dpkg_buf), BLOCK_SIZE, 1, dpkg_fd
    cmp     #<BLOCK_SIZE
    bne     @error
    cpx     #>BLOCK_SIZE
    bne     @error
    clc
    rts
@error:
    sec
    rts
.endproc

;----------------------------------------------------------------------
; Convert the octal size of the header into remain
;----------------------------------------------------------------------
.proc get_size
    lda     #$00
    sta     remain
    sta     remain+1
    sta     remain+2
    sta     remain+3

    ldy     #HDR_SIZE
@loop:
    lda     (dpkg_buf),y
    cmp     #' '
    beq     @next                   ; Leading spaces (old tar)
    sec
    sbc     #'0'
    cmp     #$08
    bcs     @end                    ; \0 or not a digit : end
    sta     tmp1

    ldx     #$03
@shift:
    asl     remain
    rol     remain+1
    rol     remain+2
    rol     remain+3
    dex
    bne     @shift

    lda     remain
    ora     tmp1
    sta     remain
@next:
    iny
    cpy     #HDR_SIZE+12
    bne     @loop
@end:
    rts
.endproc

;----------------------------------------------------------------------
; pos += 512 + remain rounded up to a multiple of 512
;----------------------------------------------------------------------
.proc next_pos
    ; tmp1-3 = (remain + 1023) / 256, bit 0 cleared
    clc
    lda     remain
    adc     #<(2*BLOCK_SIZE-1)
    lda     remain+1
    adc     #>(2*BLOCK_SIZE-1)
    and     #$FE                    ; C is kept
    sta     tmp1
    lda     remain+2
    adc     #$00
    sta     tmp2
    lda     remain+3
    adc     #$00
    sta     tmp3

    clc
    lda     pos+1
    adc     tmp1
    sta     pos+1
    lda     pos+2
    adc     tmp2
    sta     pos+2
    lda     pos+3
    adc     tmp3
    sta     pos+3
    rts
.endproc

;----------------------------------------------------------------------
; Skip the "./" at the start of the name of the entry
; Out: Y = first char of the name in (dpkg_buf)
;----------------------------------------------------------------------
.proc skip_dot_slash
    ldy     #$00
    lda     (dpkg_buf),y
    cmp     #'.'
    bne     @end
    iny
    lda     (dpkg_buf),y
    iny
    cmp     #'/'
    beq     @end
    ldy     #$00
@end:
    rts
.endproc

;----------------------------------------------------------------------
; Set dpkg_has_postinst if the entry is [./]DEBIAN/postinst
;----------------------------------------------------------------------
.proc check_postinst
    jsr     skip_dot_slash
    ldx     #$00
@loop:
    lda     (dpkg_buf),y
    cmp     postinst,x
    bne     @end
    iny
    inx
    cmp     #$00
    bne     @loop
    inc     dpkg_has_postinst
@end:
    rts
.endproc

;----------------------------------------------------------------------
; Is the name of the entry [./]etc/bpm/.../bpm.tml ?
; Out: C=0 yes, C=1 no
;----------------------------------------------------------------------
.proc is_bpm_tml
    jsr     skip_dot_slash
    ldx     #$00
@prefix_loop:
    lda     (dpkg_buf),y
    cmp     prefix,x
    bne     @no
    iny
    inx
    cpx     #PREFIX_LENGTH
    bne     @prefix_loop

    ; Y = end of the name (100 chars max)
@end_name:
    lda     (dpkg_buf),y
    beq     @suffix
    iny
    cpy     #100
    bne     @end_name

@suffix:
    ; The name has at least 8 chars here (the prefix)
    ldx     #SUFFIX_LENGTH-1
@suffix_loop:
    dey
    lda     (dpkg_buf),y
    cmp     suffix,x
    bne     @no
    dex
    bpl     @suffix_loop
    clc
    rts
@no:
    sec
    rts
.endproc

;----------------------------------------------------------------------
; Parse bpm.tml. The file is just after the header, its size is in remain
; Out: C=0 Ok, C=1 read error
;----------------------------------------------------------------------
.proc parse_bpm_tml
    ; Forget the values of a previous bpm.tml
    lda     #$00
    sta     dpkg_length
    sta     dpkg_in_package
    ldy     #DPKG_REC_NAME
    sta     (dpkg_mem),y
    ldy     #DPKG_REC_VERSION
    sta     (dpkg_mem),y
    ldy     #DPKG_REC_ARCH
    sta     (dpkg_mem),y
    ldy     #DPKG_REC_DESC
    sta     (dpkg_mem),y

@block:
    lda     remain
    ora     remain+1
    ora     remain+2
    ora     remain+3
    bne     @read
    jsr     parse_line              ; Last line, without \n
    clc
    rts

@read:
    jsr     read_block
    bcc     @read_ok
    rts
@read_ok:

    ; bytes = min(remain, 512)
    lda     #<BLOCK_SIZE
    sta     bytes
    lda     #>BLOCK_SIZE
    sta     bytes+1
    lda     remain+3
    ora     remain+2
    bne     @sub
    lda     remain+1
    cmp     #>BLOCK_SIZE
    bcs     @sub
    sta     bytes+1
    lda     remain
    sta     bytes
@sub:
    sec
    lda     remain
    sbc     bytes
    sta     remain
    lda     remain+1
    sbc     bytes+1
    sta     remain+1
    lda     remain+2
    sbc     #$00
    sta     remain+2
    lda     remain+3
    sbc     #$00
    sta     remain+3

    lda     #$00
    sta     buf_pos
    sta     buf_pos+1

@char:
    lda     buf_pos
    cmp     bytes
    bne     @get
    lda     buf_pos+1
    cmp     bytes+1
    bne     @get
    jmp     @block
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
    cmp     #$0A
    beq     @end_of_line
    ldx     dpkg_length
    cpx     #LINE_LENGTH-1
    beq     @char                   ; Line too long : truncated
    pha
    txa
    clc
    adc     #AUX_LINE
    tay
    pla
    sta     (dpkg_aux),y
    inc     dpkg_length
    bne     @char                   ; Always
@end_of_line:
    jsr     parse_line
    jmp     @char
.endproc

;----------------------------------------------------------------------
; Parse the line : [section], or key = "value" in the [package] section
;----------------------------------------------------------------------
.proc parse_line
    lda     #AUX_LINE
    clc
    adc     dpkg_length
    tay
    lda     #$00
    sta     (dpkg_aux),y
    sta     dpkg_length

    ; Y = position in the line, everywhere below
    ldy     #AUX_LINE
    lda     (dpkg_aux),y
    cmp     #'['
    bne     @key

    ldx     #$00
    stx     dpkg_in_package
@section:
    lda     (dpkg_aux),y
    cmp     section,x
    bne     @end
    iny
    inx
    cpx     #SECTION_LENGTH
    bne     @section
    inc     dpkg_in_package
@end:
    rts

@key:
    lda     dpkg_in_package
    beq     @end

    ldx     #$00                    ; X = position in keys
@next_key:
    lda     keys,x
    beq     @end                    ; Unknown key
    ldy     #AUX_LINE
@compare:
    lda     keys,x
    beq     @key_end
    cmp     (dpkg_aux),y
    bne     @skip_key
    inx
    iny
    bne     @compare                ; Always

@skip_key:
    lda     keys,x
    beq     @skip_info
    inx
    bne     @skip_key
@skip_info:
    inx
    inx
    inx
    bne     @next_key               ; Always

@key_end:
    ; The key must be followed by spaces and '=' (not a longer key)
    lda     (dpkg_aux),y
    cmp     #' '
    beq     @space
    cmp     #'='
    bne     @skip_info
@find_quote:
    iny
    lda     (dpkg_aux),y
    beq     @end                    ; No string
    cmp     #'"'
    bne     @find_quote
    beq     @value
@space:
    iny
    bne     @key_end                ; Always

@value:
    ; Y = first quote of the value
    lda     keys+2,x                ; Length
    sta     tmp2
    lda     keys+1,x                ; Offset in the record
    tax
@copy:
    iny
    dec     tmp2
    beq     @copy_end               ; Too long : truncated
    lda     (dpkg_aux),y
    beq     @copy_end
    cmp     #'"'
    beq     @copy_end
    jsr     store
    inx
    bne     @copy                   ; Always
@copy_end:
    lda     #$00
store:
    ; A in the record at X. Keeps X and Y
    sty     tmp1
    pha
    txa
    tay
    pla
    sta     (dpkg_mem),y
    ldy     tmp1
    rts
.endproc
