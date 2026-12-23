#!/bin/bash
# Run the tests in Oricutron and check the files and the database.
#   tests/run_oricutron.sh <oricutron folder>
# Needs tests/build_dpkg.sh and tests/make_data.sh. The ROMs must run /etc/autoboot
# (systemd or shell).
# /!\ Use a copy of Oricutron : /var/lib/dpkg of its sdcard is deleted.
# SHOT=folder : saves a picture of the screen every second (needs imagemagick and xdotool).
set -e
cd "$(dirname "$0")"
EMU=$(realpath "${1:?usage: $0 <oricutron folder>}")
SD=$EMU/sdcard

# relocbin.py3 of orix-sdk 2023.3.0 forgets the last byte of the relocation map when the
# size of the program is 8n+1 : the binary does not work. Change its size or fix relocbin.
python3 - dpkg/build/bin/dpkg <<'P'
import sys
data = open(sys.argv[1], "rb").read()
size = data[12] + data[13] * 256
if len(data) - 20 - size < (size + 7) // 8:
    sys.exit("dpkg : truncated relocation map (bug of relocbin.py3)")
P

# Path of a file of the sdcard, whatever the case
sd() { find -L "$SD" -ipath "$SD/$1" | head -1; }
put() { # source, folder, name
    local d; d=$(sd "$2"); d=${d:-$SD/$2}
    mkdir -p "$d"
    find "$d" -maxdepth 1 -iname "$3" -delete
    cp "$1" "$d/$3"
}

for d in T VAR/LIB/DPKG USR/SHARE/HELLO ETC/BPM/HELLO ETC/BPM/MULTI NOINFO DEBIAN USR/SHARE/POST USR/SHARE/MANY ETC/BPM/MANY; do
    p=$(sd $d); [ -z "$p" ] || rm -rf "$p"
done
put dpkg/build/bin/dpkg BIN DPKG
for f in data/*.DEB; do put $f T $(basename $f); done

AUTOBOOT=$(sd ETC/AUTOBOOT)
[ -z "$AUTOBOOT" ] || cp "$AUTOBOOT" autoboot.saved
{
    echo "#!/bin/submit"
    echo "cd /t"
    echo "dpkg -l"
    for f in a c half b p ar trunc noinfo missing; do echo "dpkg -i $f.deb"; done
    echo "dpkg -l"
    # Removal. The record of multi is used again when it is installed again.
    # mine.txt is not in the package many : the file and its folder must be kept
    echo "dpkg -i many.deb"
    echo "dpkg -r averyveryverylongname"
    echo "dpkg -i c.deb"
    echo "cd /usr/share/many"
    echo "touch mine.txt"
    echo "cd /t"
    for p in many many nothere; do echo "dpkg -r $p"; done
    echo "dpkg -l"
    echo "touch done"
    echo "exit"
} > data/autoboot
put data/autoboot ETC AUTOBOOT

(cd "$EMU" && exec ./oricutron > /dev/null 2>&1) &
PID=$!
for ((i = 0; i < 400; i++)); do
    if [ -n "$SHOT" ]; then
        W=$(xdotool search --pid $PID 2>/dev/null | tail -1 || true)
        [ -z "$W" ] || import -window "$W" "$SHOT/$(printf %03d $i).png" 2>/dev/null || true
    fi
    [ -z "$(sd T/DONE)" ] || break
    sleep 1
done
sleep 1
kill $PID 2>/dev/null || true
[ ! -f autoboot.saved ] || { put autoboot.saved ETC AUTOBOOT; rm autoboot.saved; }

FAILED=0
check() { if [ "$2" = "$3" ]; then echo "$1 : OK"; else echo "$1 : FAILED"; echo "  got      $2"; echo "  expected $3"; FAILED=1; fi; }
same() { if cmp -s "$2" "$(sd "$3")"; then echo "$1 : OK"; else echo "$1 : FAILED"; FAILED=1; fi; }

check "end of the tests" "$([ -n "$(sd T/DONE)" ] && echo done)" "done"
S1=$(cat data/pkg/hello1.1/etc/bpm/hello/1.1/bpm.tml data/pkg/hello1.1/usr/share/hello/data.txt | wc -c)
S2=$(find data/pkg/multi -type f -exec cat {} + | wc -c)
S4=$(cat data/pkg/post/etc/bpm/post/1.0/bpm.tml data/pkg/post/DEBIAN/postinst data/pkg/post/usr/share/post/data.txt | wc -c)
S5=$(find data/pkg/many -type f -exec cat {} + | wc -c)
S3=$(cat data/pkg/half/etc/bpm/name-not-in-8.3/1.0/bpm.tml | wc -c)
check "database" "$(python3 check_db.py "$(sd VAR/LIB/DPKG/STATUS.DB)")" \
"installed|hello|1.1|6502|$S1|2|Say hello
installed|averyveryverylongna|2026.12|6502|$S2|3|$(printf 'x%.0s' $(seq 1 80))
half-installed|name-not-in-8.3|1.0|6502|$S3|1|Half
half-configured|post|1.0|6502|$S4|3|With a script
removed|many|1.0|6502|$S5|41|Many files"
same "upgraded file" data/pkg/hello1.1/usr/share/hello/data.txt USR/SHARE/HELLO/DATA.TXT
same "binary file" data/pkg/multi/bin/multi BIN/MULTI
# No free process for bash here (init, shell, submit, dpkg) : postinst must not be run.
# To test it, type "dpkg -i p.deb" in a shell : it creates
# /usr/share/post/ready.txt and deletes data.txt
check "postinst not run" "$(sd USR/SHARE/POST/READY.TXT)" ""
check "postinst deleted" "$(sd DEBIAN/POSTINST)" ""
check "noinfo not extracted" "$(sd NOINFO)" ""
check "list of the files" "$(sort "$(sd VAR/LIB/DPKG/INFO/0001.LST)")" \
"$(cd data/pkg/multi && find . -mindepth 1 \( -type d -printf '/%P/\n' \) -o \( -type f -printf '/%P\n' \) | sort)"
check "list of the removed package deleted" "$(sd VAR/LIB/DPKG/INFO/0004.LST)" ""
check "removed package" "$(find "$(sd USR/SHARE/MANY)" | sed 's#.*/##' | tr '\n' ' ')" "MANY MINE.TXT "
check "empty folder removed" "$(sd ETC/BPM/MANY)" ""
check "temporary file removed" "$(sd TMP/DPKG.TAR)" ""
exit $FAILED
