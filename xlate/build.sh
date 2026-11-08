#!/bin/sh
# Translates Deimos Rising 1.0.6 (PowerPC CFM application) into
# build/Deimos Rising.app.
# usage: xlate/build.sh [lift]
#
# The application's data fork holds three PEF containers (see its 'cfrg'):
# "Deimos Rising.PPC" (Mac OS 8/9, InterfaceLib), "Deimos Rising.OSX" (Carbon)
# and the FATCarbon selector library. Only the Carbon one is translated.
set -e
cd "$(dirname "$0")/.."
CC="clang -arch arm64 -mmacosx-version-min=11.0"
PY=${PY:-python3}
NAME="Deimos Rising"
GAME="game/Deimos Rising"
ORIG="$GAME/Deimos Rising"
OUT=build/ppc/dr
SRC=$OUT/"Deimos Rising.OSX"
mkdir -p $OUT
[ -f "$SRC" ] && [ "$SRC" -nt "$ORIG" ] || $PY -I tools/cfrg.py "$ORIG" "Deimos Rising.OSX" "$SRC"
$PY -I tools/carboncheck.py "$SRC" | grep -q ', 0 Classic' \
	|| { echo "$SRC is not the Carbon (Mac OS X) build" >&2; exit 1; }
if [ "$1" = lift ] || [ ! -d $OUT/x ]; then
	mkdir -p $OUT/x
	$PY -I xlate/liftppc.py "$SRC" $OUT/x
fi
find $OUT/x -name '*.c' | while read c; do
	o=$c.o
	if [ ! -f $o ] || [ $c -nt $o ] || [ xlate/rt/ppccode.h -nt $o ] || [ xlate/rt/ppc.h -nt $o ]; then echo $c; fi
done | xargs -P 10 -I{} sh -c "$CC -O1 -w -fno-strict-aliasing -Ixlate/rt -c {} -o {}.o"
[ -f $OUT/x/blob.S.o ] && [ $OUT/x/blob.S.o -nt $OUT/x/code.bin ] || $CC -c $OUT/x/blob.S -o $OUT/x/blob.S.o
mkdir -p build/ppc/rt
for f in xlate/rt/*.m xlate/rt/*.c; do
	o=build/ppc/rt/$(basename $f).o
	if [ ! -f $o ] || [ $f -nt $o ] || [ -n "$(find xlate/rt -name '*.h' -newer $o)" ]; then
		echo "cc $f"
		ARC=-fno-objc-arc
		case $(basename $f) in ae.m|nav.m) ARC=-fobjc-arc ;; esac
		$CC -O1 -g -Wall -Wno-unused-function -Wno-deprecated-declarations $ARC -fno-strict-aliasing -Ixlate/rt -c $f -o $o
	fi
done
EXE="Deimos Rising"
$CC -o "$OUT/$EXE" build/ppc/rt/*.o $OUT/x/*.o \
	-framework AppKit -framework Foundation -framework Carbon -framework CoreText -framework ImageIO \
	-framework AudioToolbox -framework AVFoundation -framework QuartzCore -framework PDFKit \
	-framework IOKit -framework GameController -Wl,-w

# the bundle: the translated executable, the original's resource fork, the
# game's " Data" folder, an icon
APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$OUT/$EXE" "$APP/Contents/MacOS/$EXE"
cp "$ORIG/..namedfork/rsrc" "$APP/Contents/Resources/Application.rsrc"
ditto "$GAME/ Data/Paks" "$APP/Contents/Resources/ Data/Paks"
ditto "$GAME/ Data/Local" "$APP/Contents/Resources/ Data/Local"
$PY -I xlate/mkinfo.py "$ORIG" "$EXE" "$NAME" "$APP"
echo "$APP"
