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
# one pass per architecture: arm64 keeps the plain ".o" object names, other
# architectures get a ".<arch>.o" suffix (and build/ppc/rt-<arch>/)
EXE="Deimos Rising"
for ARCH in ${ARCHS:-arm64 x86_64}; do
	CC="clang -arch $ARCH -mmacosx-version-min=11.0"
	if [ $ARCH = arm64 ]; then SUF=.o; RTD=build/ppc/rt; else SUF=.$ARCH.o; RTD=build/ppc/rt-$ARCH; fi
	find $OUT/x -name '*.c' | while read c; do
		o=$c$SUF
		if [ ! -f $o ] || [ $c -nt $o ] || [ xlate/rt/ppccode.h -nt $o ] || [ xlate/rt/ppc.h -nt $o ]; then echo $c; fi
	done | SUF=$SUF CC="$CC" xargs -P 10 -I{} sh -c '$CC -O1 -w -fno-strict-aliasing -Ixlate/rt -c {} -o {}$SUF'
	[ -f $OUT/x/blob.S$SUF ] && [ $OUT/x/blob.S$SUF -nt $OUT/x/code.bin ] || $CC -c $OUT/x/blob.S -o $OUT/x/blob.S$SUF
	mkdir -p $RTD
	for f in xlate/rt/*.m xlate/rt/*.c; do
		o=$RTD/$(basename $f).o
		if [ ! -f $o ] || [ $f -nt $o ] || [ -n "$(find xlate/rt -name '*.h' -newer $o)" ]; then
			echo "cc[$ARCH] $f"
			ARC=-fno-objc-arc
			case $(basename $f) in ae.m|nav.m) ARC=-fobjc-arc ;; esac
			$CC -O1 -g -Wall -Wno-unused-function -Wno-deprecated-declarations $ARC -fno-strict-aliasing -Ixlate/rt -c $f -o $o
		fi
	done
	if [ $ARCH = arm64 ]; then XO="$OUT/x/*.c.o $OUT/x/blob.S.o"; else XO="$OUT/x/*.c$SUF $OUT/x/blob.S$SUF"; fi
	$CC -o "$OUT/$EXE.$ARCH" $RTD/*.o $XO \
		-framework AppKit -framework Foundation -framework Carbon -framework CoreText -framework ImageIO \
		-framework AudioToolbox -framework AVFoundation -framework QuartzCore -framework PDFKit \
		-framework IOKit -framework GameController -Wl,-w
done
set --
for ARCH in ${ARCHS:-arm64 x86_64}; do set -- "$@" "$OUT/$EXE.$ARCH"; done
lipo -create "$@" -output "$OUT/$EXE"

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
# universal build: tag the version (VERSION_SUFFIX= to leave it plain)
V=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
for K in CFBundleShortVersionString CFBundleVersion; do
	/usr/libexec/PlistBuddy -c "Set :$K $V${VERSION_SUFFIX--U2B}" "$APP/Contents/Info.plist"
done
echo "$APP"
