$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot

try {
    # Resolve Python (prefer py launcher on Windows to skip Microsoft Store alias stub)
    $PythonCmd = $null
    if (Get-Command py -ErrorAction SilentlyContinue) {
        $PythonCmd = "py"
    } elseif (Get-Command python3 -ErrorAction SilentlyContinue) {
        $PythonCmd = "python3"
    } elseif (Get-Command python -ErrorAction SilentlyContinue) {
        $PythonCmd = "python"
    } else {
        throw "Python 3.11+ not found on PATH."
    }

    Write-Host "==> [1/6] check_forbidden.py"
    & $PythonCmd tools/check_forbidden.py
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "==> [2/6] check_boundaries.py"
    & $PythonCmd tools/check_boundaries.py
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "==> [3/6] check_schemas.py"
    & $PythonCmd tools/check_schemas.py
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "==> [4/6] unittest (tools)"
    & $PythonCmd -m unittest discover -s tools
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    # Resolve Godot 4 binary ($env:GODOT_BIN -> PATH -> Downloads fallback)
    $GodotBin = $env:GODOT_BIN
    if (-not $GodotBin) {
        $cmd = Get-Command godot4, godot -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cmd) {
            $GodotBin = $cmd.Source
        } else {
            $dl = Join-Path $HOME "Downloads"
            $cand = Get-ChildItem -Path $dl -Filter "Godot_v4*console*.exe" -ErrorAction SilentlyContinue |
                Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if (-not $cand) {
                $cand = Get-ChildItem -Path $dl -Filter "Godot_v4*.exe" -ErrorAction SilentlyContinue |
                    Sort-Object LastWriteTime -Descending | Select-Object -First 1
            }
            if ($cand) {
                $GodotBin = $cand.FullName
            }
        }
    }
    if (-not $GodotBin -or -not (Test-Path $GodotBin)) {
        throw "Godot 4 binary not found. Set GODOT_BIN or add godot to PATH."
    }

    if (-not (Test-Path (Join-Path $RepoRoot ".godot/global_script_class_cache.cfg"))) {
        Write-Host "==> First run in this checkout: importing assets"
        & $GodotBin --headless --import --path $RepoRoot
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }

    Write-Host "==> [5/6] Godot headless project load ($GodotBin)"
    & $GodotBin --headless --quit --path $RepoRoot
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "==> [6/6] Godot headless invariant suite (tests/run_tests.gd)"
    & $GodotBin --headless --path $RepoRoot --script res://tests/run_tests.gd
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "==> All local CI gates passed."
} finally {
    Pop-Location
}
