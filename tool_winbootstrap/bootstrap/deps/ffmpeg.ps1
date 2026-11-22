#Requires -Version 5.1
Set-StrictMode -Version Latest

# Project policy: always use the repo-local trimmed LGPL ffmpeg at assets\ffmpeg.exe.
# Build with tool/build_ffmpeg_lgpl_wsl.sh. Never download BtbN / third-party binaries.

function Test-FfmpegExecutable {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return $false
    }

    $sizeBytes = (Get-Item -LiteralPath $Path).Length
    if ($sizeBytes -le 0) {
        return $false
    }

    try {
        $null = & $Path -hide_banner -version 2>&1
        if ($LASTEXITCODE -ne 0) {
            return $false
        }
    } catch {
        return $false
    }

    return Test-FfmpegLgplCompliance -Path $Path
}

function Test-FfmpegLgplCompliance {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    try {
        $buildConf = & $Path -hide_banner -buildconf 2>&1 | Out-String
        if ($buildConf -match '--enable-gpl' -or $buildConf -match '--enable-nonfree') {
            Write-Warning 'FFmpeg buildconf contains GPL/nonfree flags.'
            return $false
        }

        $encoders = & $Path -hide_banner -encoders 2>&1 | Out-String
        if ($encoders -match '\blibx264\b' -or $encoders -match '\blibx265\b') {
            Write-Warning 'FFmpeg encoders include GPL-only libx264/libx265.'
            return $false
        }

        if ($encoders -notmatch '\bh264_mf\b' -and $encoders -notmatch '\blibopenh264\b') {
            Write-Warning 'FFmpeg lacks LGPL-safe H.264 encoders (h264_mf / libopenh264).'
            return $false
        }

        $muxers = & $Path -hide_banner -muxers 2>&1 | Out-String
        if ($muxers -notmatch '\bhls\b') {
            Write-Warning 'FFmpeg lacks HLS muxer.'
            return $false
        }
    } catch {
        return $false
    }

    return $true
}

function Ensure-FfmpegDependency {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Context
    )

    $repoRoot = $Context.RepoRoot
    $failures = [System.Collections.Generic.List[object]]::new()

    $ffmpegDest = Join-Path $repoRoot 'assets\ffmpeg.exe'
    $displayName = 'FFmpeg LGPL (local trimmed assets\ffmpeg.exe)'

    if (-not (Test-Path -LiteralPath $ffmpegDest)) {
        $failures.Add((New-BootstrapFailure `
            -Id 'ffmpeg' `
            -DisplayName $displayName `
            -ErrorMessage 'Missing assets\ffmpeg.exe.' `
            -ManualHint @"
请用本仓裁剪版，不要下载 BtbN：
  bash tool/build_ffmpeg_lgpl_wsl.sh
输出默认写入 assets\ffmpeg.exe。
"@))
        return @{
            Success = $false
            Failures = $failures.ToArray()
        }
    }

    if (-not (Test-FfmpegExecutable -Path $ffmpegDest)) {
        $failures.Add((New-BootstrapFailure `
            -Id 'ffmpeg' `
            -DisplayName $displayName `
            -ErrorMessage 'assets\ffmpeg.exe failed local LGPL / capability verification.' `
            -ManualHint @"
请替换为 tool/build_ffmpeg_lgpl_wsl.sh 编出的裁剪版（需含 libopenh264 或 h264_mf，以及 hls muxer；禁止 GPL/libx264）。
构建不会从网络下载 ffmpeg。
"@))
        return @{
            Success = $false
            Failures = $failures.ToArray()
        }
    }

    $existingSize = (Get-Item -LiteralPath $ffmpegDest).Length
    Write-Host "$displayName`: using local build ($([math]::Round($existingSize / 1MB, 1)) MB, LGPL verification OK)."
    return @{
        Success = $true
        Failures = @()
    }
}
