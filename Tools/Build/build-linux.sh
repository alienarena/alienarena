#!/bin/bash
#
# Authored by Cheney - December 2026
#
# Builds the Linux client and dedicated server. The automatic builds on
# GitHub run this script, and it can also be run by hand.
#
#   Tools/Build/build-linux.sh [--steam] [--install-deps] [output folder]
#
#   --steam         build the Steam version (run this in a Steam container)
#   --install-deps  install the needed packages first (Ubuntu/Debian, as root)
#
# The programs are put in the output folder, "build" by default.
# The source folder isn't changed, unless it's also the output folder.

set -e -o pipefail

steam=no
install_deps=no
out=build

for arg in "$@"; do
	case "$arg" in
		--steam) steam=yes ;;
		--install-deps) install_deps=yes ;;
		-*) echo "Unknown option: $arg" >&2; exit 2 ;;
		*) out=$arg ;;
	esac
done

top=$(cd "$(dirname "$0")/../.." && pwd)

if [ "$install_deps" = yes ]; then
	export DEBIAN_FRONTEND=noninteractive
	apt-get update -q
	apt-get install -q -y --no-install-recommends \
		build-essential pkg-config libx11-dev libxext-dev libxxf86vm-dev libgl1-mesa-dev \
		libopenal-dev libogg-dev libvorbis-dev libcurl4-gnutls-dev \
		libfreetype-dev libjpeg-dev zlib1g-dev
fi

mkdir -p "$out"
cd "$out"

if [ "$steam" = yes ]; then
	export CPPFLAGS="$CPPFLAGS -DSTEAM_VARIANT=1"
fi

"$top/configure" --without-data1pkg --with-xf86vm --with-zlib
make -j"$(nproc)"

cp source/alienarena source/alienarena-ded .

for program in alienarena alienarena-ded; do
	# "not found" means a library is missing. The programs wouldn't start.
	if ldd "$program" | grep "not found"; then
		exit 1
	fi
	echo "$program needs glibc $(objdump -T "$program" \
		| grep -o 'GLIBC_[0-9.]*' | sort -u -V | tail -n 1 | cut -d_ -f2) or newer"
done
