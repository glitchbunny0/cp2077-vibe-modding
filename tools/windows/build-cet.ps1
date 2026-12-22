# Builds CET and its ASI loader from pinned, reviewed commits and stages them in the game's
# folder layout. Nothing is installed; tools/windows/install-stage.ps1 does that.
#
#   build-cet.ps1 -UalCommit <sha> -CetCommit <sha> -CetTag <tag> -XmakeRepoCommit <sha>
#                 -KarkDir <dir with usedhashes.kark, tweakdbstr.kark>
#
# Full 40-character commits. CET's and its tag come from refs.lock.json (`asi-loader`, `cet`); the xmake-repo commit,
# which fixes the version and the recipe of every xmake package, from the lock of the build it repeats (locks/).
# Each CET version gets its own source tree and stage (src\cet-1.39.2, stage\cet-1.39.2).
# Writes only under -Work: xmake's packages, pip's cache and temp files too. Run it with `powershell -File`: it sets
# its process to idle CPU priority (children inherit that) and changes its environment.
param(
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string]$UalCommit,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string]$CetCommit,
    [Parameter(Mandatory)][string]$CetTag,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string]$XmakeRepoCommit,
    [Parameter(Mandatory)][string]$KarkDir,
    [string]$Work = (Join-Path $env:USERPROFILE 'cp77-build'),
    [string]$Premake = (Join-Path $env:USERPROFILE 'tools\premake\premake5.exe')
)
$ErrorActionPreference = 'Continue'
(Get-Process -Id $PID).PriorityClass = 'Idle'
New-Item -ItemType Directory -Force -Path $Work | Out-Null
$Work = (Resolve-Path $Work).Path
$KarkDir = (Resolve-Path $KarkDir).Path
$name = 'cet-' + $CetTag.TrimStart('v')
$src = Join-Path $Work 'src'
$logs = Join-Path $Work 'logs'
$stage = Join-Path $Work "stage\$name"
$tmp = Join-Path $Work 'tmp'
$xmakeHome = Join-Path $Work "xmake\$($XmakeRepoCommit.Substring(0,10))"  # per commit: xmake reuses built packages whose recipe changed
New-Item -ItemType Directory -Force -Path $src, $logs, $tmp, $xmakeHome | Out-Null
$env:TEMP = $tmp; $env:TMP = $tmp; $env:PIP_CACHE_DIR = Join-Path $tmp 'pip'
Get-ChildItem env:XMAKE_* | Remove-Item
$env:XMAKE_GLOBALDIR = $xmakeHome; $env:XMAKE_TMPDIR = $tmp
$env:XMAKE_MAIN_REPO = 'https://github.com/xmake-io/xmake-repo.git'

function Fail($msg, $log) {
    "FAIL: $msg"
    if ($log -and (Test-Path $log)) { Get-Content $log -Tail 25 }
    exit 1
}

function Get-Pinned($url, $commit, $dest, $tag) {
    if ((Test-Path (Join-Path $dest '.git')) -and ((cmd /c "git -C `"$dest`" rev-parse HEAD 2>nul") -eq $commit)) {
        "$dest already at $($commit.Substring(0,10))"
    } else {
        if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
        New-Item -ItemType Directory -Path $dest | Out-Null
        $log = Join-Path $logs ("fetch-" + (Split-Path $dest -Leaf) + ".log")
        cmd /c "git -C `"$dest`" init -q && git -C `"$dest`" config core.autocrlf false && git -C `"$dest`" config core.eol lf && git -C `"$dest`" remote add origin $url && git -C `"$dest`" fetch -q --depth 1 --no-tags origin $commit && git -C `"$dest`" -c advice.detachedHead=false checkout -q --detach FETCH_HEAD > `"$log`" 2>&1"
        if ($LASTEXITCODE -ne 0) { Fail "fetch $url@$commit" $log }
    }
    if ($tag) {
        # Some builds read their version from `git describe` (CET's on_load), so bring the release tag along.
        $log = Join-Path $logs ("tag-" + (Split-Path $dest -Leaf) + ".log")
        cmd /c "git -C `"$dest`" fetch -q --depth 1 origin refs/tags/${tag}:refs/tags/${tag} > `"$log`" 2>&1"
        if ($LASTEXITCODE -ne 0) { Fail "fetch tag $tag" $log }
        $tagged = cmd /c "git -C `"$dest`" rev-parse ${tag}^^{commit}"
        if ($tagged -ne $commit) { Fail "tag $tag is $tagged, expected $commit" }
    }
    $log = Join-Path $logs ("submodules-" + (Split-Path $dest -Leaf) + ".log")
    cmd /c "git -C `"$dest`" -c core.autocrlf=false -c core.eol=lf -c url.https://github.com/.insteadOf=git@github.com: -c protocol.file.allow=never submodule update --init --recursive --depth 1 > `"$log`" 2>&1"
    if ($LASTEXITCODE -ne 0) { Fail "submodules of $url" $log }
    $head = cmd /c "git -C `"$dest`" rev-parse HEAD"
    if ($head -ne $commit) { Fail "$dest is at $head, expected $commit" }
    "fetched $(Split-Path $dest -Leaf) @ $($commit.Substring(0,10))"
}

# Developer shell for MSVC, MSBuild, CMake.
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -version '[17.0,18.0)' -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath | Select-Object -First 1
if (-not $vs) { Fail 'VS 2022 with x64 C++ tools not found' }
Import-Module (Join-Path $vs 'Common7\Tools\Microsoft.VisualStudio.DevShell.dll')
Enter-VsDevShell -VsInstallPath $vs -SkipAutomaticLocation -DevCmdArguments '-arch=x64 -host_arch=x64' | Out-Null

# 1. CET's ASI loader -> version.dll
$ual = Join-Path $src 'asi-loader'
Get-Pinned 'https://github.com/maximegmd/Ultimate-ASI-Loader' $UalCommit $ual
Push-Location $ual
cmd /c "`"$Premake`" vs2022 > `"$logs\ual-premake.log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Fail 'premake' "$logs\ual-premake.log" }
cmd /c "msbuild build\Ultimate-ASI-Loader-x64.sln /t:Ultimate-ASI-Loader-x64 /p:Configuration=Release /p:Platform=x64 /m /nologo /verbosity:minimal > `"$logs\ual-msbuild.log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Fail 'msbuild Ultimate-ASI-Loader-x64' "$logs\ual-msbuild.log" }
$versionDll = Join-Path $ual 'bin\x64\Release\version.dll'
if (-not (Test-Path $versionDll)) { Fail "no $versionDll" }
Pop-Location
"built version.dll"

# 2. CET -> cyber_engine_tweaks.asi
# xmake uses the package repositories it finds in its home folder and updates all of them when one has no `updated`
# marker or an old one. On Windows it has two: xmake-repo, and build-artifacts (binaries, unused here, so an empty
# folder will do). With both markers in place this checkout decides every package version and recipe.
$xmakeRepos = Join-Path $xmakeHome '.xmake\repositories'
$xmakeRepo = Join-Path $xmakeRepos 'xmake-repo'
Get-Pinned $env:XMAKE_MAIN_REPO $XmakeRepoCommit $xmakeRepo
New-Item -ItemType Directory -Force -Path (Join-Path $xmakeRepos 'build-artifacts') | Out-Null
foreach ($r in 'xmake-repo', 'build-artifacts') { Get-Date -Format o | Set-Content (Join-Path $xmakeRepos "$r\updated") }
$cet = Join-Path $src $name
Get-Pinned 'https://github.com/maximegmd/CyberEngineTweaks' $CetCommit $cet $CetTag
$lock = Join-Path $cet 'xmake-requires.lock'
# xmake follows a lock it finds, so nothing of an earlier run may decide this one.
foreach ($old in $lock, (Join-Path $cet '.xmake'), (Join-Path $cet 'build')) { if (Test-Path $old) { Remove-Item -Recurse -Force $old } }
Push-Location $cet
# precompiled:n: build the libraries from source, xmake otherwise fetches some as binaries from its own mirror.
# install_only: never link a copy the machine happens to have (vcpkg, conan), which the lock would not show.
$policies = 'package.requires_lock,package.precompiled:n,package.install_only'
cmd /c "xmake f -y -p windows -a x64 -m release --vs=2022 --policies=$policies > `"$logs\$name-configure.log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Fail 'xmake configure (CET)' "$logs\$name-configure.log" }
if (-not (Test-Path $lock)) { Fail 'no xmake-requires.lock' "$logs\$name-configure.log" }
$lockText = Get-Content $lock -Raw
$packages = [regex]::Matches($lockText, '\["([^"#]+)#[0-9a-f]+"\] = \{')
$commits = @([regex]::Matches($lockText, 'commit = "([0-9a-f]+)"') | ForEach-Object { $_.Groups[1].Value })
if ($packages.Count -eq 0 -or $packages.Count -ne $commits.Count) { Fail "the lock names $($packages.Count) packages and $($commits.Count) xmake-repo commits" }
$foreign = @($commits | Where-Object { $_ -ne $XmakeRepoCommit } | Select-Object -Unique)
if ($foreign) { Fail "packages resolved from another xmake-repo commit: $foreign" }
"$($packages.Count) packages locked at xmake-repo $($XmakeRepoCommit.Substring(0,10))"
# CET v1.39 added fribidi without a version; 1.0.12 and older can read past a cut UTF-8 sequence (docs/reviews.md).
if ($lockText -match '\["fribidi#[^\]]*\] = \{(?s:.*?)version = "v?([0-9.]+)"') {
    if ([version]$Matches[1] -lt [version]'1.0.13') { Fail "fribidi $($Matches[1]) is older than 1.0.13" }
    "fribidi $($Matches[1])"
} elseif ([version]$CetTag.TrimStart('v') -ge [version]'1.39.0') { Fail 'the lock has no fribidi' }
Copy-Item $lock (Join-Path $Work "$name-xmake-requires.lock")
cmd /c "xmake build -y cyber_engine_tweaks > `"$logs\$name-build.log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Fail 'xmake build (CET)' "$logs\$name-build.log" }
$head = cmd /c "git -C `"$xmakeRepo`" rev-parse HEAD"
if ($head -ne $XmakeRepoCommit) { Fail "xmake moved xmake-repo to $head" }
$asi = Get-ChildItem -Recurse -Filter 'cyber_engine_tweaks.asi' (Join-Path $cet 'build') | Select-Object -First 1
if (-not $asi) { Fail 'no cyber_engine_tweaks.asi' }
Pop-Location
"built $($asi.Name)"

# 3. Stage in game layout (what CET's `xmake package` would assemble, minus its unhashed downloads)
if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
$x64 = Join-Path $stage 'bin\x64'
$cetDir = Join-Path $x64 'plugins\cyber_engine_tweaks'
New-Item -ItemType Directory -Force -Path (Join-Path $cetDir 'tweakdb') | Out-Null
Copy-Item $versionDll $x64
Copy-Item (Join-Path $cet 'vendor\asiloader\global.ini') $x64
Copy-Item $asi.FullName (Join-Path $x64 'plugins')
Copy-Item -Recurse (Join-Path $cet 'scripts') (Join-Path $cetDir 'scripts')
Copy-Item -Recurse (Join-Path $cet 'fonts') (Join-Path $cetDir 'fonts')
Copy-Item (Join-Path $cet 'ThirdParty_LICENSES') $cetDir
Copy-Item (Join-Path $cet 'LICENSE*') $x64
Copy-Item (Join-Path $KarkDir 'usedhashes.kark'), (Join-Path $KarkDir 'tweakdbstr.kark') (Join-Path $cetDir 'tweakdb')

# Everything staged from CET's tree must be, byte for byte, the file in the tagged commit, and nothing may be missing.
$staged = @{ 'vendor/asiloader/global.ini' = (Join-Path $x64 'global.ini'); 'ThirdParty_LICENSES' = (Join-Path $cetDir 'ThirdParty_LICENSES') }
foreach ($path in (cmd /c "git -C `"$cet`" ls-tree -r --name-only $CetTag")) {
    if ($path -match '^(scripts|fonts)/') { $staged[$path] = Join-Path $cetDir $path }
    if ($path -match '^LICENSE[^/]*$') { $staged[$path] = Join-Path $x64 $path }
}
foreach ($path in $staged.Keys) {
    if (-not (Test-Path $staged[$path])) { Fail "not staged: $path" }
    $want = cmd /c "git -C `"$cet`" rev-parse `"${CetTag}:$path`""
    $got = cmd /c "git -C `"$cet`" hash-object --no-filters `"$($staged[$path])`""
    if ($want -ne $got) { Fail "staged $path differs from $CetTag" }
}
"$($staged.Count) staged files equal their source at $CetTag"
$built = @(Get-ChildItem -Recurse -File $stage).Count - $staged.Count
if ($built -ne 4) { Fail "expected 4 staged files from outside CET's tree (version.dll, .asi, two .kark), found $built" }

$manifest = Get-ChildItem -Recurse -File $stage | ForEach-Object {
    '{0}  {1}' -f (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower(), $_.FullName.Substring($stage.Length + 1)
}
$manifest | Set-Content -Encoding UTF8 (Join-Path $Work "stage-$name.sha256")
"staged $($manifest.Count) files in $stage"
$manifest | Where-Object { $_ -match 'version\.dll|\.asi|global\.ini|\.kark' }
