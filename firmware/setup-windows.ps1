# AP SpeedDash firmware - one-shot setup for a new Windows PC.
#
# Installs the exact toolchain used by the project, applies the LovyanGFX patch,
# compiles the firmware and (optionally) flashes it:
#
#   powershell -ExecutionPolicy Bypass -File firmware\setup-windows.ps1            # setup + compile
#   powershell -ExecutionPolicy Bypass -File firmware\setup-windows.ps1 -Port COM3 # ... and flash
#
# Pinned versions (the firmware is written for these):
#   arduino-cli (winget ArduinoSA.CLI), ESP32 core esp32:esp32@4.0.0,
#   LovyanGFX@1.3.0 (+ patches\Panel_CVBS.inl), mcp_can@1.5.1
param([string]$Port = "")

$ErrorActionPreference = "Stop"
$here   = Split-Path -Parent $MyInvocation.MyCommand.Path
$sketch = Join-Path $here "ESP32_BT_Bridge"
$fqbn   = "esp32:esp32:esp32:PartitionScheme=huge_app"

function Step($t) { Write-Host "`n== $t" -ForegroundColor Cyan }

Step "arduino-cli"
$cli = Get-Command arduino-cli -ErrorAction SilentlyContinue
if (-not $cli) {
  winget install --id ArduinoSA.CLI --silent --accept-package-agreements --accept-source-agreements
  $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
}
$cli = (Get-Command arduino-cli).Source

Step "ESP32 core 4.0.0"
& $cli config init --overwrite | Out-Null
& $cli config add board_manager.additional_urls https://espressif.github.io/arduino-esp32/package_esp32_index.json
& $cli core update-index
& $cli core install esp32:esp32@4.0.0

Step "Libraries"
& $cli lib install "LovyanGFX@1.3.0" "mcp_can@1.5.1"

Step "LovyanGFX patch (ESP-IDF 6 DAC names)"
$libs = Join-Path ([Environment]::GetFolderPath('MyDocuments')) "Arduino\libraries"
$target = Join-Path $libs "LovyanGFX\src\lgfx\v1\platforms\esp32\Panel_CVBS.inl"
Copy-Item (Join-Path $here "patches\Panel_CVBS.inl") $target -Force
Write-Host "patched: $target"

Step "Compile"
& $cli compile -b $fqbn $sketch
if ($LASTEXITCODE -ne 0) { throw "compile failed" }

if ($Port) {
  Step "Flash to $Port"
  & $cli upload -p $Port -b $fqbn $sketch
}

Write-Host "`nPronto. USB do ESP32 (CP2102) sem porta COM? Instale o driver 'CP210x Universal Windows Driver' da Silicon Labs." -ForegroundColor Green
