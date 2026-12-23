#!/bin/bash
# Build dpkglib, then the test command tests/dpkg with this version of the library
# (not the published one) : tests/dpkg/build/bin/dpkg
set -e
cd "$(dirname "$0")/.."
VERSION=$(sed -n 's/^version = "\(.*\)"/\1/p' bpm.tml)
LIBS=tests/dpkg/orixlibs

[ -d orixlibs/pbarlib ] || bpm --disable-check-update install
# The versions of zx02lib and tarlib which are not published yet are taken in ../
for lib in zx02lib tarlib; do
    v=$(sed -n "s/^$lib = \"\(.*\)\"/\1/p" bpm.tml)
    if [ -f ../$lib/build/usr/share/$lib/$v/$lib.lib ]; then
        mkdir -p orixlibs/$lib/usr/include/asm orixlibs/$lib/usr/share/$lib/$v
        cp ../$lib/build/usr/share/$lib/$v/$lib.lib orixlibs/$lib/usr/share/$lib/$v/
        cp ../$lib/src/include/*.h orixlibs/$lib/usr/include/
        cp ../$lib/src/include/*.inc orixlibs/$lib/usr/include/asm/
    fi
done
# In a folder synchronized by Synology Drive, the library is sometimes truncated :
# check the 2 copies, and build again if needed
for try in 1 2 3; do
    # The .o too : bpm only puts in the library the ones that it has just built
    rm -f dpkglib.lib bpmtmp/*.o
    bpm --disable-check-update build
    if ar65 tv dpkglib.lib > /dev/null && ar65 tv build/usr/share/dpkglib/$VERSION/dpkglib.lib > /dev/null; then
        break
    fi
    [ $try != 3 ] || { echo "dpkglib.lib is damaged"; exit 1; }
done

mkdir -p $LIBS/dpkglib/usr/include/asm $LIBS/dpkglib/usr/share/dpkglib/$VERSION
cp -r orixlibs/zx02lib orixlibs/tarlib orixlibs/pbarlib $LIBS/
cp src/include/dpkglib.h $LIBS/dpkglib/usr/include/
cp src/include/dpkglib.inc $LIBS/dpkglib/usr/include/asm/
cp dpkglib.lib $LIBS/dpkglib/usr/share/dpkglib/$VERSION/

cd tests/dpkg
# bpm does not link the binary again when only a library has changed
rm -f build/bin/dpkg bpmtmp/dpkg bpmtmp/dpkg_*
bpm --disable-check-update build
[ -f build/bin/dpkg ]
