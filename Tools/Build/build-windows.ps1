<#
.SYNOPSIS
Builds the Windows version of Alien Arena (Release, 32-bit).

.DESCRIPTION
Sets up the libraries, then builds the game with Visual Studio 2022. The
automatic builds on GitHub run this script, and it can also be run by hand:

    powershell -ExecutionPolicy Bypass -File Tools\Build\build-windows.ps1

It needs Visual Studio 2022 with "Desktop development with C++". The first run
downloads the OpenAL headers. alienarena.exe and libcurl.dll are put in the
output folder, "build" by default.

-Steam builds the Steam version, by defining STEAM_VARIANT.

.NOTES
Authored by Cheney - December 2026
#>
param([string]$OutputDir = 'build', [switch]$Steam)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$top = (Resolve-Path "$PSScriptRoot\..\..").Path
$vs2010 = "$top\vs2010"
$libsrc = "$vs2010\libsrc"
$include = "$vs2010\include"
$tar = "$env:SystemRoot\System32\tar.exe"

function Expand-Library([string]$Zip, [string]$Folder) {
	if (Test-Path "$libsrc\$Folder") { return }
	Write-Host "Unpacking $Folder"
	# Unpack elsewhere first, so a failed run doesn't leave half a library.
	$temp = "$libsrc\unpacking"
	if (Test-Path $temp) { Remove-Item -Recurse -Force $temp }
	New-Item -ItemType Directory -Force $temp | Out-Null
	& $tar -xf $Zip -C $temp
	if ($LASTEXITCODE -ne 0) { throw "Couldn't unpack $Zip" }
	Move-Item "$temp\$Folder" "$libsrc\$Folder"
	Remove-Item -Recurse -Force $temp
}

# --- Libraries ---------------------------------------------------------------

New-Item -ItemType Directory -Force $libsrc | Out-Null
$zips = "$top\lib_zipfiles"
$curl = 'curl-8.15.0_5-win32-mingw'
Expand-Library "$zips\zlib125.zip" 'zlib-1.2.5'
Expand-Library "$zips\libogg-1.2.0.zip" 'libogg-1.2.0'
Expand-Library "$zips\libvorbis-1.3.1.zip" 'libvorbis-1.3.1'
Expand-Library "$zips\jpegsr8b.zip" 'jpeg-8b'
Expand-Library "$zips\ft242.zip" 'freetype-2.4.2'
Expand-Library "$zips\ode-0.11.1.zip" 'ode-0.11.1'
Expand-Library "$zips\$curl.zip" $curl

# The projects copy headers to these folders, but don't create them.
foreach ($name in 'curl', 'jpeg', 'ode', 'ogg', 'vorbis') {
	New-Item -ItemType Directory -Force "$include\$name" | Out-Null
}

# ODE's own setup tool makes the same file from this one.
$odeConfig = "$libsrc\ode-0.11.1\ode\src\config.h"
if (-not (Test-Path $odeConfig)) {
	Copy-Item "$libsrc\ode-0.11.1\build\config-default.h" $odeConfig
}

# libcurl is ready-made. See lib_zipfiles\libcurl.readme.txt.
New-Item -ItemType Directory -Force "$vs2010\lib\Release" | Out-Null
Copy-Item "$libsrc\$curl\include\curl\*" "$include\curl"
Copy-Item "$libsrc\$curl\lib\libcurl.dll.a" "$vs2010\lib\Release\libcurl.lib"

# Only the OpenAL headers are needed. The game loads OpenAL when it starts.
$openal = 'openal-soft-1.25.2-bin'
if (-not (Test-Path "$libsrc\$openal")) {
	$zip = "$libsrc\$openal.zip"
	Write-Host "Downloading $openal"
	[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
	Invoke-WebRequest -UseBasicParsing -OutFile $zip `
		"https://github.com/kcat/openal-soft/releases/download/1.25.2/$openal.zip"
	$hash = (Get-FileHash -Algorithm SHA256 $zip).Hash
	if ($hash -ne '67A0C4B800BD860C93C04F38CAF8CBE4875F9C84700AC430EFC451F70E265434') {
		Remove-Item $zip
		throw "The OpenAL download doesn't match its expected checksum"
	}
	Expand-Library $zip $openal
	Remove-Item $zip
}

# --- Build -------------------------------------------------------------------

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$msbuild = $null
if (Test-Path $vswhere) {
	$msbuild = & $vswhere -latest -products * -version '[17.0,18.0)' `
		-requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 `
		-find 'MSBuild\**\Bin\MSBuild.exe' | Select-Object -First 1
}
if (-not $msbuild) { throw 'Visual Studio 2022 with C++ was not found' }

# Visual Studio doesn't notice when STEAM_VARIANT changes, so rebuild everything
# if the last build here was the other version, or stopped while switching.
$variant = if ($Steam) { 'steam' } else { 'standard' }
$variantFile = "$vs2010\Release\variant.txt"
$target = 'Build'
if (Test-Path "$vs2010\Release") {
	$last = if (Test-Path $variantFile) { Get-Content $variantFile } else { 'standard' }
	if ($last -ne $variant) { $target = 'Rebuild' }
}
New-Item -ItemType Directory -Force "$vs2010\Release" | Out-Null
Set-Content $variantFile $(if ($target -eq 'Rebuild') { 'unfinished' } else { $variant })

# The game packs its structs to 1 byte, which newer Windows SDKs refuse to
# compile unless this is defined.
$oldCL = $env:CL
$env:CL = "$oldCL /DWINDOWS_IGNORE_PACKING_MISMATCH"
if ($Steam) { $env:CL += ' /DSTEAM_VARIANT' }
try {
	& $msbuild "$top\alienarena_w32.sln" "/t:$target" /m /nologo /v:minimal `
		/p:Configuration=Release /p:Platform=Win32 `
		/p:PlatformToolset=v143 /p:WindowsTargetPlatformVersion=10.0 `
		"/p:OpenALIncludeDir=$libsrc\$openal\include\AL"
	if ($LASTEXITCODE -ne 0) { throw 'The build failed' }
} finally {
	$env:CL = $oldCL
}

Set-Content $variantFile $variant

New-Item -ItemType Directory -Force $OutputDir | Out-Null
Copy-Item "$vs2010\bin\Release\crx.exe" "$OutputDir\alienarena.exe"
Copy-Item "$libsrc\$curl\bin\libcurl.dll" $OutputDir
Write-Host "Built the $variant version: $((Resolve-Path $OutputDir).Path)\alienarena.exe"
