Windows:

To build the Steam version, run this from the top folder of the repository:

powershell -ExecutionPolicy Bypass -File Tools\Build\build-windows.ps1 -Steam

The programs are put in the build folder. STEAM_VARIANT doesn't change anything
on Windows yet, so this version works the same as the normal one.

Linux:

To build the Steam version, run this from the top folder of the repository:

docker run --rm -v "$PWD:/src" registry.gitlab.steamos.cloud/steamrt/scout/sdk /src/Tools/Build/build-linux.sh --steam /src/build

The programs are put in the build folder. No patch is needed any more. The
changes from steamlinux.diff are now in the source.

METROIDHunter_ used distrobox for earlier releases, which works too.


Remarks about alienarena.zip:
It's the last uploaded zip to steam for windows and linux users for 7.72.3.
