<#
.SYNOPSIS
Starts a dedicated server on Windows, checks that it loads a map and lets a
player join, then checks that it quits cleanly.

.DESCRIPTION
    powershell -ExecutionPolicy Bypass -File Tools\Build\test-server.ps1 build

The server is private, only listens on this computer, and runs in a temporary
folder. -GameDir tests a game folder, such as an unpacked release, instead of
this one.

.NOTES
Authored by Cheney - December 2026
#>
param(
	[Parameter(Mandatory)] [string]$BuildDir,
	[string]$Map = 'dm-deathray',
	[int]$Port = 27999,
	[string]$GameDir
)

$ErrorActionPreference = 'Stop'

if (-not $GameDir) { $GameDir = "$PSScriptRoot\..\.." }
$top = (Resolve-Path $GameDir).Path
$BuildDir = (Resolve-Path $BuildDir).Path
$work = Join-Path ([IO.Path]::GetTempPath()) "aa-server-test-$([Guid]::NewGuid().ToString('N'))"
$password = [Guid]::NewGuid().ToString('N')
$server = $null
$udp = $null
$passed = $false
$oldAppData = $env:APPDATA

# Sends a request and returns the reply that starts with the wanted text.
function Send-Request([string]$Text, [string]$Want) {
	$from = New-Object Net.IPEndPoint([Net.IPAddress]::Any, 0)
	$bytes = [byte[]](255, 255, 255, 255) + [Text.Encoding]::ASCII.GetBytes($Text)
	try {
		[void]$udp.Send($bytes, $bytes.Length)
		for ($i = 0; $i -lt 20; $i++) {
			$reply = $udp.Receive([ref]$from)
			if ($reply.Length -le 4) { continue }
			$body = [Text.Encoding]::ASCII.GetString($reply, 4, $reply.Length - 4)
			if ($body.StartsWith($Want)) { return $body }
		}
	} catch [Net.Sockets.SocketException] {
		# No reply yet. The caller decides whether to try again.
	}
	return ''
}

function Assert-Running([string]$When) {
	if ($server.HasExited) {
		throw ('the server stopped {0}, with code 0x{1:x8}' -f $When, $server.ExitCode)
	}
}

try {
	# Copy only what the server needs. The game's own DLLs are used, as they
	# would be for players.
	New-Item -ItemType Directory "$work\data1\maps", "$work\data1\pics", "$work\appdata" | Out-Null
	Copy-Item "$top\*.dll" $work
	Copy-Item "$BuildDir\*" $work -Include '*.exe', '*.dll' -Force
	Copy-Item -Recurse "$top\arena" "$work\arena"
	Copy-Item -Recurse "$top\data1\botinfo" "$work\data1\botinfo"
	Copy-Item "$top\data1\pics\colormap.pcx" "$work\data1\pics"
	Copy-Item "$top\data1\maps\$Map.bsp" "$work\data1\maps"

	# A relative path, because the game crashes on exit if %APPDATA% is 47
	# characters or longer (see STATS_ST_Write in cl_stats.c).
	$env:APPDATA = 'appdata'
	$server = Start-Process "$work\alienarena.exe" -WorkingDirectory $work -PassThru `
		-WindowStyle Minimized -ArgumentList ('+set dedicated 1 +set sv_public 0 ' +
		"+set ip 127.0.0.1 +set port $Port +set maxclients 4 +set logfile 2 " +
		"+set rcon_password $password +map $Map")
	[void]$server.Handle # keeps the exit code available

	$udp = New-Object Net.Sockets.UdpClient
	$udp.Client.ReceiveTimeout = 1000
	$udp.Connect('127.0.0.1', $Port)

	$status = ''
	for ($i = 0; $i -lt 30 -and -not $status.Contains("\mapname\$Map\"); $i++) {
		Assert-Running 'while starting'
		$status = Send-Request 'status' 'print'
		if (-not $status) { Start-Sleep -Milliseconds 500 }
	}
	if (-not $status.Contains("\mapname\$Map\")) { throw "no answer showing the map $Map" }
	Write-Host "The server loaded $Map"

	$protocol = [regex]::Match($status, '\\protocol\\(\d+)').Groups[1].Value
	$challenge = [regex]::Match((Send-Request "getchallenge`n" 'challenge'), '-?\d+').Value
	$reply = Send-Request ("connect $protocol 1234 $challenge " +
		"`"\name\BuildTest\skin\male/grunt\rate\25000`"`n") 'client_connect'
	Start-Sleep -Seconds 1
	Assert-Running 'when a player joined'
	if (-not $reply) { throw "the server didn't let a player join" }
	Write-Host 'A player joined'

	# Let it run for a few seconds, then check it's still working.
	Start-Sleep -Seconds 5
	Assert-Running 'while running'
	if (-not (Send-Request 'status' 'print').Contains("\mapname\$Map\")) {
		throw 'the server stopped answering'
	}

	[void](Send-Request "rcon $password quit`n" 'none')
	if (-not $server.WaitForExit(10000)) { throw "the server didn't quit" }
	if ($server.ExitCode -ne 0) { throw ('the server quit with code 0x{0:x8}' -f $server.ExitCode) }
	$passed = $true
	Write-Host 'Passed: the server loaded a map, let a player join and quit cleanly.'
} catch {
	Write-Host "FAILED: $_"
	Get-ChildItem $work -Recurse -Filter '*console.log' -ErrorAction SilentlyContinue |
		ForEach-Object { Write-Host "--- $($_.Name) ---"; Get-Content $_.FullName | Write-Host }
} finally {
	$env:APPDATA = $oldAppData
	if ($udp) { $udp.Close() }
	if ($server -and -not $server.HasExited) { $server.Kill(); [void]$server.WaitForExit(5000) }
	Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
if (-not $passed) { exit 1 }
