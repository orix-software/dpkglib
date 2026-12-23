;----------------------------------------------------------------------
; dpkglib : memory of the library (internal file)
;
; The library can be in a ROM : nothing is written in CODE, RODATA, DATA or BSS.
; dpkg_init allocates one block (XMALLOC), the small variables are in zero page.
;----------------------------------------------------------------------
.globalzp dpkg_mem, dpkg_aux, dpkg_buf
.globalzp dpkg_index, dpkg_count, dpkg_fd, dpkg_flags, dpkg_db_exists, dpkg_has_postinst
.globalzp dpkg_pos, dpkg_remain, dpkg_lpos, dpkg_length, dpkg_in_package

; (dpkg_mem) : DPKG_NEW and DPKG_REC, see dpkglib.inc
; (dpkg_aux) = (dpkg_mem) + 256
AUX_PATH        = 0                 ; Current path. Must be 0
MAX_PATH        = 49                ; Kernel max path length, with the final \0
AUX_NAME        = AUX_PATH+MAX_PATH ; The kernel can not read a path in a ROM : copy
AUX_LINE        = AUX_NAME+32       ; Line of bpm.tml
LINE_LENGTH     = 112               ; A longer line is truncated
AUX_BAR         = AUX_LINE+LINE_LENGTH ; Ptr returned by pbarInit, $0000 : no bar
AUX_PERCENT     = AUX_BAR+2         ; Displayed
.assert DPKG_AUX_DETAIL = AUX_PERCENT+1, error, "DPKG_AUX_DETAIL"
; (dpkg_mem) + 512 : lines to write (256 bytes)
; (dpkg_buf) = (dpkg_mem) + 768 : block of the archive, or block 0 of the database
BLOCK_SIZE      = 512
BLOCK_LENGTH    = 3*256 + BLOCK_SIZE

; Names for dpkg_ram_name : offset in the table (checked in dpkg_mem.s)
N_DB            = 0                 ; /var/lib/dpkg/status.db
N_TAR           = 24                ; /tmp/dpkg.tar
N_LIST          = 38                ; /var/lib/dpkg/info/0000.lst
N_COMMAND       = 66                ; bash /DEBIAN/postinst
N_POSTINST      = 71                ; /DEBIAN/postinst

.global dpkg_ram_name
.global dpkg_open_name
.global dpkg_open
.global dpkg_close
.global dpkg_seek
