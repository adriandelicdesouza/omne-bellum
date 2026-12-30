$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$AddonDir = Join-Path $RepoRoot "addons\zylann.voxel"
$BinDir = Join-Path $AddonDir "bin"
$EditorDll = Join-Path $BinDir "libvoxel.windows.editor.x86_64.dll"
$ReleaseDll = Join-Path $BinDir "libvoxel.windows.template_release.x86_64.dll"

if ((Test-Path $EditorDll) -and (Test-Path $ReleaseDll)) {
	Write-Host "Zylann Voxel Tools Windows GDExtension is already installed."
	exit 0
}

$TempDir = Join-Path $env:TEMP ("omne_bellum_voxel_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $TempDir | Out-Null

try {
	$ZipPath = Join-Path $TempDir "GodotVoxelExtension.zip"
	$Url = "https://github.com/Zylann/godot_voxel/releases/download/v1.7x/GodotVoxelExtension.zip"
	Write-Host "Downloading Zylann Voxel Tools v1.7x GDExtension..."
	Invoke-WebRequest -Uri $Url -OutFile $ZipPath -Headers @{ "User-Agent" = "omne-bellum" }
	Expand-Archive -Path $ZipPath -DestinationPath $TempDir -Force

	$Src = Join-Path $TempDir "addons\zylann.voxel"
	New-Item -ItemType Directory -Force -Path $BinDir, (Join-Path $AddonDir "editor\icons") | Out-Null
	Copy-Item (Join-Path $Src "LICENSE.md") $AddonDir -Force
	Copy-Item (Join-Path $Src "voxel.gdextension") $AddonDir -Force
	Copy-Item (Join-Path $Src "editor\icons\*") (Join-Path $AddonDir "editor\icons") -Force
	Copy-Item (Join-Path $Src "bin\libvoxel.windows.*.dll") $BinDir -Force
	Write-Host "Installed Zylann Voxel Tools Windows GDExtension into $AddonDir"
} finally {
	if (Test-Path $TempDir) {
		Remove-Item -Recurse -Force $TempDir
	}
}
