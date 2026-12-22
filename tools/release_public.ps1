# 海狸猫文件 · Windows 公开仓自动发版
# 适用：编译、安装、实机测试都已通过之后。
# 不做：编译、安装、实机测试、创建 GitHub Release。
# 本脚本保存在私有仓；同步公开仓前会从公开树剥离，不进入公开仓。
#
# 用法（在仓库根目录或任意目录）：
#   powershell -File tools/release_public.ps1
#   powershell -File tools/release_public.ps1 -Yes
#   powershell -File tools/release_public.ps1 -DryRun
#   powershell -File tools/release_public.ps1 -Version 2.1.0 -Yes
#   powershell -File tools/release_public.ps1 -Bump minor -Yes

[CmdletBinding()]
param(
    [string]$Version,
    [ValidateSet('patch', 'minor', 'major')]
    [string]$Bump = 'patch',
    [switch]$Yes,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$script:StepIndex = 0
$script:StepTotal = 23
$script:CurrentStep = '尚未开始'
$script:Failed = $false
$script:RepoRoot = $null
$script:StartedOnPublicMain = $false
$script:ResumePublic = $false

function Write-Step {
    param([string]$Message)
    $script:StepIndex++
    $script:CurrentStep = $Message
    Write-Host ""
    Write-Host ("[步骤 {0}/{1}] {2}" -f $script:StepIndex, $script:StepTotal, $Message) -ForegroundColor Cyan
}

function Write-Ok {
    param([string]$Message)
    Write-Host ("[成功] 步骤 {0}/{1}：{2}" -f $script:StepIndex, $script:StepTotal, $Message) -ForegroundColor Green
}

function Write-Info {
    param([string]$Message)
    Write-Host ("        {0}" -f $Message) -ForegroundColor DarkGray
}

function Write-Fail {
    param([string]$Message)
    $script:Failed = $true
    Write-Host ("[失败] 步骤 {0}/{1}：{2}" -f $script:StepIndex, $script:StepTotal, $Message) -ForegroundColor Red
}

function Stop-Release {
    param([string]$Message)
    Write-Fail $Message
    throw $Message
}

function Invoke-GitNative {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$GitArgs,
        [switch]$Capture
    )
    # Windows PowerShell 5.1 会把 git 的 stderr 当成终止错误。
    # 这里先接住输出和退出码，再由调用方决定是否停止。
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $stderrPath = [System.IO.Path]::GetTempFileName()
    try {
        $allArgs = @('-c', 'core.quotePath=false') + $GitArgs
        if ($Capture) {
            $stdout = & git @allArgs 2>$stderrPath
        }
        else {
            & git @allArgs
            $stdout = @()
        }
        $code = $LASTEXITCODE
        $stderr = ''
        if ($Capture -and (Test-Path -LiteralPath $stderrPath)) {
            $rawErr = [System.IO.File]::ReadAllText($stderrPath)
            $gitLines = @($rawErr -split '\r?\n' | Where-Object {
                    $_ -match '(fatal|error|warning):' -and $_ -notmatch 'CategoryInfo|FullyQualifiedErrorId'
                } | ForEach-Object {
                    if ($_ -match '((?:fatal|error|warning):.*)$') { $Matches[1] } else { $_ }
                })
            if ($gitLines.Count -gt 0) {
                $stderr = ($gitLines -join "`n")
            }
            else {
                $stderr = $rawErr
            }
        }
        $lines = @()
        foreach ($item in @($stdout)) {
            if ($null -ne $item) { $lines += "$item" }
        }
        return [pscustomobject]@{
            Code   = $code
            Output = $lines
            Error  = $stderr.Trim()
        }
    }
    finally {
        $ErrorActionPreference = $prev
        if (Test-Path -LiteralPath $stderrPath) {
            Remove-Item -LiteralPath $stderrPath -Force
        }
    }
}

function Invoke-Git {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$GitArgs,
        [switch]$AllowFail
    )
    Write-Info ("git {0}" -f ($GitArgs -join ' '))
    $result = Invoke-GitNative -GitArgs $GitArgs
    if (-not $AllowFail -and $result.Code -ne 0) {
        $detail = if ($result.Error) { $result.Error } else { "退出码 $($result.Code)" }
        Stop-Release ("git {0} 失败：{1}" -f ($GitArgs -join ' '), $detail)
    }
    return $result.Code
}

function Get-GitOutput {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$GitArgs,
        [switch]$AllowFail
    )
    $result = Invoke-GitNative -GitArgs $GitArgs -Capture
    if (-not $AllowFail -and $result.Code -ne 0) {
        $detail = if ($result.Error) { $result.Error } else { ($result.Output | Out-String).Trim() }
        Stop-Release ("git {0} 失败：{1}" -f ($GitArgs -join ' '), $detail)
    }
    return @($result.Output)
}

function Write-Utf8NoBom {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )
    $encoding = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($Path, $Content, $encoding)
}

function Write-TextFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $encoding = New-Object System.Text.UTF8Encoding $hasBom
    [System.IO.File]::WriteAllText($Path, $Content, $encoding)
}

function Read-TextFile {
    param([Parameter(Mandatory = $true)][string]$Path)
    return [System.IO.File]::ReadAllText($Path)
}

function Get-PubspecVersion {
    $text = Read-TextFile (Join-Path $script:RepoRoot 'pubspec.yaml')
    $match = [regex]::Match($text, '(?m)^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\s*$')
    if (-not $match.Success) {
        Stop-Release 'pubspec.yaml 里没有找到 version: x.y.z+n'
    }
    return [pscustomobject]@{
        Name  = '{0}.{1}.{2}' -f $match.Groups[1].Value, $match.Groups[2].Value, $match.Groups[3].Value
        Major = [int]$match.Groups[1].Value
        Minor = [int]$match.Groups[2].Value
        Patch = [int]$match.Groups[3].Value
        Build = [int]$match.Groups[4].Value
        Raw   = $match.Value.Trim()
    }
}

function Get-LatestReleaseTag {
    $tags = @(Get-GitOutput @('tag', '--list', 'v*', '--sort=-v:refname'))
    foreach ($tag in $tags) {
        if ($tag -match '^v(\d+)\.(\d+)\.(\d+)$') {
            return $tag
        }
    }
    return $null
}

function Compare-VersionName {
    param([string]$Left, [string]$Right)
    $l = $Left.Split('.') | ForEach-Object { [int]$_ }
    $r = $Right.Split('.') | ForEach-Object { [int]$_ }
    for ($i = 0; $i -lt 3; $i++) {
        if ($l[$i] -gt $r[$i]) { return 1 }
        if ($l[$i] -lt $r[$i]) { return -1 }
    }
    return 0
}

function Get-NextVersionName {
    param(
        [Parameter(Mandatory = $true)]$Current,
        [Parameter(Mandatory = $true)][string]$BumpKind
    )
    switch ($BumpKind) {
        'major' { return '{0}.0.0' -f ($Current.Major + 1) }
        'minor' { return '{0}.{1}.0' -f $Current.Major, ($Current.Minor + 1) }
        default { return '{0}.{1}.{2}' -f $Current.Major, $Current.Minor, ($Current.Patch + 1) }
    }
}

function Test-TrackedPath {
    param([Parameter(Mandatory = $true)][string]$Path)
    $listed = @(Get-GitOutput @('ls-files', '--', $Path))
    return @($listed | Where-Object { $_ }).Count -gt 0
}

function Assert-Equal {
    param(
        [Parameter(Mandatory = $true)][string]$Actual,
        [Parameter(Mandatory = $true)][string]$Expected,
        [Parameter(Mandatory = $true)][string]$Message
    )
    if ($Actual -ne $Expected) {
        Stop-Release ("{0}。实际是「{1}」，预期是「{2}」" -f $Message, $Actual, $Expected)
    }
}

function Assert-Branch {
    param([Parameter(Mandatory = $true)][string]$Expected)
    $actual = (Get-GitOutput @('branch', '--show-current') | Select-Object -First 1)
    Assert-Equal -Actual "$actual" -Expected $Expected -Message '当前分支不符合预期'
}

function Assert-HeadSubject {
    param([Parameter(Mandatory = $true)][string]$Expected)
    $actual = (Get-GitOutput @('log', '-1', '--format=%s') | Select-Object -First 1)
    Assert-Equal -Actual "$actual" -Expected $Expected -Message '最新提交说明不符合预期'
}

function Get-RemoteRef {
    param(
        [Parameter(Mandatory = $true)][string]$Remote,
        [Parameter(Mandatory = $true)][string]$Ref
    )
    $lines = @(Get-GitOutput @('ls-remote', $Remote, $Ref) | Where-Object { $_ })
    if ($lines.Count -eq 0) {
        Stop-Release ("远程 {0} 没有读到 {1}" -f $Remote, $Ref)
    }
    return (($lines[0] -split '\s+')[0])
}

function Get-RemotePeeledTagCommit {
    param(
        [Parameter(Mandatory = $true)][string]$Remote,
        [Parameter(Mandatory = $true)][string]$Tag
    )
    $peeled = @(Get-GitOutput @('ls-remote', $Remote, ("refs/tags/{0}^{{}}" -f $Tag)) | Where-Object { $_ })
    if ($peeled.Count -gt 0) {
        return (($peeled[0] -split '\s+')[0])
    }
    return Get-RemoteRef -Remote $Remote -Ref ("refs/tags/{0}" -f $Tag)
}

function Assert-RemoteMatchesHead {
    param(
        [Parameter(Mandatory = $true)][string]$Remote,
        [Parameter(Mandatory = $true)][string]$Ref
    )
    $head = (Get-GitOutput @('rev-parse', 'HEAD') | Select-Object -First 1)
    $remote = Get-RemoteRef -Remote $Remote -Ref $Ref
    if ($Ref -like 'refs/tags/*') {
        $local = (Get-GitOutput @('rev-parse', $Ref) | Select-Object -First 1)
        if ($remote -ne $local) {
            Stop-Release ("远程 {0} 的 {1} 与本地不一致" -f $Remote, $Ref)
        }
        return
    }
    if ($remote -ne $head) {
        Stop-Release ("远程 {0} 的 {1} 没有指向当前 HEAD" -f $Remote, $Ref)
    }
}

function Show-StopState {
    Write-Host ""
    Write-Host "[停下] 脚本已立即停止，后续步骤没有执行。请你亲自检查并处理。" -ForegroundColor Yellow
    Write-Host ("当前步骤：{0}" -f $script:CurrentStep)
    if ($script:RepoRoot -and (Test-Path (Join-Path $script:RepoRoot '.git'))) {
        Set-Location $script:RepoRoot
        $branchResult = Invoke-GitNative -GitArgs @('branch', '--show-current') -Capture
        Write-Host ("当前分支：{0}" -f (($branchResult.Output | Select-Object -First 1)))
        Write-Host "当前 git status："
        $statusResult = Invoke-GitNative -GitArgs @('status', '--short', '--branch') -Capture
        $statusResult.Output | ForEach-Object { Write-Host $_ }
    }
}

function Get-PorcelainStatus {
    return @(Get-GitOutput @('status', '--porcelain=v1', '-uall'))
}

function Test-ReleaseCommitSubject {
    param([string]$Subject)
    if ([string]::IsNullOrWhiteSpace($Subject)) { return $false }
    return $Subject -match '^(release[:\s-]+v?\d+\.\d+\.\d+|Release\s+v\d+\.\d+\.\d+)$'
}

function Get-HeadReleaseBlockReason {
    $subject = (Get-GitOutput @('log', '-1', '--format=%s') | Select-Object -First 1)
    $head = (Get-GitOutput @('rev-parse', 'HEAD') | Select-Object -First 1)
    Write-Info ("当前最新提交：{0} {1}" -f $head.Substring(0, 7), $subject)

    if (Test-ReleaseCommitSubject -Subject $subject) {
        return ("最新提交已经是发版提交「{0}」。这说明刚刚发过版，不能再发一次。请先提交新的功能改动。" -f $subject)
    }

    $current = Get-PubspecVersion
    $currentTag = 'v{0}' -f $current.Name
    $tagCheck = (Invoke-GitNative -GitArgs @('show-ref', '--verify', '--quiet', ("refs/tags/{0}" -f $currentTag))).Code
    if ($tagCheck -eq 0) {
        $tagCommit = (Get-GitOutput @('rev-parse', ("{0}^{{commit}}" -f $currentTag)) | Select-Object -First 1)
        if ($tagCommit -eq $head) {
            return ("当前版本 {0} 的 tag 已经打在最新提交上。这说明这一版已经发过，不能重复发版。" -f $current.Name)
        }
    }
    elseif ($tagCheck -ne 1) {
        Stop-Release ("检查本地 tag {0} 时结果异常，退出码 {1}" -f $currentTag, $tagCheck)
    }
    return $null
}

function Get-PrivateJunkPaths {
    $patterns = @(
        'packaging/windows/output',
        'installer'
    )
    $found = New-Object System.Collections.Generic.List[string]
    foreach ($path in $patterns) {
        $tracked = @(Get-GitOutput @('ls-files', '--', $path))
        foreach ($item in $tracked) {
            if ($item) { [void]$found.Add($item) }
        }
    }
    $rootImages = @(Get-GitOutput @('ls-files'))
    foreach ($item in $rootImages) {
        if ($item -match '^\d{13}\.(jpe?g)$') {
            if (-not $found.Contains($item)) { [void]$found.Add($item) }
        }
    }
    return @($found)
}

function Get-SuspiciousPublicPaths {
    param([string[]]$Paths)
    $regex = '\.jks$|\.keystore$|\.p12$|\.pem$|assets/tip|wechat_reward|公开仓发版|release_public\.ps1|(^|/)docs/|\.cursor/|^\d{13}\.(jpe?g)$|\.exe$|\.msix$'
    return @($Paths | Where-Object {
            $_ -match $regex -and
            $_ -ne 'assets/ffmpeg.exe' -and
            $_ -notmatch '(^|/)ffmpeg\.exe$'
        })
}

function Assert-RequiredPublicFiles {
    foreach ($name in @(
            'LICENSE',
            'NOTICE',
            'THIRD_PARTY.md',
            'README.md',
            'pubspec.yaml',
            'assets/ffmpeg.exe',
            'third_party/media_kit_video/pubspec.yaml',
            'licenses/LGPL-2.1.txt'
        )) {
        if (-not (Test-Path (Join-Path $script:RepoRoot $name))) {
            Stop-Release ("缺少公开发版必需文件：{0}" -f $name)
        }
    }
}

try {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    Set-Location $script:RepoRoot

    Write-Host "海狸猫文件 Windows 公开仓发版" -ForegroundColor White
    Write-Host "仓库：$script:RepoRoot"
    Write-Host "本脚本不编译、不安装、不实机测试，也不创建 GitHub Release。"
    if ($DryRun) {
        Write-Host "当前是预演模式：只检查和打印计划，不改文件、不提交、不推送。" -ForegroundColor Yellow
    }

    Write-Step '确认当前目录、分支和远程仓库'
    if (-not (Test-Path (Join-Path $script:RepoRoot '.git'))) {
        Stop-Release '当前目录不是 Git 仓库'
    }
    $branch = (Get-GitOutput @('branch', '--show-current') | Select-Object -First 1)
    if ($branch -ne 'main') {
        Stop-Release ("请先回到私有 main 再发版，当前分支是 {0}" -f $branch)
    }
    $remotes = @(Get-GitOutput @('remote'))
    if ($remotes -notcontains 'origin' -or $remotes -notcontains 'public') {
        Stop-Release '缺少 origin 或 public 远程'
    }
    if (-not (Test-Path (Join-Path $script:RepoRoot 'tools/release_public.ps1'))) {
        Stop-Release '私有仓缺少 tools/release_public.ps1'
    }
    Write-Ok '已在私有 main，origin 与 public 远程都在'

    Write-Step '拉取私有仓和公开仓的最新引用'
    if ($DryRun) {
        Write-Info '预演模式跳过 git fetch，使用本地已有引用'
    }
    else {
        Invoke-Git @('fetch', 'origin', '--tags') | Out-Null
        Invoke-Git @('fetch', 'public', '--tags') | Out-Null
    }
    Write-Ok '远程引用已更新'

    Write-Step '检查私有仓发版前是否干净'
    $dirty = @(Get-PorcelainStatus)
    if ($dirty.Count -gt 0) {
        $changed = @($dirty | Where-Object { $_ -notmatch '^\?\?' })
        $untracked = @($dirty | Where-Object { $_ -match '^\?\?' })
        if ($changed.Count -gt 0) {
            Write-Info '未提交的代码修改：'
            $changed | ForEach-Object { Write-Info $_ }
        }
        if ($untracked.Count -gt 0) {
            Write-Info '未跟踪文件：'
            $untracked | ForEach-Object { Write-Info $_ }
        }
        Stop-Release '私有仓还有未提交的修改，不能发版。请先提交或清理这些改动。'
    }
    $trackedSecrets = @(Get-GitOutput @('ls-files')) | Where-Object { $_ -match '\.(jks|keystore|p12|pem)$' }
    if ($trackedSecrets.Count -gt 0) {
        $trackedSecrets | ForEach-Object { Write-Info $_ }
        Stop-Release '仓库里跟踪了证书或密钥文件'
    }
    if (-not (Test-Path (Join-Path $script:RepoRoot 'assets/tip/wechat_reward_qr.jpg'))) {
        Stop-Release '私有仓缺少 assets/tip/wechat_reward_qr.jpg，停止发版以免赞赏资源丢失'
    }
    if (-not (Test-Path (Join-Path $script:RepoRoot 'docs'))) {
        Stop-Release '私有仓缺少 docs/，停止发版以免内部文档丢失'
    }
    Assert-RequiredPublicFiles
    Write-Ok '私有仓工作区干净，密钥未入库，赞赏资源、docs 和许可证文件都在'

    Write-Step '检查最新提交是否刚刚发过版'
    $current = Get-PubspecVersion
    $resumeTag = 'v{0}' -f $current.Name
    $localResumeTag = @(Get-GitOutput @('tag', '--list', $resumeTag) | Where-Object { $_ })
    $publicResumeResult = Invoke-GitNative -GitArgs @('ls-remote', 'public', ("refs/tags/{0}" -f $resumeTag)) -Capture
    if ($publicResumeResult.Code -ne 0) {
        $detail = if ($publicResumeResult.Error) { $publicResumeResult.Error } else { "退出码 $($publicResumeResult.Code)" }
        Stop-Release ("读取公开仓 tag {0} 失败：{1}" -f $resumeTag, $detail)
    }
    $publicResumeTag = @($publicResumeResult.Output | Where-Object { $_ })
    if ($localResumeTag.Count -gt 0 -and $publicResumeTag.Count -eq 0) {
        $resumeCommit = (Get-GitOutput @('rev-parse', ("{0}^{{commit}}" -f $resumeTag)) | Select-Object -First 1)
        $resumeSubject = (Get-GitOutput @('log', '-1', '--format=%s', $resumeCommit) | Select-Object -First 1)
        if (-not (Test-ReleaseCommitSubject -Subject $resumeSubject)) {
            Stop-Release ("本地 tag {0} 没有指向发版提交，不能续跑公开同步" -f $resumeTag)
        }
        $originResumeTag = Get-RemotePeeledTagCommit -Remote 'origin' -Tag $resumeTag
        if ($originResumeTag -ne $resumeCommit) {
            Stop-Release ("私有远程 tag {0} 与本地不一致，不能续跑公开同步" -f $resumeTag)
        }
        $script:ResumePublic = $true
        Write-Info ("私有仓 {0} 已经发布，公开仓还没有这个 tag。" -f $resumeTag)
        Write-Info '这次只续跑公开同步，不再改版本号，也不再打私有 tag。'
        Write-Ok ("可以续跑 {0} 的公开同步" -f $resumeTag)
    }
    else {
        $releaseBlock = Get-HeadReleaseBlockReason
        if ($releaseBlock) {
            Stop-Release $releaseBlock
        }
        Write-Ok '最新提交不是发版提交，可以继续'
    }

    Write-Step '按当前版本和已有 tag 计算下一版号'
    $current = Get-PubspecVersion
    $latestTag = Get-LatestReleaseTag
    Write-Info ("当前 pubspec：{0}" -f $current.Raw)
    if ($latestTag) {
        Write-Info ("当前最新 tag：{0}" -f $latestTag)
    }
    else {
        Write-Info '还没有 vX.Y.Z tag'
    }

    if ($script:ResumePublic) {
        $nextName = $current.Name
        $nextBuild = $current.Build
        Write-Info '续跑公开同步，沿用已经发布的私有版本号'
    }
    elseif ($Version) {
        if ($Version -notmatch '^\d+\.\d+\.\d+$') {
            Stop-Release 'Version 必须是 x.y.z，例如 2.0.4'
        }
        $nextName = $Version
        $nextBuild = $current.Build + 1
        if ($current.Name -eq $Version) {
            $nextBuild = $current.Build
        }
    }
    elseif ($latestTag -and ((Compare-VersionName $current.Name ($latestTag.Substring(1))) -gt 0)) {
        $nextName = $current.Name
        $nextBuild = $current.Build
        Write-Info 'pubspec 版本已经高于最新 tag，沿用当前版本号'
    }
    else {
        $nextName = Get-NextVersionName -Current $current -BumpKind $Bump
        $nextBuild = $current.Build + 1
    }

    $nextTag = "v$nextName"
    if (-not $script:ResumePublic) {
        if ($latestTag -and ((Compare-VersionName $nextName ($latestTag.Substring(1))) -le 0) -and $current.Name -ne $nextName) {
            Stop-Release ("目标版本 {0} 必须高于最新 tag {1}" -f $nextName, $latestTag)
        }
        $existingTag = @(Get-GitOutput @('tag', '--list', $nextTag) | Where-Object { $_ })
        if ($existingTag.Count -gt 0) {
            Stop-Release ("本地已存在 tag {0}" -f $nextTag)
        }
        $publicExistingResult = Invoke-GitNative -GitArgs @('ls-remote', 'public', ("refs/tags/{0}" -f $nextTag)) -Capture
        if ($publicExistingResult.Code -ne 0) {
            $detail = if ($publicExistingResult.Error) { $publicExistingResult.Error } else { "退出码 $($publicExistingResult.Code)" }
            Stop-Release ("读取公开仓 tag {0} 失败：{1}" -f $nextTag, $detail)
        }
        $publicExistingTag = @($publicExistingResult.Output | Where-Object { $_ })
        if ($publicExistingTag.Count -gt 0) {
            Stop-Release ("公开仓已存在 tag {0}" -f $nextTag)
        }
    }
    Write-Info ("计划版本：{0}+{1}" -f $nextName, $nextBuild)
    Write-Info ("计划 tag：{0}" -f $nextTag)
    Write-Ok ("下一版确定为 {0}+{1}" -f $nextName, $nextBuild)

    if (-not $Yes -and -not $DryRun) {
        Write-Host ""
        if ($script:ResumePublic) {
            Write-Host ("将续跑 {0} 的公开同步：剥离私人文件、推送公开仓，然后切回 main。" -f $nextTag) -ForegroundColor Yellow
        }
        else {
            Write-Host ("将发布 {0}：改版本号、提交私有仓、打 tag、剥离私人文件、推送公开仓，然后切回 main。" -f $nextTag) -ForegroundColor Yellow
        }
        $answer = Read-Host '确认继续请输入 YES'
        if ($answer -ne 'YES') {
            Stop-Release '已取消发版'
        }
    }

    if ($DryRun) {
        Write-Host ""
        if ($script:ResumePublic) {
            Write-Host "[预演完成] 检查通过。正式执行时将续跑 $nextTag 的公开同步。" -ForegroundColor Green
        }
        else {
            Write-Host "[预演完成] 检查通过。正式执行时将发布 $nextTag。" -ForegroundColor Green
        }
        Write-Host "正式命令示例：powershell -File tools/release_public.ps1 -Yes"
        exit 0
    }

    $pubspecPath = Join-Path $script:RepoRoot 'pubspec.yaml'
    Write-Step '按次序修改版本号'
    if ($script:ResumePublic) {
        Write-Info '续跑公开同步，跳过版本号修改'
        Write-Ok ("版本号保持为 {0}+{1}" -f $nextName, $nextBuild)
    }
    else {
        $pubspecText = Read-TextFile $pubspecPath
        $newPubspec = [regex]::Replace($pubspecText, '(?m)^version:\s*\d+\.\d+\.\d+\+\d+\s*$', ("version: {0}+{1}" -f $nextName, $nextBuild), 1)
        if ($newPubspec -eq $pubspecText -and ($current.Name -ne $nextName -or $current.Build -ne $nextBuild)) {
            Stop-Release 'pubspec.yaml 版本号没有改成功'
        }
        if ($newPubspec -ne $pubspecText) {
            Write-TextFile -Path $pubspecPath -Content $newPubspec
        }
        else {
            Write-Info ("pubspec.yaml 已经是 {0}+{1}，无需改文件" -f $nextName, $nextBuild)
        }
        $after = Get-PubspecVersion
        if ($after.Name -ne $nextName -or $after.Build -ne $nextBuild) {
            Stop-Release '写入后的 pubspec 版本与计划不一致'
        }
        Write-Ok ("版本号已确认为 {0}+{1}" -f $nextName, $nextBuild)
    }

    Write-Step '清理私有仓里已跟踪的无关构建文件和误加截图'
    if ($script:ResumePublic) {
        Write-Info '续跑公开同步，跳过私有仓清理'
        Write-Ok '私有仓保持已发布状态'
    }
    else {
        $junk = @(Get-PrivateJunkPaths)
        if ($junk.Count -eq 0) {
            Write-Info '没有需要从私有仓拿掉的无关文件'
        }
        else {
            $junk | ForEach-Object { Write-Info ("移除 {0}" -f $_) }
            Invoke-Git (@('rm', '-f', '--') + $junk) | Out-Null
            $leftJunkNow = @(Get-PrivateJunkPaths)
            if ($leftJunkNow.Count -gt 0) {
                $leftJunkNow | ForEach-Object { Write-Info $_ }
                Stop-Release '清理后私有仓仍跟踪着无关文件'
            }
        }
        Write-Ok '私有仓无关文件已处理，赞赏资源和 docs 仍保留'
    }

    Write-Step '提交私有仓发版改动'
    if ($script:ResumePublic) {
        Write-Info '续跑公开同步，跳过私有仓发版提交'
        Write-Ok '私有仓发版提交已经存在'
    }
    else {
        Invoke-Git @('add', '--', 'pubspec.yaml') | Out-Null
        $staged = @(Get-GitOutput @('diff', '--cached', '--name-only') | Where-Object { $_ })
        if ($staged.Count -eq 0) {
            Write-Info '功能改动已经在此前提交里，版本号也已是本版计划值。'
            Write-Info '这里只补一个发版标记提交，不会把已提交功能再提交一遍。'
            Invoke-Git @('commit', '--allow-empty', '-m', ("release: {0}" -f $nextTag)) | Out-Null
        }
        else {
            $staged | ForEach-Object { Write-Info $_ }
            Invoke-Git @('commit', '-m', ("release: {0}" -f $nextTag)) | Out-Null
        }
        Assert-HeadSubject -Expected ("release: {0}" -f $nextTag)
        Write-Ok '私有仓发版提交完成'
    }

    Write-Step '再次检查私有仓是否纯净'
    if ($script:ResumePublic) {
        Write-Info '续跑公开同步，跳过提交后复查'
        Write-Ok '私有仓此前已经检查过'
    }
    else {
        $dirtyAfterCommit = @(Get-PorcelainStatus)
        if ($dirtyAfterCommit.Count -gt 0) {
            $dirtyAfterCommit | ForEach-Object { Write-Info $_ }
            Stop-Release '提交后私有仓仍不干净'
        }
        $leftJunk = @(Get-PrivateJunkPaths)
        if ($leftJunk.Count -gt 0) {
            $leftJunk | ForEach-Object { Write-Info $_ }
            Stop-Release '私有仓仍跟踪着无关文件'
        }
        if (-not (Test-Path (Join-Path $script:RepoRoot 'assets/tip/wechat_reward_qr.jpg'))) {
            Stop-Release '提交后赞赏图丢失'
        }
        if (-not (Test-Path (Join-Path $script:RepoRoot 'docs'))) {
            Stop-Release '提交后 docs/ 丢失'
        }
        Write-Ok '私有仓提交后工作区干净'
    }

    Write-Step '推送私有仓 main'
    if ($script:ResumePublic) {
        Write-Info '续跑公开同步，不再重复推送已经发布的私有 main'
        Write-Ok '私有仓 main 保持原样'
    }
    else {
        Invoke-Git @('push', 'origin', 'main') | Out-Null
        Assert-RemoteMatchesHead -Remote 'origin' -Ref 'refs/heads/main'
        Write-Ok '已推送 origin main'
    }

    Write-Step '给本版打 annotated tag'
    if ($script:ResumePublic) {
        Write-Info ("续跑公开同步，沿用已有 tag {0}" -f $nextTag)
        Write-Ok ("本地已有 tag {0}" -f $nextTag)
    }
    else {
        Invoke-Git @('tag', '-a', $nextTag, '-m', $nextTag) | Out-Null
        $tagged = @(Get-GitOutput @('tag', '--list', $nextTag) | Where-Object { $_ })
        if ($tagged.Count -eq 0) {
            Stop-Release ("本地没有生成 tag {0}" -f $nextTag)
        }
        $tagCommit = (Get-GitOutput @('rev-parse', ("{0}^{{commit}}" -f $nextTag)) | Select-Object -First 1)
        $headCommit = (Get-GitOutput @('rev-parse', 'HEAD') | Select-Object -First 1)
        Assert-Equal -Actual "$tagCommit" -Expected "$headCommit" -Message ("tag {0} 没有指向当前提交" -f $nextTag)
        Write-Ok ("已创建 tag {0}" -f $nextTag)
    }

    Write-Step '把 tag 推到私有远程'
    if ($script:ResumePublic) {
        Write-Info '续跑公开同步，私有 tag 已经在 origin 上'
        Write-Ok ("origin 已有 {0}" -f $nextTag)
    }
    else {
        Invoke-Git @('push', 'origin', $nextTag) | Out-Null
        Assert-RemoteMatchesHead -Remote 'origin' -Ref ("refs/tags/{0}" -f $nextTag)
        Write-Ok ("已推送 origin {0}" -f $nextTag)
    }

    Write-Step '切换到公开仓临时分支 public-main'
    $script:StartedOnPublicMain = $true
    Invoke-Git @('checkout', '-B', 'public-main', 'public/main') | Out-Null
    Assert-Branch -Expected 'public-main'
    Write-Ok '已基于 public/main 建好临时分支 public-main'

    Write-Step '清空临时分支上的旧公开文件'
    Invoke-Git @('rm', '-rf', '.') | Out-Null
    $leftTracked = @(Get-GitOutput @('ls-files') | Where-Object { $_ })
    if ($leftTracked.Count -gt 0) {
        $leftTracked | Select-Object -First 20 | ForEach-Object { Write-Info $_ }
        Stop-Release '清空后临时分支仍有已跟踪文件'
    }
    Write-Ok '临时分支旧文件已清空'

    Write-Step '把私有 tag 的源码树填进临时分支'
    Invoke-Git @('checkout', $nextTag, '--', '.') | Out-Null
    Assert-Branch -Expected 'public-main'
    $restored = Get-PubspecVersion
    Assert-Equal -Actual $restored.Name -Expected $nextName -Message '取出的源码版本与计划版本不一致'
    if (-not (Test-Path (Join-Path $script:RepoRoot 'assets/tip/wechat_reward_qr.jpg'))) {
        Stop-Release '从 tag 取出源码后没有看到赞赏图，公开剥离前的源码树不符合预期'
    }
    if (-not (Test-Path (Join-Path $script:RepoRoot 'docs'))) {
        Stop-Release '从 tag 取出源码后没有看到 docs/，公开剥离前的源码树不符合预期'
    }
    Write-Ok ("已从 {0} 取出本版文件" -f $nextTag)

    Write-Step '剥离赞赏资源、docs 和私人文件'
    if (Test-Path (Join-Path $script:RepoRoot 'assets/tip')) {
        Invoke-Git @('rm', '-rf', '--cached', '--ignore-unmatch', 'assets/tip') | Out-Null
        Remove-Item -Recurse -Force (Join-Path $script:RepoRoot 'assets/tip')
        if (Test-Path (Join-Path $script:RepoRoot 'assets/tip')) {
            Stop-Release '删除 assets/tip 后目录仍在'
        }
    }
    $stub = @"
import 'package:flutter/material.dart';

/// 公开仓空实现：不展示赞赏入口。
const bool kEnableSettingsExtraEntry = false;

class SettingsExtraEntry extends StatelessWidget {
  const SettingsExtraEntry({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class SettingsExtraDetail extends StatelessWidget {
  const SettingsExtraDetail({super.key});

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Color(0xFFFCFBF9),
      child: SizedBox.expand(),
    );
  }
}
"@
    $extraPath = Join-Path $script:RepoRoot 'lib/features/settings/presentation/widgets/settings_extra_entry.dart'
    Write-Utf8NoBom -Path $extraPath -Content ($stub.TrimEnd() + "`n")
    Invoke-Git @('add', '--', 'lib/features/settings/presentation/widgets/settings_extra_entry.dart') | Out-Null

    $pub = Read-TextFile $pubspecPath
    $pub2 = [regex]::Replace($pub, '(?m)^\s*-\s*assets/tip/wechat_reward_qr\.(png|jpg|jpeg)\r?\n', '')
    if ($pub2 -ne $pub) {
        Write-TextFile -Path $pubspecPath -Content $pub2
        Invoke-Git @('add', '--', 'pubspec.yaml') | Out-Null
    }

    $publicJunk = @(Get-PrivateJunkPaths)
    $extraTracked = @()
    foreach ($path in @('公开仓发版操作指南.md', 'tools/release_public.ps1')) {
        $extraTracked += @(Get-GitOutput @('ls-files', '--', $path))
    }
    $toRemove = @($publicJunk + $extraTracked | Where-Object { $_ } | Select-Object -Unique)
    if ($toRemove.Count -gt 0) {
        $toRemove | ForEach-Object { Write-Info ("公开树移除 {0}" -f $_) }
        Invoke-Git (@('rm', '-rf', '--cached', '--ignore-unmatch', '--') + $toRemove) | Out-Null
        foreach ($path in $toRemove) {
            $full = Join-Path $script:RepoRoot $path
            if (Test-Path -LiteralPath $full) {
                Remove-Item -LiteralPath $full -Recurse -Force
            }
            if (Test-Path -LiteralPath $full) {
                Stop-Release ("公开树文件删除后仍在：{0}" -f $path)
            }
        }
    }
    foreach ($dir in @('docs', '.cursor', 'assets/tip')) {
        if (Test-TrackedPath $dir) {
            Write-Info ("公开树移除 {0}" -f $dir)
            Invoke-Git @('rm', '-rf', '--cached', '--ignore-unmatch', '--', $dir) | Out-Null
        }
        $fullDir = Join-Path $script:RepoRoot $dir
        if (Test-Path -LiteralPath $fullDir) {
            Remove-Item -LiteralPath $fullDir -Recurse -Force
        }
        if (Test-Path -LiteralPath $fullDir) {
            Stop-Release ("公开树目录删除后仍在：{0}" -f $dir)
        }
        if (Test-TrackedPath $dir) {
            Stop-Release ("剥离后公开树仍跟踪着 {0}" -f $dir)
        }
    }
    if (Test-Path (Join-Path $script:RepoRoot 'assets/tip')) {
        Stop-Release '剥离后公开工作区仍有 assets/tip'
    }
    if (Test-Path (Join-Path $script:RepoRoot 'docs')) {
        Stop-Release '剥离后公开工作区仍有 docs/'
    }
    if (Test-TrackedPath 'tools/release_public.ps1') {
        Stop-Release '剥离后公开树仍跟踪着发版脚本'
    }
    if (Test-Path (Join-Path $script:RepoRoot 'tools/release_public.ps1')) {
        Stop-Release '剥离后公开工作区仍有发版脚本'
    }
    $extraAfterStrip = Read-TextFile $extraPath
    if ($extraAfterStrip -match '赞赏作者|微信|wechat_reward|assets/tip') {
        Stop-Release '剥离后 settings_extra_entry.dart 仍含赞赏内容'
    }
    if ($extraAfterStrip -notmatch 'kEnableSettingsExtraEntry\s*=\s*false') {
        Stop-Release '剥离后 settings_extra_entry.dart 缺少公开仓开关'
    }
    Write-Ok '赞赏码、docs、发版脚本和无关文件已从公开树剥离'

    Write-Step '纳入公开树全部应提交变更'
    Invoke-Git @('add', '-A') | Out-Null
    $unstaged = @(Get-GitOutput @('diff', '--name-only') | Where-Object { $_ })
    $untracked = @(Get-GitOutput @('ls-files', '--others', '--exclude-standard') | Where-Object { $_ })
    if ($unstaged.Count -gt 0 -or $untracked.Count -gt 0) {
        $unstaged | ForEach-Object { Write-Info $_ }
        $untracked | ForEach-Object { Write-Info $_ }
        Stop-Release 'git add -A 之后仍有未暂存或未跟踪文件'
    }
    Write-Ok '公开树变更已暂存'

    Write-Step '检查公开暂存区，确认没有私人或项目外文件'
    $cached = @(Get-GitOutput @('diff', '--cached', '--name-only'))
    if ($cached.Count -eq 0) {
        Stop-Release '公开暂存区是空的，没有可发布内容'
    }
    Write-Info ("暂存文件数：{0}" -f $cached.Count)
    $suspicious = @(Get-SuspiciousPublicPaths -Paths $cached)
    if ($suspicious.Count -gt 0) {
        $suspicious | ForEach-Object { Write-Info $_ }
        Stop-Release '公开暂存区仍有不应上传的文件'
    }
    $tipCached = @($cached | Where-Object { $_ -match 'assets/tip|wechat_reward|(^|/)docs/|release_public\.ps1' })
    if ($tipCached.Count -gt 0) {
        Stop-Release '公开暂存区仍包含赞赏资源、docs 或发版脚本'
    }
    $extraText = Read-TextFile $extraPath
    if ($extraText -match '赞赏作者|微信|wechat_reward|assets/tip') {
        Stop-Release '公开树的 settings_extra_entry.dart 仍含赞赏内容'
    }
    $pubCheck = Read-TextFile $pubspecPath
    if ($pubCheck -match 'assets/tip|wechat_reward') {
        Stop-Release '公开树的 pubspec.yaml 仍引用赞赏资源'
    }
    if (Test-Path (Join-Path $script:RepoRoot 'assets/tip')) {
        Stop-Release '公开工作区仍有 assets/tip'
    }
    if (Test-Path (Join-Path $script:RepoRoot 'docs')) {
        Stop-Release '公开工作区仍有 docs/'
    }
    if (Test-Path (Join-Path $script:RepoRoot 'tools/release_public.ps1')) {
        Stop-Release '公开工作区仍有发版脚本'
    }
    Assert-RequiredPublicFiles
    Write-Ok '公开暂存区检查通过，没有赞赏资源、docs、脚本、密钥或无关文件'

    Write-Step '在公开仓历史上提交本版'
    Invoke-Git @('commit', '-m', ("Release {0}" -f $nextTag)) | Out-Null
    Assert-Branch -Expected 'public-main'
    Assert-HeadSubject -Expected ("Release {0}" -f $nextTag)
    Write-Ok ("已在 public-main 提交 Release {0}" -f $nextTag)

    Write-Step '推送公开仓 main'
    Invoke-Git @('push', 'public', 'public-main:main') | Out-Null
    Assert-RemoteMatchesHead -Remote 'public' -Ref 'refs/heads/main'
    Write-Ok '已推送 public main'

    Write-Step '在公开提交上打 tag 并推到公开仓'
    $publicCommit = (Get-GitOutput @('rev-parse', 'HEAD') | Select-Object -First 1)
    $publicTempTag = "tmp-public-$nextTag"
    $leftTemp = @(Get-GitOutput @('tag', '--list', $publicTempTag) | Where-Object { $_ })
    if ($leftTemp.Count -gt 0) {
        Invoke-Git @('tag', '-d', $publicTempTag) | Out-Null
    }
    Invoke-Git @('tag', '-a', $publicTempTag, $publicCommit, '-m', $nextTag) | Out-Null
    Invoke-Git @('push', 'public', ("{0}:refs/tags/{1}" -f $publicTempTag, $nextTag)) | Out-Null
    $remotePublicCommit = Get-RemotePeeledTagCommit -Remote 'public' -Tag $nextTag
    Assert-Equal -Actual "$remotePublicCommit" -Expected "$publicCommit" -Message ("公开仓 tag {0} 没有指向公开提交" -f $nextTag)
    Invoke-Git @('tag', '-d', $publicTempTag) | Out-Null
    Write-Ok ("公开仓已有剥离后的 {0}" -f $nextTag)

    Write-Step '切回私有 main'
    Invoke-Git @('checkout', 'main') | Out-Null
    Assert-Branch -Expected 'main'
    if (-not $script:ResumePublic) {
        Assert-HeadSubject -Expected ("release: {0}" -f $nextTag)
    }
    if (-not (Test-Path (Join-Path $script:RepoRoot 'assets/tip/wechat_reward_qr.jpg'))) {
        Stop-Release '切回 main 后赞赏图没有恢复'
    }
    if (-not (Test-Path (Join-Path $script:RepoRoot 'docs'))) {
        Stop-Release '切回 main 后 docs/ 没有恢复'
    }
    if (-not (Test-Path (Join-Path $script:RepoRoot 'tools/release_public.ps1'))) {
        Stop-Release '切回 main 后发版脚本没有恢复'
    }
    Write-Ok '已回到私有 main，赞赏资源、docs 和发版脚本已恢复'

    Write-Step '删除本地临时分支 public-main'
    Invoke-Git @('branch', '-D', 'public-main') | Out-Null
    $leftBranch = @(Get-GitOutput @('branch', '--list', 'public-main') | Where-Object { $_ })
    if ($leftBranch.Count -gt 0) {
        Stop-Release 'public-main 还在'
    }
    Assert-Branch -Expected 'main'
    Write-Ok '临时分支已删除，当前仍在私有 main'

    Write-Host ""
    Write-Host ("[完成] {0} 已同步到私有仓和公开仓。" -f $nextTag) -ForegroundColor Green
    Write-Host "GitHub Release 和安装包上传需要你自己在网页上完成。"
    Write-Host "安装包：.\packaging\windows\build_installer.ps1"
    Write-Host "https://github.com/DianDanHuaJuan/HaiLiMaoFiles_Windows/releases"
}
catch {
    if (-not $script:Failed) {
        Write-Fail $_.Exception.Message
    }
    if ($script:StartedOnPublicMain -and $script:RepoRoot) {
        try {
            Set-Location $script:RepoRoot
            Write-Host "公开同步没有完成，正在回到私有 main，并丢弃未完成的 public-main 工作区。" -ForegroundColor Yellow
            $checkoutResult = Invoke-GitNative -GitArgs @('checkout', '-f', 'main')
            if ($checkoutResult.Code -ne 0) {
                throw "切回 main 失败，退出码 $($checkoutResult.Code)"
            }
            $leftPublicMain = @(Get-GitOutput @('branch', '--list', 'public-main') -AllowFail | Where-Object { $_ })
            if ($leftPublicMain.Count -gt 0) {
                $deleteResult = Invoke-GitNative -GitArgs @('branch', '-D', 'public-main')
                if ($deleteResult.Code -ne 0) {
                    throw "删除 public-main 失败，退出码 $($deleteResult.Code)"
                }
            }
            Write-Host "已回到私有 main。未完成的公开树没有提交，也没有推送。" -ForegroundColor Yellow
        }
        catch {
            Write-Host ("自动回到 main 失败：{0}" -f $_.Exception.Message) -ForegroundColor Red
            Write-Host "请先不要在 public-main 上提交或推送。" -ForegroundColor Yellow
        }
    }
    Show-StopState
    exit 1
}
