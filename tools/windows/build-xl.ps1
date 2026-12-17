# Builds TweakXL and ArchiveXL from pinned, reviewed commits and stages them in the game's folder layout.
# Nothing is installed; tools/windows/install-stage.ps1 does that.
#
#   build-xl.ps1 -TweakCommit <sha> -TweakTag <tag> -ArchiveCommit <sha> -ArchiveTag <tag>
#                -ArchiveReleaseZip <file> -ArchiveReleaseZipSha256 <hex>
#
# Commits and their reviews: docs/reviews.md. The stage mirrors each project's own tools/dist packaging
# (compose-* steps; ported to Windows PowerShell 5.1, which lacks the `??` operator they use), with one
# exception: ArchiveXL's Bundle/ArchiveXL.archive is packed upstream by WolvenKit from bundle/source/raw and
# is not in the repo, so it comes from the official release zip, checked against its published sha256.
# Every other staged file except the two DLLs is then compared with that release zip (line endings ignored)
# as a check that the stage matches the release layout.
# Runs at idle CPU priority (children inherit it) so a running game keeps the CPU. Writes only under -Work.
param(
    [Parameter(Mandatory)][string]$TweakCommit,
    [Parameter(Mandatory)][string]$TweakTag,
    [Parameter(Mandatory)][string]$ArchiveCommit,
    [Parameter(Mandatory)][string]$ArchiveTag,
    [Parameter(Mandatory)][string]$ArchiveReleaseZip,
    [Parameter(Mandatory)][string]$ArchiveReleaseZipSha256,
    [string]$Work = (Join-Path $env:USERPROFILE 'cp77-build')
)
$ErrorActionPreference = 'Continue'
(Get-Process -Id $PID).PriorityClass = 'Idle'
$src = Join-Path $Work 'src'
$logs = Join-Path $Work 'logs'
$stage = Join-Path $Work 'stage\xl'
New-Item -ItemType Directory -Force -Path $src, $logs | Out-Null

function Fail($msg, $log) {
    "FAIL: $msg"
    if ($log -and (Test-Path $log)) { Get-Content $log -Tail 40 }
    exit 1
}

# Fresh shallow checkout of one commit, its release tag checked against it, plus https submodules.
function Get-Fresh($url, $commit, $dest, $tag) {
    if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
    New-Item -ItemType Directory -Path $dest | Out-Null
    $name = Split-Path $dest -Leaf
    $log = Join-Path $logs "fetch-$name.log"
    cmd /c "git -C `"$dest`" init -q && git -C `"$dest`" config core.autocrlf false && git -C `"$dest`" remote add origin $url && git -C `"$dest`" fetch -q --depth 1 --no-tags origin $commit && git -C `"$dest`" -c advice.detachedHead=false checkout -q --detach FETCH_HEAD > `"$log`" 2>&1"
    if ($LASTEXITCODE -ne 0) { Fail "fetch $url@$commit" $log }
    cmd /c "git -C `"$dest`" fetch -q --depth 1 origin refs/tags/${tag}:refs/tags/${tag} >> `"$log`" 2>&1"
    if ($LASTEXITCODE -ne 0) { Fail "fetch tag $tag" $log }
    $tagged = cmd /c "git -C `"$dest`" rev-parse ${tag}^^{commit}"
    if ($tagged -ne $commit) { Fail "tag $tag is $tagged, expected $commit" }
    $log = Join-Path $logs "submodules-$name.log"
    cmd /c "git -C `"$dest`" -c core.autocrlf=false -c url.https://github.com/.insteadOf=git@github.com: -c protocol.file.allow=never submodule update --init --recursive --depth 1 > `"$log`" 2>&1"
    if ($LASTEXITCODE -ne 0) { Fail "submodules of $url" $log }
    $head = cmd /c "git -C `"$dest`" rev-parse HEAD"
    if ($head -ne $commit) { Fail "$dest is at $head, expected $commit" }
    "fetched $name @ $($commit.Substring(0,10)) ($tag)"
    cmd /c "git -C `"$dest`" submodule status --recursive"
}

# xmake build of one target; packages built from source (precompiled:n), versions locked.
function Build-Xmake($dir, $target) {
    Push-Location $dir
    cmd /c "xmake f -y -p windows -a x64 -m release --vs=2022 --policies=package.requires_lock,package.precompiled:n > `"$logs\$target-configure.log`" 2>&1"
    if ($LASTEXITCODE -ne 0) { Pop-Location; Fail "xmake configure ($target)" "$logs\$target-configure.log" }
    cmd /c "xmake build -y $target > `"$logs\$target-build.log`" 2>&1"
    if ($LASTEXITCODE -ne 0) { Pop-Location; Fail "xmake build ($target)" "$logs\$target-build.log" }
    $dll = Get-ChildItem -Recurse -Filter "$target.dll" (Join-Path $dir 'build') | Select-Object -First 1
    if (-not $dll) { Pop-Location; Fail "no $target.dll" }
    $lock = Join-Path $dir 'xmake-requires.lock'
    if (Test-Path $lock) { Copy-Item $lock (Join-Path $Work "$($target.ToLower())-xmake-requires.lock") }
    Pop-Location
    Write-Host "built $target.dll"
    return $dll.FullName
}

# Port of tools/dist/steps/compose-redscripts.ps1: one .reds per module scope, comments/blank lines dropped.
function Compose-Redscripts($repo, $scriptsDir, $project, $version) {
    $bundles = [ordered]@{}
    foreach ($file in Get-ChildItem -Path (Join-Path $repo 'scripts') -Filter *.reds -Recurse) {
        $content = Get-Content $file.FullName
        $module = ($content | Select-String -Pattern '^module\s+(.+)' -List | ForEach-Object { $_.Matches.Groups[1].Value })
        $imports = ($content | Select-String -Pattern '^import\s+(.+)' -List | ForEach-Object { $_.Matches.Groups[1].Value })
        # -Width: Windows PowerShell's Out-String wraps long lines at the console width otherwise
        $source = ($content | Select-String -Pattern '^\s*(//|module\s|import\s)' -NotMatch | Select-String -Pattern '^\s*$' -NotMatch) | Out-String -Width 8192
        $scope = if ($module) { $module } else { "$project.Global" }
        if (-not $bundles.Contains($scope)) {
            $bundles[$scope] = @{ Module = $module; Imports = [ordered]@{}; Sources = [System.Collections.ArrayList]@() }
        }
        $bundles[$scope].Sources.Add($source.Trim()) > $null
        foreach ($i in @($imports)) { if ($i) { $bundles[$scope].Imports[$i] = 1 } }
    }
    New-Item -ItemType Directory -Force -Path $scriptsDir | Out-Null
    foreach ($scope in $bundles.Keys) {
        $b = $bundles[$scope]
        $out = Join-Path $scriptsDir "$scope.reds"
        Out-File -FilePath $out -Encoding ascii -InputObject "// $project $version"
        if ($b.Module) { Out-File -FilePath $out -Encoding ascii -InputObject "module $($b.Module)" -Append }
        foreach ($i in $b.Imports.Keys) { Out-File -FilePath $out -Encoding ascii -InputObject "import $i" -Append }
        foreach ($s in $b.Sources) { if ($s) { Out-File -FilePath $out -Encoding ascii -InputObject "`n$s" -Append } }
    }
}

function Get-ProjectVersion($repo) {
    Select-String -Path (Join-Path $repo 'src\App\Project.hpp') -Pattern '"(\d+\.\d+\.\d+)"' -List | ForEach-Object { $_.Matches.Groups[1].Value }
}

$zipHash = (Get-FileHash $ArchiveReleaseZip -Algorithm SHA256).Hash.ToLower()
if ($zipHash -ne $ArchiveReleaseZipSha256.ToLower()) { Fail "release zip sha256 $zipHash, expected $ArchiveReleaseZipSha256" }

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -version '[17.0,18.0)' -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath | Select-Object -First 1
if (-not $vs) { Fail 'VS 2022 with x64 C++ tools not found' }
Import-Module (Join-Path $vs 'Common7\Tools\Microsoft.VisualStudio.DevShell.dll')
Enter-VsDevShell -VsInstallPath $vs -SkipAutomaticLocation -DevCmdArguments '-arch=x64 -host_arch=x64' | Out-Null

$txl = Join-Path $src 'tweak-xl'
$axl = Join-Path $src 'archive-xl'
Get-Fresh 'https://github.com/psiberx/cp2077-tweak-xl' $TweakCommit $txl $TweakTag
Get-Fresh 'https://github.com/psiberx/cp2077-archive-xl' $ArchiveCommit $axl $ArchiveTag
# TweakXL v1.12.0 does not hold TiltedCore's mimalloc at 2.x the way ArchiveXL does; xmake-repo now resolves
# mimalloc 3.x, which dropped mi_malloc_size, and the link fails (LNK2019). Add ArchiveXL's own line.
$xm = Join-Path $txl 'xmake.lua'
$text = [IO.File]::ReadAllText($xm)
if ($text -notmatch 'tiltedcore\.mimalloc') {
    $line = 'add_requireconfs("tiltedcore.mimalloc", {version = "2.x", override = true}) -- as ArchiveXL: mimalloc 3.x dropped mi_malloc_size'
    $text = $text -replace '(add_requires\("hopscotch-map"[^\n]*\n)', "`$1$line`n"
    if ($text -notmatch 'tiltedcore\.mimalloc') { Fail 'could not pin mimalloc in TweakXL xmake.lua' }
    [IO.File]::WriteAllText($xm, $text)
    'TweakXL: pinned tiltedcore.mimalloc to 2.x'
}
$txlDll = Build-Xmake $txl 'TweakXL'
$axlDll = Build-Xmake $axl 'ArchiveXL'

if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
New-Item -ItemType Directory -Force -Path $stage | Out-Null

# TweakXL (package-mod.ps1: red4ext, redscripts, data, licenses, empty r6/tweaks)
$p = Join-Path $stage 'red4ext\plugins\TweakXL'
New-Item -ItemType Directory -Force -Path (Join-Path $p 'Data'), (Join-Path $stage 'r6\tweaks') | Out-Null
Copy-Item $txlDll (Join-Path $p 'TweakXL.dll')
Compose-Redscripts $txl (Join-Path $p 'Scripts') 'TweakXL' (Get-ProjectVersion $txl)
Copy-Item (Join-Path $txl 'data\*.dat') (Join-Path $p 'Data')
Copy-Item (Join-Path $txl 'LICENSE'), (Join-Path $txl 'THIRD_PARTY_LICENSES') $p

# ArchiveXL (package-mod.ps1: red4ext, redscripts, bundle, config, hints, licenses)
$p = Join-Path $stage 'red4ext\plugins\ArchiveXL'
New-Item -ItemType Directory -Force -Path (Join-Path $p 'Bundle'), (Join-Path $stage 'r6\config\redsUserHints') | Out-Null
Copy-Item $axlDll (Join-Path $p 'ArchiveXL.dll')
Compose-Redscripts $axl (Join-Path $p 'Scripts') 'ArchiveXL' (Get-ProjectVersion $axl)
Copy-Item (Join-Path $axl 'bundle\source\resources\*') (Join-Path $p 'Bundle')
Copy-Item (Join-Path $axl 'config\Config.yaml') (Join-Path $p 'ArchiveXL.yaml')
Copy-Item (Join-Path $axl 'support\hints\*') (Join-Path $stage 'r6\config\redsUserHints')
Copy-Item (Join-Path $axl 'LICENSE'), (Join-Path $axl 'THIRD_PARTY_LICENSES') $p
$rel = Join-Path $Work 'archivexl-release'
if (Test-Path $rel) { Remove-Item -Recurse -Force $rel }
Expand-Archive -Path $ArchiveReleaseZip -DestinationPath $rel
Copy-Item (Join-Path $rel 'red4ext\plugins\ArchiveXL\Bundle\ArchiveXL.archive') (Join-Path $p 'Bundle')

# Cross-check against the release layout: every staged non-DLL file equals the release's (CR ignored).
$mismatch = @()
foreach ($f in Get-ChildItem -Recurse -File (Join-Path $stage 'red4ext\plugins\ArchiveXL'), (Join-Path $stage 'r6\config')) {
    if ($f.Extension -eq '.dll') { continue }
    $r = Join-Path $rel $f.FullName.Substring($stage.Length + 1)
    if (-not (Test-Path $r)) { $mismatch += "not in release: $($f.Name)"; continue }
    $a = [IO.File]::ReadAllText($f.FullName) -replace "`r", ''
    $b = [IO.File]::ReadAllText($r) -replace "`r", ''
    if ($f.Extension -eq '.archive') { $a = (Get-FileHash $f.FullName).Hash; $b = (Get-FileHash $r).Hash }
    if ($a.TrimEnd() -ne $b.TrimEnd()) { $mismatch += "differs: $($f.FullName.Substring($stage.Length + 1))" }
}
foreach ($r in Get-ChildItem -Recurse -File $rel) {
    if (-not (Test-Path (Join-Path $stage $r.FullName.Substring($rel.Length + 1)))) { $mismatch += "missing from stage: $($r.Name)" }
}
if ($mismatch) { "ArchiveXL stage vs release:"; $mismatch } else { 'ArchiveXL stage matches the release layout (DLL aside)' }

$manifest = Get-ChildItem -Recurse -File $stage | ForEach-Object {
    '{0}  {1}' -f (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower(), $_.FullName.Substring($stage.Length + 1)
}
$manifest | Set-Content -Encoding UTF8 (Join-Path $Work 'stage-xl.sha256')
"staged $($manifest.Count) files in $stage"
$manifest
