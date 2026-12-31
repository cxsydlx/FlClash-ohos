# Builds a musl/OHOS-compatible libsqlite3.so with the OpenHarmony NDK.
#
# The sqlite3 Dart package downloads GitHub "linux" binaries when Flutter OHOS reports its
# target as linux, which produces glibc-linked libraries that the HarmonyOS loader rejects.
# Compile the bundled amalgamation ourselves so the HAP carries OHOS libraries instead.
param(
    [ValidateSet('arm64-v8a', 'x86_64', 'all')]
    [string]$Abi = 'all',
    [string]$SourceDir = (Join-Path $PSScriptRoot '..\..\third_party\sqlite'),
    [string]$OutRoot = (Join-Path $PSScriptRoot '..\ohos\entry\libs')
)

$ErrorActionPreference = 'Stop'

function Find-NativeSdk {
    $candidates = @()
    if ($env:OHOS_SDK_NATIVE) { $candidates += $env:OHOS_SDK_NATIVE }
    if ($env:OHOS_NDK_HOME) { $candidates += (Join-Path $env:OHOS_NDK_HOME 'native') }
    if ($env:DEVECO_SDK_HOME) { $candidates += (Join-Path $env:DEVECO_SDK_HOME 'default\openharmony\native') }
    $candidates += 'C:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\native'
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath (Join-Path $candidate 'llvm\bin\clang.exe')) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    throw 'OpenHarmony native SDK not found. Set OHOS_SDK_NATIVE to <sdk>/native.'
}

$ndk = Find-NativeSdk
$source = (Resolve-Path -LiteralPath (Join-Path $SourceDir 'sqlite3.c')).Path
$include = (Resolve-Path -LiteralPath $SourceDir).Path

$defines = @(
    'SQLITE_ENABLE_DBSTAT_VTAB',
    'SQLITE_ENABLE_FTS5',
    'SQLITE_ENABLE_RTREE',
    'SQLITE_ENABLE_MATH_FUNCTIONS',
    'SQLITE_ENABLE_COLUMN_METADATA',
    'SQLITE_ENABLE_SESSION',
    'SQLITE_ENABLE_PREUPDATE_HOOK',
    'SQLITE_DQS=0',
    'SQLITE_DEFAULT_MEMSTATUS=0',
    'SQLITE_TEMP_STORE=2',
    'SQLITE_MAX_EXPR_DEPTH=0',
    'SQLITE_STRICT_SUBTYPE=1',
    'SQLITE_OMIT_AUTHORIZATION',
    'SQLITE_OMIT_DEPRECATED',
    'SQLITE_OMIT_PROGRESS_CALLBACK',
    'SQLITE_OMIT_SHARED_CACHE',
    'SQLITE_OMIT_TCL_VARIABLE',
    'SQLITE_USE_ALLOCA',
    'SQLITE_UNTESTABLE',
    'SQLITE_THREADSAFE=1',
    'SQLITE_HAVE_ISNAN',
    'SQLITE_HAVE_LOCALTIME_R',
    'SQLITE_HAVE_STRCHRNUL'
)

$abis = if ($Abi -eq 'all') { @('arm64-v8a', 'x86_64') } else { @($Abi) }
$triples = @{
    'arm64-v8a' = 'aarch64-linux-ohos'
    'x86_64'    = 'x86_64-linux-ohos'
}

foreach ($item in $abis) {
    $target = $triples[$item]
    $outDir = Join-Path $OutRoot $item
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    $output = Join-Path $outDir 'libsqlite3.so'
    $clangArgs = @(
        "--target=$target",
        "--sysroot=$($ndk)\sysroot",
        '-D__MUSL__',
        '-fPIC',
        '-shared',
        '-O2',
        '-Wl,-soname,libsqlite3.so',
        "-I$include",
        $source,
        '-o', $output,
        '-lm',
        '-ldl'
    ) + ($defines | ForEach-Object { "-D$_" })

    Write-Host "Building libsqlite3.so for $item ($target)..."
    & (Join-Path $ndk 'llvm\bin\clang.exe') @clangArgs
    if ($LASTEXITCODE -ne 0) {
        throw "sqlite3 build failed for $item (exit $LASTEXITCODE)"
    }
    $size = (Get-Item -LiteralPath $output).Length
    Write-Host "  -> $output ($size bytes)"
}