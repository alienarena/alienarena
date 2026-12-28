Windows:

Uncomment this line in vs2010/include:
#define STEAM_VARIANT 1

Then build the release version in visual studio.

Linux:

To build the Steam version, run this from the top folder of the repository:

docker run --rm -v "$PWD:/src" registry.gitlab.steamos.cloud/steamrt/scout/sdk /src/Tools/Build/build-linux.sh --steam /src/build

The programs are put in the build folder. No patch is needed any more. The
changes from steamlinux.diff are now in the source.

METROIDHunter_ used distrobox for earlier releases, which works too.


Remarks about alienarena.zip:
It's the last uploaded zip to steam for windows and linux users for 7.72.3.
