# Run only on a fresh GitHub-hosted Windows runner.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or
    $env:RUNNER_OS -ne 'Windows' -or $env:RUNNER_ARCH -ne 'X64' -or $env:GITHUB_SHA -notmatch '^[a-f0-9]{40}$') {
    throw 'Requires GitHub-hosted Windows x64'
}
$repo = (Resolve-Path "$PSScriptRoot\..").Path
$out = "$repo\out"
$logs = "$out\evidence"
$work = 'D:\h342'
$src = "$work\hadoop-3.4.2-src"
$cache = "$work\m2"
New-Item -ItemType Directory -Path $logs, $work, $cache | Out-Null
Set-Location $work

function Invoke-Checked([string]$exe, [string[]]$options) {
    & $exe @options
    if ($LASTEXITCODE -ne 0) { throw "$exe failed ($LASTEXITCODE)" }
}
function Get-Pinned([string]$relative, [string]$dest, [string]$digest) {
    Invoke-WebRequest -Uri "https://repo.maven.apache.org/maven2/$relative" -MaximumRedirection 0 -TimeoutSec 90 -OutFile $dest
    if ((Get-FileHash -LiteralPath $dest).Hash -ne $digest) { throw "Invalid $relative" }
}

$vswhere = 'C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe'
$vs = & $vswhere -latest -version '[17.0,18.0)' -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'VS 2022 C++ missing' }
Import-Module "$vs\Common7\Tools\Microsoft.VisualStudio.DevShell.dll"
Enter-VsDevShell -VsInstallPath $vs -SkipAutomaticLocation -DevCmdArguments '-arch=amd64 -host_arch=amd64 -winsdk=10.0.26100.0' | Out-Null
$env:Platform = 'x64'
$env:WindowsTargetPlatformVersion = '10.0.26100.0'
if ($env:WindowsSDKVersion.TrimEnd('\') -ne $env:WindowsTargetPlatformVersion -or
    $env:VCToolsVersion -notmatch '^14\.4' -or $env:VSCMD_ARG_TGT_ARCH -ne 'x64') { throw 'Unexpected SDK or compiler' }
$env:JAVA_HOME = $env:JAVA_HOME_8_X64
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
$env:GPG_EXE = 'C:\Program Files\Git\usr\bin\gpg.exe'
$env:MAVEN_OPTS = '-Xmx2048m -Dfile.encoding=UTF-8'
$env:ZLIB_HOME = $null
foreach ($tool in 'cl.exe','msbuild.exe','dumpbin.exe','rc.exe','mc.exe','midl.exe','mvn.cmd','cmake.exe','python.exe','git.exe',$env:GPG_EXE) {
    Get-Command $tool -CommandType Application -ErrorAction Stop | Select-Object -First 1 Name,Source
}
$tools = [ordered]@{
    runner = $env:ImageOS
    image = $env:ImageVersion
    os = [Environment]::OSVersion.VersionString
    sdk = $env:WindowsSDKVersion
    vc = $env:VCToolsVersion
    compiler = (Get-Item (Get-Command cl.exe).Source).VersionInfo.FileVersion
    msbuild = (Invoke-Checked 'msbuild.exe' @('-nologo','-version')) -join ' '
    java_build = Get-Content "$env:JAVA_HOME\release" | Where-Object { $_ -match '^JAVA_VERSION=' }
    java_test = Get-Content "$env:JAVA_HOME_21_X64\release" | Where-Object { $_ -match '^JAVA_VERSION=' }
    python = Invoke-Checked 'python.exe' @('--version')
    maven = (Invoke-Checked 'mvn.cmd' @('-v')) -join ' '
    cmake = (Invoke-Checked 'cmake.exe' @('--version'))[0]
}
$tools | ConvertTo-Json | Tee-Object -FilePath "$logs\tools.json"
if ($tools.java_build -notmatch '1\.8\.' -or $tools.java_test -notmatch '"21\.' -or
    $tools.maven -notmatch 'Apache Maven 3\.9\.' -or $tools.msbuild -notmatch '17\.' -or
    $tools.python -notmatch 'Python 3\.1[2-9]\.' -or $tools.cmake -notmatch 'version (3\.(19|[2-9]\d)|4\.)') {
    throw 'Toolchain mismatch'
}
Invoke-Checked 'python.exe' @('-I','-B',"$PSScriptRoot\verify-source.py") | Tee-Object -FilePath "$logs\source.log"
Copy-Item -LiteralPath "$work\SOURCE_PROVENANCE.json" -Destination $logs
$protoc = @{
    '2.5.0' = '7A59FDBF75B963CCE2B75A29D3F707841820A77D93DDB0E2B2DBFBFEFCFD81B5'
    '3.23.4' = 'CA42CADE6FA30C52A3C8C271D3BDD0084C3D9A71EEF13831074AB86A43A86ECE'
}
foreach ($v in $protoc.Keys) {
    $dir = "com/google/protobuf/protoc/$v"
    New-Item -Type Directory -Path "$cache/$dir" | Out-Null
    $file = "$dir/protoc-$v-windows-x86_64.exe"
    Get-Pinned $file "$cache/$file" $protoc[$v]
}
Set-Location $src
$cmd = @('-B','-C','-ntp','-s',"$repo\scripts\central.xml","-Dmaven.repo.local=$cache",
         '-Pnative-win','-Duse.platformToolsetVersion=v143','-DskipTests','-Dmaven.javadoc.skip=true',
         '-pl',':hadoop-common,:hadoop-maven-plugins','-am','package')
Invoke-Checked 'mvn.cmd' $cmd | Tee-Object -FilePath "$logs\maven.log"
Get-ChildItem $cache -File -Recurse | Where-Object Extension -In '.exe','.jar','.pom' | ForEach-Object {
    "$((Get-FileHash $_.FullName).Hash)  $([IO.Path]::GetRelativePath($cache,$_.FullName))"
} | Sort-Object | Set-Content "$logs\maven-inputs.sha256"
Set-Location $work
. "$PSScriptRoot\verify-artifacts.ps1"
