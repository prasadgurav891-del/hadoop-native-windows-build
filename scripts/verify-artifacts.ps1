# Dot-sourced only after the guarded Maven build.
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Runner required' }
$name = 'hadoop-native-3.4.2-windows-x64'
$package = "$work\$name"
$bin = "$package\bin"
New-Item -ItemType Directory -Path $bin, "$work\test-jars", "$work\classes" | Out-Null
$hashes = [ordered]@{}
$imports = [ordered]@{}
foreach ($file in 'winutils.exe','hadoop.dll') {
    $path = "$bin\$file"
    Copy-Item -LiteralPath "$src\hadoop-common-project\hadoop-common\target\bin\$file" -Destination $path
    $hashes[$file] = (Get-FileHash -LiteralPath $path).Hash
    $headers = Invoke-Checked 'dumpbin.exe' @('/nologo','/headers',$path)
    $headers | Set-Content "$logs\$file.headers.txt"
    if (!(($headers -join ' ') -match '8664 machine \(x64\)')) { throw "Expected x64 $file" }
    $deps = Invoke-Checked 'dumpbin.exe' @('/nologo','/dependents',$path)
    $deps | Set-Content "$logs\$file.dependencies.txt"
    $imports[$file] = @($deps | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '\.dll$' -and $_ -notmatch '\s' })
    if (!$imports[$file].Count) { throw 'No dependencies' }
    foreach ($lib in $imports[$file]) {
        if ($lib -notmatch '^(api-ms-win-crt-[a-z0-9-]+|VCRUNTIME140(_1)?|KERNEL32|AUTHZ|ADVAPI32|NETAPI32|USERENV|RPCRT4|WS2_32|POWRPROF|pdh|Secur32|ole32|OLEAUT32|ucrtbase)\.dll$') {
            throw "Unexpected dependency $lib. Review before packaging."
        }
    }
}
$exports = Invoke-Checked 'dumpbin.exe' @('/nologo','/exports',"$bin\hadoop.dll")
$exports | Set-Content "$logs\jni.txt"
foreach ($suffix in 'initNative','00024Windows_access0','00024Windows_createDirectoryWithMode0','00024POSIX_chmodImpl') {
    if (($exports -join ' ') -notmatch "Java_org_apache_hadoop_io_nativeio_NativeIO_$suffix\b") { throw "Missing JNI $suffix" }
}

# Independent runtime test with the exact Hadoop client and logging JARs shipped with Spark.
$jars = @{
    'org/apache/hadoop/hadoop-client-api/3.4.2/hadoop-client-api-3.4.2.jar' = '607C0299F4DF33013BD0A0F37C8CF255C635BBADDD247B8FEC68C210CC17D19F'
    'org/apache/hadoop/hadoop-client-runtime/3.4.2/hadoop-client-runtime-3.4.2.jar' = '18D071C7F72F8A946677B398A57AF9C7AFA2DD41A81023C310F99373FEC200B3'
    'org/slf4j/slf4j-api/2.0.17/slf4j-api-2.0.17.jar' = '7B751D952061954D5ABFED7181C1F645D336091B679891591D63329C622EB832'
    'org/slf4j/jcl-over-slf4j/2.0.17/jcl-over-slf4j-2.0.17.jar' = 'AFFD06771589EBFE454BB11315A4F466ECAA135B95F3E7939534CF1D2FD7064C'
}
foreach ($jar in $jars.Keys) { Get-Pinned $jar "$work\test-jars/$(Split-Path $jar -Leaf)" $jars[$jar] }
$env:HADOOP_HOME = $package
$env:JAVA_HOME = $env:JAVA_HOME_21_X64
$env:Path = "$bin;$env:JAVA_HOME\bin;$env:Path"
$fixture = "$work\permission.txt"
Set-Content -LiteralPath $fixture -Value 'fixture'
Invoke-Checked "$bin\winutils.exe" @('chmod','600',$fixture)
$listing = Invoke-Checked "$bin\winutils.exe" @('ls',$fixture)
$listing | Set-Content "$logs\winutils.log"
if (($listing -join ' ') -notmatch 'rw-------') { throw 'Permission check failed' }
Invoke-Checked "$env:JAVA_HOME\bin\javac.exe" @('-proc:none','-cp',"$work\test-jars\*",'-d',"$work\classes","$PSScriptRoot\NativeCheck.java")
$test = Invoke-Checked "$env:JAVA_HOME\bin\java.exe" @("-Djava.library.path=$bin",'-cp',"$work\classes;$work\test-jars\*",'NativeCheck')
$test | Tee-Object -FilePath "$logs\jni.log"
if (($test -join ' ') -notmatch 'PASS Hadoop 3.4.2 JNI') { throw 'Missing runtime evidence' }
foreach ($f in $hashes.Keys) {
    if ((Get-FileHash "$bin\$f").Hash -ne $hashes[$f]) { throw 'Binary changed during testing' }
}
Copy-Item "$src\LICENSE.txt" "$package\LICENSE"
Copy-Item "$src\NOTICE.txt" "$package\NOTICE"
Copy-Item "$work\SOURCE_PROVENANCE.json" $package
$origin = Get-Content "$work\SOURCE_PROVENANCE.json" -Raw | ConvertFrom-Json
$info = [ordered]@{
    product = 'Custom Windows x64 build of Apache Hadoop 3.4.2 with HADOOP-19977'
    source = $origin
    repository = $env:GITHUB_REPOSITORY
    workflow = $env:GITHUB_WORKFLOW_REF
    commit = $env:GITHUB_SHA
    run_id = $env:GITHUB_RUN_ID
    attempt = $env:GITHUB_RUN_ATTEMPT
    timestamp_utc = [DateTime]::UtcNow.ToString('o')
    tools = $tools
    command = $cmd
    protoc_sha256 = $protoc
    test_jars_sha256 = $jars
    dependencies = $imports
    binaries_sha256 = $hashes
    tests = @('PE AMD64','imports and JNI names','winutils chmod and ls','Java 21 native load and filesystem PASS')
    omitted = 'Maven suite, privileged service tests, Spark and Kafka integration'
    evidence = @{}
}
foreach ($record in 'tools.json','source.log','maven.log','maven-inputs.sha256','jni.txt','jni.log','winutils.log','hadoop.dll.headers.txt','winutils.exe.headers.txt','hadoop.dll.dependencies.txt','winutils.exe.dependencies.txt') {
    $item = Get-Item "$logs\$record"
    if (!$item.Length) { throw "Empty evidence $record" }
    $info.evidence[$record] = (Get-FileHash $item.FullName).Hash
}
$info | ConvertTo-Json -Depth 10 | Set-Content "$package\BUILD_INFO.json" -Encoding utf8NoBOM
foreach ($f in 'bin/hadoop.dll','bin/winutils.exe','LICENSE','NOTICE','BUILD_INFO.json','SOURCE_PROVENANCE.json') {
    "$((Get-FileHash "$package\$f").Hash.ToLowerInvariant())  $f" | Add-Content "$package\SHA256SUMS.txt" -Encoding ascii
}
Compress-Archive -LiteralPath $package -DestinationPath "$out\$name.zip"
Invoke-Checked 'python.exe' @('-I','-B',"$PSScriptRoot\inspect-package.py","$out\$name.zip",$env:GITHUB_REPOSITORY,$env:GITHUB_SHA,$env:GITHUB_RUN_ID,$env:GITHUB_RUN_ATTEMPT,$logs)
$zipHash = (Get-FileHash "$out\$name.zip").Hash
"$zipHash  $name.zip" | Tee-Object -FilePath "$logs\archive.sha256"
