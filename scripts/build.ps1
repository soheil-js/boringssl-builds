[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("win-x64", "win-x86", "win-arm64")]
    [string]$Rid,

    [string]$UpstreamSha = "HEAD",

    [string]$UpstreamVersion = "unknown"
)

$ErrorActionPreference = "Stop"

function Invoke-Checked {
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$FilePath,

        [Parameter(ValueFromRemainingArguments = $true)]
        [string[]]$Arguments = @()
    )

    & $FilePath @Arguments
    $exitCode = if ($null -ne $LASTEXITCODE) { [int]$LASTEXITCODE } else { 0 }
    if ($exitCode -ne 0) {
        $argText = if ($Arguments.Count -gt 0) { " " + ($Arguments -join " ") } else { "" }
        throw "Command failed with exit code ${exitCode}: $FilePath$argText"
    }
}

function Remove-DirectorySafe {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return
    }

    Get-ChildItem -LiteralPath $Path -Force -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
        try {
            if ($_.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
                $_.Attributes = $_.Attributes -bxor [System.IO.FileAttributes]::ReadOnly
            }
        } catch {
            # Ignore attribute errors on locked or special items
        }
    }

    Remove-Item -LiteralPath $Path -Recurse -Force
}

$RootDir = Split-Path -Parent $PSScriptRoot
$SourceDir = Join-Path $RootDir "boringssl"
$BuildDir = Join-Path $RootDir "build"
$OutputDir = Join-Path $RootDir "dist"

$requiredTools = @("git", "cmake", "ninja", "python", "go", "perl")
if ($Rid -eq "win-x64" -or $Rid -eq "win-x86") {
    $requiredTools += "nasm"
}

foreach ($tool in $requiredTools) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Required tool not found in PATH: $tool"
    }
}

Write-Host "========================================"
Write-Host " BoringSSL shared-library build"
Write-Host " RID: $Rid"
Write-Host " Upstream release: $UpstreamVersion"
Write-Host " Upstream revision: $UpstreamSha"
Write-Host "========================================"

if (-not (Test-Path -LiteralPath (Join-Path $SourceDir ".git"))) {
    Remove-DirectorySafe -Path $SourceDir
    Invoke-Checked git clone --filter=blob:none https://github.com/google/boringssl.git $SourceDir
}

Invoke-Checked git -C $SourceDir fetch origin --prune
if ($UpstreamSha -ne "HEAD") {
    Invoke-Checked git -C $SourceDir fetch origin $UpstreamSha
}
Invoke-Checked git -C $SourceDir checkout --detach $UpstreamSha

Remove-DirectorySafe -Path $BuildDir

$cmakeArgs = @(
    "-S", $SourceDir,
    "-B", $BuildDir,
    "-G", "Ninja",
    "-DCMAKE_BUILD_TYPE=Release",
    "-DBUILD_SHARED_LIBS=ON"
)

if ($Rid -eq "win-arm64") {
    # Passing only -DCMAKE_SYSTEM_PROCESSOR=ARM64 is not enough: the CMake on the
    # runner is an x64 (emulated) binary, so CMake still detects AMD64 and
    # BoringSSL then selects the x86_64 NASM sources, which fail to link into an
    # ARM64 DLL (LNK1112). A toolchain file that sets CMAKE_SYSTEM_NAME and
    # CMAKE_SYSTEM_PROCESSOR is the reliable way to force the target architecture.
    $toolchainFile = Join-Path $PSScriptRoot "toolchain-win-arm64.cmake"
    if (-not (Test-Path -LiteralPath $toolchainFile)) {
        throw "Toolchain file not found: $toolchainFile"
    }

    $cmakeArgs += "-DCMAKE_TOOLCHAIN_FILE=$toolchainFile"

    # The ARM64 Windows assembly in BoringSSL (*-win.S) is GNU-style and needs
    # clang-cl. If clang-cl is not available, fall back to the portable C
    # implementation with MSVC instead of failing the build.
    $clangCl = Get-Command "clang-cl" -ErrorAction SilentlyContinue
    if ($clangCl) {
        Write-Host "Using clang-cl for win-arm64: $($clangCl.Source)"
        $cmakeArgs += "-DCMAKE_C_COMPILER=clang-cl"
        $cmakeArgs += "-DCMAKE_CXX_COMPILER=clang-cl"
        $cmakeArgs += "-DCMAKE_ASM_COMPILER=clang-cl"
        $cmakeArgs += "-DCMAKE_C_COMPILER_TARGET=arm64-pc-windows-msvc"
        $cmakeArgs += "-DCMAKE_CXX_COMPILER_TARGET=arm64-pc-windows-msvc"
        $cmakeArgs += "-DCMAKE_ASM_COMPILER_TARGET=arm64-pc-windows-msvc"
    } else {
        Write-Warning "clang-cl not found; building win-arm64 with MSVC and OPENSSL_NO_ASM=1."
        $cmakeArgs += "-DOPENSSL_NO_ASM=1"
    }

    # Tests/benchmarks are not needed for the package, and their configure-time
    # try_run checks are unreliable when CMake is in cross-compiling mode.
    $cmakeArgs += "-DBUILD_TESTING=OFF"
}

Invoke-Checked cmake @cmakeArgs

Invoke-Checked cmake --build $BuildDir --config Release --parallel

Invoke-Checked python (Join-Path $PSScriptRoot "package.py") `
    --source $SourceDir `
    --build $BuildDir `
    --rid $Rid `
    --output $OutputDir `
    --upstream-sha $UpstreamSha `
    --upstream-version $UpstreamVersion

$zipPath = Join-Path $OutputDir "boringssl-$Rid.zip"
if (-not (Test-Path -LiteralPath $zipPath)) {
    throw "Expected output package was not created: $zipPath"
}

Write-Host "Build and packaging completed: $zipPath"