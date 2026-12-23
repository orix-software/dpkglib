#ifndef DPKGLIB_H
#define DPKGLIB_H

/*
 * dpkglib : install Orix packages and keep the list of installed packages
 *
 * Link with dpkglib.lib, zx02lib.lib, tarlib.lib and pbarlib.lib (in this
 * order).
 *
 * A package (.deb, or .opk built by bpm) is a tar archive compressed as a
 * whole with zx02 (max offset 256). It must contain
 * etc/bpm/<name>/<version>/bpm.tml, which gives the name, the version...
 *
 * If it contains DEBIAN/postinst (bash script), it is run after the
 * extraction with the 'bash' command, then deleted. It can only use the
 * commands of the bash ROM (echo, cd, mkdir, touch, rm...), not the ones of
 * /bin, and not cp (see README.md).
 */

/* Return codes */
#define DPKG_OK          0   /* Done */
#define DPKG_ERR_OPEN    1   /* Can not open the package */
#define DPKG_ERR_FORMAT  2   /* Debian .deb (ar archive), not an Orix package */
#define DPKG_ERR_TMP     3   /* Can not create /tmp */
#define DPKG_ERR_ZX02    4   /* Decompression failed, dpkg_detail = ZX02_ERR_xxx */
#define DPKG_ERR_TAR     5   /* Not a tar archive, or truncated */
#define DPKG_ERR_NOINFO  6   /* No etc/bpm/.../bpm.tml with a name and a version */
#define DPKG_ERR_DB      7   /* Can not read or write the database */
#define DPKG_ERR_EXTRACT 8   /* Extraction failed, dpkg_detail = TAR_ERR_xxx */
#define DPKG_ERR_END     9   /* dpkg_get() : no package at this index */
#define DPKG_ERR_POSTINST 10 /* DEBIAN/postinst not run, code in dpkg_detail (22 : no free process) */
#define DPKG_ERR_NOPKG   11  /* dpkg_remove() : the package is not installed */
#define DPKG_ERR_NOLIST  12  /* dpkg_remove() : no list of files, installed by an old version of dpkglib */

#define DPKG_ERR_MEMORY  13  /* dpkg_init() : out of memory */

/* Flags of dpkg_install() */
#define DPKG_VERBOSE     0x02 /* Print the path of each extracted entry */
#define DPKG_PBAR        0x04 /* Progress bar (pbarlib). The 2 others are ignored */
#define DPKG_STEPS       0x08 /* Print each step : decompression, extraction... */

/* Values of dpkg_package.status */
#define DPKG_REMOVED        0 /* Free record : ignore it */
#define DPKG_INSTALLED      1
#define DPKG_HALF_INSTALLED 2 /* The extraction was interrupted */
#define DPKG_HALF_CONFIGURED 3 /* Extracted, but DEBIAN/postinst did not finish */

/* Record of the database : 128 bytes, also the format on the disk */
struct dpkg_package {
    unsigned char status;
    char          name[20];         /* All the strings end with \0 */
    char          version[12];
    char          arch[8];
    unsigned long size;             /* Bytes, sum of the files */
    unsigned int  files;            /* Number of files */
    char          description[81];
};

/*
 * dpkg_init() must be called before the other functions : it allocates 1280 bytes.
 * It returns DPKG_OK or DPKG_ERR_MEMORY. dpkg_end() frees them : dpkg_current and
 * dpkg_detail can not be used any more.
 */
unsigned char dpkg_init(void);
void dpkg_end(void);

/* Memory of the library, do not use it directly */
extern unsigned char *dpkg_mem;
#pragma zpsym("dpkg_mem")

/* Package of the last dpkg_install() or dpkg_remove(). Valid if it returned DPKG_OK,
 * DPKG_ERR_EXTRACT or DPKG_ERR_POSTINST */
#define dpkg_current     (*(struct dpkg_package *)dpkg_mem)

/* Error code of zx02lib, tarlib or bash, for DPKG_ERR_ZX02, DPKG_ERR_EXTRACT
 * and DPKG_ERR_POSTINST */
#define dpkg_detail      (dpkg_mem[256 + 196])

/* Type of the bar of DPKG_PBAR : PBAR_TYPE_xxx of pbar.h (1 to 6).
 * Default : 1 (PBAR_TYPE_SLIDE_EQUAL) */
#define dpkg_pbar_type   (dpkg_mem[256 + 197])

/*
 * Install the package 'file' in / and register it in the database.
 * A package with the same name is replaced. No file must be open.
 */
unsigned char __fastcall__ dpkg_install(const char *file, unsigned char flags);

/*
 * Remove the installed package 'name' : its files, the directories that become
 * empty (except the ones of the root) and its record. No file must be open.
 * flags : DPKG_VERBOSE (print each deleted path) or 0.
 */
unsigned char __fastcall__ dpkg_remove(const char *name, unsigned char flags);

/*
 * Read the package number 'index' (0 for the first) of the database in 'pkg'.
 * Returns DPKG_ERR_END after the last one (or if nothing was ever installed).
 * The records with the status DPKG_REMOVED must be ignored.
 */
unsigned char __fastcall__ dpkg_get(unsigned int index, struct dpkg_package *pkg);

/*
 * Read all the installed packages, without the removed ones. Faster than dpkg_get() :
 * the database stays open.
 *     for (ret = dpkg_first(&pkg); ret == DPKG_OK; ret = dpkg_next(&pkg)) ...
 * They return DPKG_ERR_END after the last one, and close the database. To leave the loop
 * before, or to call another function of the library, call dpkg_stop() first.
 */
unsigned char __fastcall__ dpkg_first(struct dpkg_package *pkg);
unsigned char __fastcall__ dpkg_next(struct dpkg_package *pkg);
void dpkg_stop(void);

#endif
