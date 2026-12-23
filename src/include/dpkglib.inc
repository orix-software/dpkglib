;----------------------------------------------------------------------
; dpkglib : install Orix packages and keep the list of installed packages
;
; Assembly usage:
;       jsr     dpkg_init           ; Allocates 1280 bytes
;       ; A = DPKG_OK or DPKG_ERR_MEMORY, Z=1 if DPKG_OK
;
;       lda     #<package_name      ; In RAM : the kernel can not read it in a ROM
;       sta     dpkg_file
;       lda     #>package_name
;       sta     dpkg_file+1
;       lda     #DPKG_VERBOSE       ; flags
;       jsr     dpkg_unpack
;       ; A = DPKG_OK or error code, Z=1 if DPKG_OK
;       ; (dpkg_mem),y : record of the package, y = DPKG_NEW + DPKG_REC_xxx
;       ; (dpkg_aux),y : y = DPKG_AUX_DETAIL, error code of zx02lib, tarlib or bash
;
;       lda     #<index             ; 0 for the first package
;       ldx     #>index
;       jsr     dpkg_read
;       ; A = DPKG_OK, DPKG_ERR_END or DPKG_ERR_DB, Z=1 if DPKG_OK
;       ; (dpkg_mem),y : record of the package, y = DPKG_REC + DPKG_REC_xxx,
;       ; to ignore if its status is DPKG_REMOVED
;
;       jsr     dpkg_first          ; List of all the packages, faster than dpkg_read
;   @loop:
;       bne     @end                ; A = DPKG_OK, DPKG_ERR_END or DPKG_ERR_DB
;       ; (dpkg_mem),y : the same as dpkg_read. The removed packages are skipped
;       jsr     dpkg_next
;       jmp     @loop
;       ; The database is open in the loop : to leave it before the end, or to call
;       ; another function of the library, jsr dpkg_stop first
;
;       lda     #<name
;       sta     dpkg_name
;       lda     #>name
;       sta     dpkg_name+1
;       lda     #DPKG_VERBOSE       ; or 0
;       jsr     dpkg_erase          ; Remove the package
;       ; A = DPKG_OK or error code, Z=1 if DPKG_OK
;
;       jsr     dpkg_end            ; Frees the memory
;
; The library can be in a ROM : nothing is written in CODE, RODATA, DATA or BSS.
; It has 28 bytes in the segment ZEROPAGE, and modifies sreg, regsave, ptr1-4 and
; tmp1-4 of cc65. dpkg_file and dpkg_name are in ptr1.
;----------------------------------------------------------------------

.ifndef DPKGLIB_INC
DPKGLIB_INC = 1

.ifndef DPKGLIB_INTERNAL
    .import dpkg_init
    .import dpkg_end
    .import dpkg_unpack
    .import dpkg_read
    .import dpkg_first
    .import dpkg_next
    .import dpkg_stop
    .import dpkg_erase
    .importzp dpkg_mem
    .importzp dpkg_aux
.endif

.globalzp ptr1                      ; cc65
dpkg_file           := ptr1
dpkg_name           := ptr1

; Offsets in (dpkg_mem)
DPKG_NEW            = 0     ; Package of the last dpkg_unpack or dpkg_erase
DPKG_REC            = 128   ; Last record read by dpkg_read
; Offsets in (dpkg_aux)
DPKG_AUX_DETAIL     = 196
DPKG_AUX_PBAR_TYPE  = 197   ; PBAR_TYPE_xxx of pbar.inc, default : 1 (SLIDE_EQUAL)

; Return codes
DPKG_OK             = 0     ; Done
DPKG_ERR_OPEN       = 1     ; Can not open the package
DPKG_ERR_FORMAT     = 2     ; Debian .deb (ar archive), not an Orix package
DPKG_ERR_TMP        = 3     ; Can not create /tmp
DPKG_ERR_ZX02       = 4     ; Decompression failed, see dpkg_detail
DPKG_ERR_TAR        = 5     ; Not a tar archive, or truncated
DPKG_ERR_NOINFO     = 6     ; No etc/bpm/.../bpm.tml with a name and a version
DPKG_ERR_DB         = 7     ; Can not read or write the database
DPKG_ERR_EXTRACT    = 8     ; Extraction failed, see dpkg_detail
DPKG_ERR_END        = 9     ; No package at this index
DPKG_ERR_POSTINST   = 10    ; DEBIAN/postinst not run, see dpkg_detail
DPKG_ERR_NOPKG      = 11    ; The package is not installed
DPKG_ERR_NOLIST     = 12    ; No list of files : installed by an old version of dpkglib
DPKG_ERR_MEMORY     = 13    ; Out of memory

; Flags
DPKG_VERBOSE        = $02   ; Print the path of each extracted entry (= TAR_VERBOSE)
DPKG_PBAR           = $04   ; Progress bar (pbarlib). The 2 others are ignored
DPKG_STEPS          = $08   ; Print each step : decompression, extraction...

; Status
DPKG_REMOVED        = 0     ; Free record
DPKG_INSTALLED      = 1
DPKG_HALF_INSTALLED = 2     ; The extraction was interrupted
DPKG_HALF_CONFIGURED = 3    ; Extracted, but DEBIAN/postinst did not finish

; Record of the database
DPKG_REC_STATUS     = 0
DPKG_REC_NAME       = 1
DPKG_REC_VERSION    = 21
DPKG_REC_ARCH       = 33
DPKG_REC_SIZE       = 41    ; 4 bytes
DPKG_REC_FILES      = 45    ; 2 bytes
DPKG_REC_DESC       = 47
DPKG_REC_LENGTH     = 128

DPKG_NAME_LENGTH    = 20    ; With the final \0, like the others
DPKG_VERSION_LENGTH = 12
DPKG_ARCH_LENGTH    = 8
DPKG_DESC_LENGTH    = 81

.endif
