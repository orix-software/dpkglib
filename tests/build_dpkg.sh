#!/bin/bash
# Build dpkglib, then the test command tests/dpkg with this version of the library
# (not the published one) : tests/dpkg/build/bin/dpkg
set -e
cd "$(dirname "$0")/.."
VERSION=$(sed -n 's/^version = "\(.*\)"/\1/p' bpm.tml)
LIBS=tests/dpkg/orixlibs

# Library of the project ../$1 in version $2 : path in its build/ folder, nothing if it is not built.
# bpm puts it in usr/lib/tar/tar.lib, the older versions of bpm in usr/share/tarlib/<version>/tarlib.lib :
# the newest file is used
built_lib() {
    local short=${1%lib}
    local files=(usr/share/$1/$2/$1.lib)
    # No version in usr/lib/ : check the one of the project
    if grep -q "^version = \"$2\"" ../$1/bpm.tml 2> /dev/null; then
        files+=(usr/lib/$short/$short.lib)
    fi
    (cd ../$1/build 2> /dev/null && ls -t "${files[@]}" 2> /dev/null | head -n 1) || true
}

# Copies the library $3 (path given by built_lib) of ../$1 in orixlibs/, with the same path. The other
# ones are removed : bpm must not link an old file
copy_lib() {
    rm -rf orixlibs/$1/usr/lib
    rm -f orixlibs/$1/usr/share/$1/$2/*.lib
    mkdir -p orixlibs/$1/$(dirname $3) orixlibs/$1/usr/include/asm
    cp ../$1/build/$3 orixlibs/$1/$3
    cp ../$1/src/include/*.h orixlibs/$1/usr/include/
    cp ../$1/src/include/*.inc orixlibs/$1/usr/include/asm/
}

[ -d orixlibs/pbarlib ] || bpm --disable-check-update install
# The versions of zx02lib and tarlib which are not published yet are taken in ../
for lib in zx02lib tarlib; do
    v=$(sed -n "s/^$lib = \"\(.*\)\"/\1/p" bpm.tml)
    src=$(built_lib $lib $v)
    if [ -n "$src" ]; then
        copy_lib $lib $v $src
    fi
done
# In a folder synchronized by Synology Drive, the library is sometimes truncated :
# check the 2 copies, and build again if needed
for try in 1 2 3; do
    # The .o too : bpm only puts in the library the ones that it has just built
    rm -f dpkglib.lib bpmtmp/*.o
    bpm --disable-check-update build
    built=$(cd build && ls -t usr/lib/dpkg/dpkg.lib usr/share/dpkglib/$VERSION/dpkglib.lib 2> /dev/null | head -n 1)
    if [ -n "$built" ] && ar65 tv dpkglib.lib > /dev/null && ar65 tv build/$built > /dev/null; then
        break
    fi
    [ $try != 3 ] || { echo "dpkglib.lib is damaged"; exit 1; }
done

# Copied again from orixlibs/, without the libraries of the previous build
rm -rf $LIBS/dpkglib $LIBS/zx02lib $LIBS/tarlib $LIBS/pbarlib
mkdir -p $LIBS/dpkglib/usr/include/asm $LIBS/dpkglib/$(dirname $built)
cp -r orixlibs/zx02lib orixlibs/tarlib orixlibs/pbarlib $LIBS/
cp src/include/dpkglib.h $LIBS/dpkglib/usr/include/
cp src/include/dpkglib.inc $LIBS/dpkglib/usr/include/asm/
cp dpkglib.lib $LIBS/dpkglib/$built

cd tests/dpkg
# bpm does not link the binary again when only a library has changed
rm -f build/bin/dpkg bpmtmp/dpkg bpmtmp/dpkg_*
bpm --disable-check-update build
[ -f build/bin/dpkg ]
