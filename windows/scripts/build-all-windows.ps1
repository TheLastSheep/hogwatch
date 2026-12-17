param(
    [switch]$IncludeArm64EC,
    [switch]$IncludeArm32,
    [switch]$Wgpu,
    [switch]$SkipTests,
    [switch]$SkipDeny
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
Push-Location $Root

try {
    $Targets = @(
        "x86_64-pc-windows-msvc",
        "i686-pc-windows-msvc",
        "aarch64-pc-windows-msvc"
    )
    if ($IncludeArm64EC) {
        $Targets += "arm64ec-pc-windows-msvc"
    }

    foreach ($t in $Targets) {
        Write-Host "`n=== Ensuring Rust target: $t ===" -ForegroundColor Cyan
        rustup target add $t

        Write-Host "=== Clippy & Check: $t ===" -ForegroundColor Cyan
        $appFeatures = @()
        if ($Wgpu) { $appFeatures = @("--features", "wgpu-renderer") }

        cargo clippy --workspace --all-targets --target $t -- -D warnings
        if ($LASTEXITCODE -ne 0) { throw "clippy failed for $t" }

        if (-not $SkipTests -and ($t -eq "x86_64-pc-windows-msvc" -or $t -eq "i686-pc-windows-msvc" -or $env:PROCESSOR_ARCHITECTURE -eq "ARM64")) {
            Write-Host "=== Running workspace unit tests: $t ===" -ForegroundColor Cyan
            cargo test --workspace --target $t
            if ($LASTEXITCODE -ne 0) { throw "tests failed for $t" }
        }

        Write-Host "=== Building release binary: $t ===" -ForegroundColor Cyan
        cargo build --release -p hogwatch-app --target $t @appFeatures
        if ($LASTEXITCODE -ne 0) { throw "release build failed for $t" }

        $exe = Join-Path $Root "target\$t\release\hogwatch-app.exe"
        Write-Host "Built: $exe" -ForegroundColor Green
    }

    if ($IncludeArm32) {
        Write-Host "`n=== Building Win10 32-bit ARM (Tier-3 thumbv7a-pc-windows-msvc via nightly build-std) ===" -ForegroundColor Yellow
        $appFeatures = @("-p", "hogwatch-app")
        if ($Wgpu) { $appFeatures += @("--features", "wgpu-renderer") }
        cargo +nightly build --release @appFeatures --target thumbv7a-pc-windows-msvc -Z build-std=std,panic_abort
        if ($LASTEXITCODE -ne 0) { throw "ARM32 nightly build failed" }
    }

    if (-not $SkipDeny -and (Get-Command cargo-deny -ErrorAction SilentlyContinue)) {
        Write-Host "`n=== Verifying cargo-deny policy ===" -ForegroundColor Cyan
        cargo deny check licenses bans advisories
        if ($LASTEXITCODE -ne 0) { throw "cargo-deny check failed" }
    }
}
finally {
    Pop-Location
}
