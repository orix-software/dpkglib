#!/bin/bash
# Generate the test packages in tests/data (needs zx02 in the PATH)
set -e
cd "$(dirname "$0")"
rm -rf data; mkdir -p data/pkg; cd data

tml() { # folder name version description [folder name in etc/bpm]
    local d="$1/etc/bpm/${5:-$2}/$3"
    mkdir -p "$d"
    printf '[[bin]]\nname = "badname"\n\n[package]\nname = "%s"\nversion = "%s"\nauthors = [ "Jede",]\ncpu = "6502"\norixsdk_version = "9.9"\ndescription = "%s"\n\n[dependencies]\nversion = "0.0"\n' \
        "$2" "$3" "$4" > "$d/bpm.tml"
}

# hello 1.0, then 1.1 (a file is replaced by a shorter one)
for v in 1.0 1.1; do
    tml pkg/hello$v hello $v "Say hello"
    mkdir -p pkg/hello$v/usr/share/hello
done
seq 1 400 > pkg/hello1.0/usr/share/hello/data.txt
echo "version 1.1" > pkg/hello1.1/usr/share/hello/data.txt

# Two bpm.tml (the last one is used), long name and long description
tml pkg/multi averyveryverylongname 2025.3 "old" multi
tml pkg/multi averyveryverylongname 2026.12 "$(printf 'x%.0s' $(seq 1 200))" multi
mkdir -p pkg/multi/bin
head -c 3000 /dev/urandom > pkg/multi/bin/multi

# Folder name not in 8.3 format : the extraction fails, the package stays "half installed"
tml pkg/half name-not-in-8.3 1.0 "Half"

# DEBIAN/postinst : only commands of the bash ROM
tml pkg/post post 1.0 "With a script"
mkdir -p pkg/post/DEBIAN pkg/post/usr/share/post
echo "deleted by postinst" > pkg/post/usr/share/post/data.txt
cat > pkg/post/DEBIAN/postinst <<'S'
#!/bin/bash
echo postinst starts
cd /usr/share/post
mkdir cache
touch ready.txt
rm data.txt
echo postinst ends
S

# 40 files and an empty folder : the list of the files is longer than the buffers
tml pkg/many many 1.0 "Many files"
mkdir -p pkg/many/usr/share/many/folder01 pkg/many/usr/share/many/folder02 pkg/many/usr/share/many/empty
for i in $(seq 10 29); do
    echo "$i" > pkg/many/usr/share/many/folder01/file00$i.txt
    echo "$i" > pkg/many/usr/share/many/folder02/file00$i.txt
done

# Errors
mkdir -p pkg/noinfo/noinfo
echo x > pkg/noinfo/noinfo/a.txt

../mkdeb.sh pkg/hello1.0 A.DEB
../mkdeb.sh pkg/hello1.1 B.DEB
../mkdeb.sh pkg/many MANY.DEB
../mkdeb.sh pkg/multi C.DEB
../mkdeb.sh pkg/half HALF.DEB
../mkdeb.sh pkg/post P.DEB
../mkdeb.sh pkg/noinfo NOINFO.DEB
head -c 200 A.DEB > TRUNC.DEB
printf '!<arch>\ndebian-binary   ' > AR.DEB
