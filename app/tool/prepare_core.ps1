$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root '../concord-ohos-dist/arm64-v8a'
$meta = Get-Content -LiteralPath "$dist/dist.json" -Raw | ConvertFrom-Json
$lib = "$dist/libconcord_ohos.so"
if ($meta.target -ne 'aarch64-unknown-linux-ohos' -or $meta.core.file -ne 'libconcord_ohos.so' -or (Get-FileHash $lib -Algorithm SHA256).Hash -ne $meta.core.sha256) { throw 'Concord target or digest mismatch' }
$dst = Join-Path $root 'ohos/entry/libs/arm64-v8a'
New-Item -ItemType Directory -Force $dst | Out-Null
Copy-Item -LiteralPath $lib -Destination "$dst/libconcord.so" -Force
Write-Output "Concord $($meta.version) arm64-v8a verified"
