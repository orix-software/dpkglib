# dpkglib

Library for Orix (Oric Atmos + Twilighte board, Telestrat) : install a package and keep
the list of the installed packages in a binary database. From C or assembly.

A test `dpkg` command uses it. It is a separate bpm project, `tests/dpkg`, and is not in the
package of the library :

```
dpkg -i package.deb     install a package in /
dpkg -i -v package.deb  the same, and prints each step : decompression, untar...
dpkg -i -p package.deb  the same with a progress bar, -p1 to -p6 : type of the bar
dpkg -r name            remove an installed package
dpkg -l                 list the installed packages, one line for each
dpkg -l -v              the same, with the descriptions
```

`dpkg -l` prints `ii` for an installed package, `iH` if its extraction did not finish, `iF` if it is
extracted but its `postinst` script was not run.

## Package format

A tar archive, compressed as a whole with zx02 (max offset 256). It is the format of the
`.orx` files built by bpm. It is **not** the Debian format : an `ar` archive is rejected
(`DPKG_ERR_FORMAT`).

The archive must contain `etc/bpm/<name>/<version>/bpm.tml` (added by bpm). `name`,
`version`, `cpu` and `description` are read in its `[package]` section. If there are
several `bpm.tml` (old versions left in `build/`), the last one of the archive is used.

### Script run after the extraction : `DEBIAN/postinst`

Same path as in the source tree of a Debian package :

```
DEBIAN/postinst                     optional
etc/bpm/hello/1.0/bpm.tml
bin/hello
```

```bash
#!/bin/bash
echo Configuring hello
mkdir /var/hello
```

After the extraction, it is run with `bash /DEBIAN/postinst` (the bash ROM is needed), then
deleted. The (empty) folder `/DEBIAN` stays on the disk. Limits :

- The commands of `/bin` need the kernel 2025.2 (8 processes). The library saves the C stack and
  the zero page of your program during the script, because a C program uses the same ones : it
  needs a free block of up to 2 KB, or else the error is `postinst not run (2)`.
- With an older kernel, only the commands of the bash ROM (`echo`, `cd`, `mkdir`, `touch`, `rm`...).
  A command of `/bin` would be the 5th process (init, shell, dpkg, bash) : these kernels allow 4
  and **stop the machine** with `Max process reached`.
- `cp` fails with `Out of memory` : the kernel allows 9 `malloc` at the same time, and leaves an
  empty file. Put the files in the package instead.
- With an older kernel, `dpkg -i` must be typed in the shell. Started from a `submit` script, there is no free process
  for bash : the script is not run, the package stays `iF` and the error is `postinst not run (22)`.
- bash does not return the errors of the commands : the package is `ii` even if one failed.

### Build a package

```bash
tests/mkdeb.sh build hello.orx      # needs zx02 in the PATH : https://github.com/dmsc/zx02
```

## C

```c
#include <dpkglib.h>

struct dpkg_package pkg;
unsigned char ret;

if (dpkg_init() != DPKG_OK)             /* mandatory, before all the other functions */
    return 1;                           /* not enough memory */

if (dpkg_install("/home/hello.orx", DPKG_VERBOSE) == DPKG_OK)
    printf("%s installed\n", dpkg_current.name);

for (ret = dpkg_first(&pkg); ret == DPKG_OK; ret = dpkg_next(&pkg))
    printf("%s %s\n", pkg.name, pkg.version);

dpkg_remove("hello", DPKG_VERBOSE);     /* or 0 : does not print the paths */
dpkg_end();                             /* frees the memory : dpkg_current is no more valid */
```

`dpkg_first` and `dpkg_next` skip the removed packages and keep the database open until the last one
(`DPKG_ERR_END`). Call `dpkg_stop()` to leave the loop before, or before another function of the library.
`dpkg_get(index, &pkg)` reads only one record, `DPKG_REMOVED` ones included : it opens the database each
time, and the kernel mounts the disk again at each opening.

`dpkg_init` allocates 1280 bytes with `XMALLOC`. The library has no `DATA` and no `BSS` : it can be
linked in a ROM. It has 28 bytes in the zero page, and zx02lib and tarlib modify the ones of cc65.

Link with `dpkglib.lib`, `zx02lib.lib`, `tarlib.lib` and `pbarlib.lib`, in this order.

| Flag           | Value | Meaning                                                        |
| -------------- | ----- | -------------------------------------------------------------- |
| `DPKG_VERBOSE` | `$02` | Print the path of each extracted entry                         |
| `DPKG_PBAR`    | `$04` | Progress bar (pbarlib). The 2 other flags are ignored          |
| `DPKG_STEPS`   | `$08` | Print each step : `Decompressing (zx02)`, `Extracting the files (untar)`... |

The type of the bar is in `dpkg_pbar_type` : a `PBAR_TYPE_xxx` of `pbar.h`, by default the
first one, `PBAR_TYPE_SLIDE_EQUAL` (`|=====>42%`).

```c
#include <pbar.h>

dpkg_pbar_type = PBAR_TYPE_FRAME;       /* optional */
dpkg_install("/home/hello.orx", DPKG_PBAR);
```

The bar moves between the steps (48% : decompressed, 54% : registered, 99% : extracted), not
during them : zx02lib and tarlib give no progress. For the same reason, the speed of
`PBAR_TYPE_SPEED` stays at 0. Without memory for the bar, the package is installed without it.

| Return             | Value | Meaning                                             |
| ------------------ | ----- | --------------------------------------------------- |
| `DPKG_OK`          | 0     | Done                                                |
| `DPKG_ERR_OPEN`    | 1     | Can not open the package                            |
| `DPKG_ERR_FORMAT`  | 2     | Debian `.deb` (ar archive)                          |
| `DPKG_ERR_TMP`     | 3     | Can not create `/tmp`                               |
| `DPKG_ERR_ZX02`    | 4     | Decompression failed, code of zx02lib in `dpkg_detail` |
| `DPKG_ERR_TAR`     | 5     | Not a tar archive, or truncated                     |
| `DPKG_ERR_NOINFO`  | 6     | No `bpm.tml` with a name and a version              |
| `DPKG_ERR_DB`      | 7     | Can not read or write the database                  |
| `DPKG_ERR_EXTRACT` | 8     | Extraction failed, code of tarlib in `dpkg_detail`  |
| `DPKG_ERR_END`     | 9     | `dpkg_get`, `dpkg_first`, `dpkg_next` : no more package |
| `DPKG_ERR_POSTINST` | 10   | `DEBIAN/postinst` not run, code in `dpkg_detail` (22 : no free process, 2 : not enough memory) |
| `DPKG_ERR_NOPKG`   | 11    | `dpkg_remove` : the package is not installed        |
| `DPKG_ERR_NOLIST`  | 12    | `dpkg_remove` : no list of files, the package was installed by an old version of dpkglib. Install it again first |
| `DPKG_ERR_MEMORY`  | 13    | `dpkg_init` : not enough memory                     |

Assembly : see `src/include/dpkglib.inc`.

## Database

`/var/lib/dpkg/status.db`, blocks of 128 bytes, little endian. `tests/check_db.py` prints it on a PC.

Block 0 :

| Offset | Size | Content                          |
| ------ | ---- | -------------------------------- |
| 0      | 4    | `DPKG`                           |
| 4      | 1    | Format version : 1               |
| 5      | 1    | Length of a record : 128         |
| 6      | 2    | Number of packages               |
| 8      | 120  | 0                                |

Then one block per package. The strings end with `\0` and are truncated if needed :

| Offset | Size | Content                              |
| ------ | ---- | ------------------------------------ |
| 0      | 1    | 0 : removed (free record), 1 : installed, 2 : half installed, 3 : half configured |
| 1      | 20   | Name                                 |
| 21     | 12   | Version                              |
| 33     | 8    | CPU                                  |
| 41     | 4    | Size of the files (bytes)            |
| 45     | 2    | Number of files                      |
| 47     | 81   | Description                          |

### List of the files

`/var/lib/dpkg/info/xxxx.lst`, where `xxxx` is the number of the record (from 0) in hexadecimal.
Text file, one absolute path per line, the directories end with `/`. It is written before the
extraction, so a package which is not complete (`iH`) can be removed.

## Removal

`dpkg -r` deletes the files of the list, then the directories that become empty, the list, and
frees the record. The package is `iH` during the removal : if it is interrupted, start it again.

- The directories of the root (`/bin`, `/usr`...) are always kept. Another directory is deleted only
  if it is empty, even if it existed before the package.
- The files created by `postinst` are not in the list : they stay on the disk, with their directory.
- A file which is also in another package is deleted.
- Nothing checks if another package needs the removed one.

## Limits

- One version per package : installing a package with the same name replaces its record and
  its files, but the files that only exist in the old version are not deleted, and are no more in the list.
- Dependencies are not checked. No other script than `postinst` (no `prerm`).
- Needs free space in `/tmp` for the uncompressed archive (`/tmp/dpkg.tar`, deleted at the end).
- Names in 8.3 format, 48 chars max per path (limits of the CH376 and of the kernel).
- The existing files are replaced, and `..` is not filtered in the names : only install trusted packages.
- No other file must be open during the calls.

## Build

```bash
bpm install
bpm build                   # dpkglib.lib
tests/build_dpkg.sh         # dpkglib.lib, then tests/dpkg/build/bin/dpkg with it
```

## Tests

```bash
tests/build_dpkg.sh
tests/make_data.sh                              # needs zx02 in the PATH
tests/run_oricutron.sh <copy of oricutron>      # deletes /var/lib/dpkg of its sdcard
```

The script of `DEBIAN/postinst` is not run by this test (see above) : type
`dpkg -i /t/p.deb` in the shell after it, it must create `/usr/share/post/ready.txt`.
