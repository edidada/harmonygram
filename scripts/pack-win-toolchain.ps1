# Packs a Windows-side HarmonyOS toolchain so a GitHub-hosted Windows runner can
# build the HAP with it (see `hap-windows-hosted` in harmony-build.yml).
#
# Why this exists: the public Huawei Cloud mirror only publishes the *Linux*
# Command Line Tools, and the Windows ones are behind the download page's login
# wall. If you installed DevEco Studio on Windows, you already have everything
# the compiler needs — this script collects just the parts `hvigorw assembleHap`
# touches and leaves behind the IDE, the native NDK and the previewer.
#
#   .\scripts\pack-win-toolchain.ps1
#   .\scripts\pack-win-toolchain.ps1 -DevecoHome 'D:\Program Files\Huawei\DevEco Studio'
#
# Then publish the archive somewhere CI can read (a *private* release asset is the
# licence-safe option: the SDK may not be redistributed publicly) and set the
# repository variables HARMONY_WIN_TOOLCHAIN_URL / _KEY / _SHA256.

[CmdletBinding()]
param(
  [string] $DevecoHome = 'D:\Program Files\Huawei\DevEco Studio',
  [string] $Out = (Join-Path ([Environment]::GetFolderPath('Desktop')) 'harmony-toolchain-win.zip'),
  # ArkTS-only apps do not need the native toolchain (2.6 GB) or the previewer.
  [switch] $IncludeNative
)

$ErrorActionPreference = 'Stop'

$sdk = Join-Path $DevecoHome 'sdk'
$default = Join-Path $sdk 'default'
if (-not (Test-Path -LiteralPath (Join-Path $default 'sdk-pkg.json'))) {
  throw "no sdk\default\sdk-pkg.json under $DevecoHome — is DevEco Studio installed there?"
}

# Relative paths, copied with their directory structure intact.
$wanted = @(
  'sdk\default\sdk-pkg.json',
  'sdk\default\openharmony\ets',
  'sdk\default\openharmony\js',
  'sdk\default\openharmony\toolchains',
  'sdk\default\hms\ets',
  'sdk\default\hms\toolchains',
  'tools\hvigor',
  'tools\ohpm',
  'tools\node'
)
if ($IncludeNative) {
  $wanted += 'sdk\default\openharmony\native'
  $wanted += 'sdk\default\hms\native'
}

$staging = Join-Path ([IO.Path]::GetTempPath()) ('harmony-toolchain-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force -Path $staging | Out-Null

try {
  $total = 0
  foreach ($relative in $wanted) {
    $source = Join-Path $DevecoHome $relative
    if (-not (Test-Path -LiteralPath $source)) {
      Write-Warning "skipping missing $relative"
      continue
    }
    $target = Join-Path $staging $relative
    New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
    Copy-Item -LiteralPath $source -Destination $target -Recurse -Force
    $bytes = (Get-ChildItem -LiteralPath $target -Recurse -File | Measure-Object -Property Length -Sum).Sum
    $total += $bytes
    '{0,-40} {1,8:N1} MB' -f $relative, ($bytes / 1MB)
  }

  if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Force }
  # bsdtar ships with Windows 10+ and is far quicker than Compress-Archive here.
  tar -a -c -f $Out -C $staging .
  if ($LASTEXITCODE -ne 0) { throw "tar failed with $LASTEXITCODE" }

  $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $Out).Hash.ToLower()
  $size = (Get-Item -LiteralPath $Out).Length
  ''
  'archive : {0}' -f $Out
  'raw     : {0:N1} MB' -f ($total / 1MB)
  'zip     : {0:N1} MB' -f ($size / 1MB)
  'sha256  : {0}' -f $hash
  ''
  'publish it (private repo keeps the SDK licence intact), then set:'
  '  HARMONY_WIN_TOOLCHAIN_URL    = <the asset url>'
  '  HARMONY_WIN_TOOLCHAIN_KEY    = {0}' -f (Get-Date -Format 'yyyyMMddHHmm')
  '  HARMONY_WIN_TOOLCHAIN_SHA256 = {0}' -f $hash
}
finally {
  Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
}
