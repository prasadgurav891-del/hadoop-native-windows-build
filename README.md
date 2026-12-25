# Hadoop Common 3.4.2 for Windows x64

Manual hosted build recipe. No remote build result is claimed. This repository produces a custom build from Apache source with one upstream backport. It has no ETL project dependency. No compiler or Hadoop binary belongs on the reviewing laptop during this phase.

## Inputs and safety boundary

- [Apache release](https://archive.apache.org/dist/hadoop/common/hadoop-3.4.2/) and [KEYS](https://downloads.apache.org/hadoop/common/KEYS). The verifier authenticates the detached signature with a pinned public key for Ahmar Suhail, fingerprint `02085AFB652F796A3B01D11FD737A6F52281FA98`. It checks the key file hash and compares the archive against both the published SHA-512 and the constant in [verify-source.py](scripts/verify-source.py). The trust anchor is the ASF HTTPS key list and reviewed fingerprint. GPG does not establish web-of-trust certification here.
- [Apache commit](https://github.com/apache/hadoop/tree/84e8b89ee2ebe6923691205b9e171badde7a495c) resolved from annotated tag object `eb4aeeff29fc3ffc00f207463766dab97ab7f5d0`. The tag object itself is unsigned. The verifier checks all 15,562 regular release files against that commit's recursive Git tree, normalizing CRLF for exactly 31 files. Repository-only files are outside that comparison. Git blob IDs are for revision comparison. The archive signature and SHA-512 provide integrity.
- [HADOOP-19977](https://issues.apache.org/jira/browse/HADOOP-19977) fixes a helper collision in SDK 26100. The [upstream patch](https://github.com/apache/hadoop/commit/7609530caaa260261a6302a4fb20fa6a26c65110) renames the Hadoop helper to GetFileInformationByPathName in five files. Verify the SHA-256 pin and git apply check before application. No vcxproj rewrite. Hadoop Common passes v143 directly to both MSBuild solutions via use.platformToolsetVersion.
- All four GitHub-owned actions are pinned by full commit in the [workflow](.github/workflows/build-hadoop-native.yml). Manual dispatch on main only. No credentials persisted by checkout, no project secrets, no caches shared across builds and no automatic release. Only the optional isolated Ubuntu attestation job receives OIDC and attestation write permission. It downloads the package from the same run without running it. Enable this for public or eligible Enterprise Cloud private repositories. [GitHub attestation availability](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/use-artifact-attestations).
- Review the workflow, action revisions and tree before dispatch. Protect main. Treat outputs as untrusted until verified. A manifest alone cannot establish the builder's identity. A valid attestation establishes provenance, not code safety.

## Hosted Windows build

The [windows-2022 inventory](https://github.com/actions/runner-images/blob/main/images/windows/Windows2022-Readme.md) includes VS 2022, MSVC v143, MSBuild 17, Windows SDK 10.0.26100.0, Git for Windows, Python 3.12, Java 8 and 21 x64, Maven 3.9 and CMake. The image changes over time. The workflow checks the tools, records actual versions and fails on missing prerequisites. No toolchain installer runs. The source root is short on the disposable runner. No Hadoop service or cluster is deployed.

The [Windows build instructions](https://github.com/apache/hadoop/blob/84e8b89ee2ebe6923691205b9e171badde7a495c/BUILDING.txt#L473) cover a broader distribution. The [Common POM](https://github.com/apache/hadoop/blob/84e8b89ee2ebe6923691205b9e171badde7a495c/hadoop-common-project/hadoop-common/pom.xml) selects winutils.sln and native.sln. This build uses the native-win Maven profile for the Common and build plugin reactor with prerequisites. The Common CMake project is not invoked for these Windows solutions. No HDFS C++ client, Boost, separate Protobuf SDK, YARN UI, optional codecs or OpenSSL acceleration is requested.

The runner executes scripts/build-native.ps1. Its effective Maven command is shown for review only.

```text
mvn.cmd -B -C -ntp -s <checkout>\scripts\central.xml -Dmaven.repo.local=D:\h342\m2 -Pnative-win -Duse.platformToolsetVersion=v143 -DskipTests -Dmaven.javadoc.skip=true -pl :hadoop-common,:hadoop-maven-plugins -am package
```

Protoc 2.5.0 and 3.23.4 Windows x64 hashes were compared between Maven Central and its Google mirror. The script seeds the dedicated Maven repository only after requiring the exact hashes for those downloads. Java 21 test JARs are pinned to the four local Spark 4.1.4 distribution hashes. Other Maven transitive dependencies and plugins use a Central-only mirror with strict repository checksums and post-build inventory. Their hashes are not independently locked in advance. Runner updates, Maven resolution, archive timestamps and compiler metadata can affect future builds. This is a repeatable recipe with recorded inputs, not a bit-identical build guarantee.

The workflow skips the broad Maven test suite because of its unrelated modules, Windows privilege requirements and service dependencies. It substitutes mandatory targeted tests for this package. These do not cover privileged services, optional codecs, every JNI path, or Spark streaming. [verify-artifacts.ps1](scripts/verify-artifacts.ps1) checks both x64 headers, direct dependency allowlists, JNI symbols, winutils chmod/ls and Java 21 x64 native library identity. [NativeCheck.java](scripts/NativeCheck.java) exercises permission changes, file creation, flush, rename, listing, readback and cleanup via Hadoop LocalFileSystem. Any missing evidence, unexpected DLL or failed test blocks package upload. The Windows C/C++ and Universal CRT runtimes must already be available. No runtime DLLs are redistributed.

Estimate 10–30 minutes excluding queueing. Windows job timeout 45 minutes, optional Ubuntu job 5 minutes. Standard public runners currently have no compute charge. Private standard Windows x64 uses 2 cores, 8 GB RAM and 14 GB disk. At published overage rates, 45 Windows minutes at $0.010 plus five Linux minutes at $0.006 would be about $0.48 before storage, taxes or allowances. A timeout is not a spending cap. Check [rates](https://docs.github.com/en/billing/reference/actions-runner-pricing) and account budgets before dispatch. Each artifact requests seven days of retention.

## Gate B procedure, only after explicit approval

1. Create an empty repository at https://github.com/new named hadoop-native-windows-build under the approved owner and visibility. Do not initialize it with any files. Enable Actions for GitHub-owned actions. Choose public only with approval to publish this build recipe, logs and artifacts. Private attestations require Enterprise Cloud.
2. Run the commands below only in the separate repository. Replace OWNER. There should be exactly 12 intended files. Verify the staged content before committing. Do not add other files or copy any local review directory.

```powershell
$buildRoot = (Get-Location).Path  # Start at the separate repository root
if ((Split-Path (git rev-parse --show-toplevel) -Leaf) -ne 'hadoop-native-windows-build') { throw 'Wrong repository' }
git add -- .gitattributes .gitignore README.md .github/workflows/build-hadoop-native.yml keys/ahmar.asc patches/HADOOP-19977.patch scripts/build-native.ps1 scripts/central.xml scripts/verify-source.py scripts/verify-artifacts.ps1 scripts/inspect-package.py scripts/NativeCheck.java
git diff --cached --name-only
git diff --cached
# After staged content review
git commit -m "Prepare verified Hadoop Common 3.4.2 Windows x64 build"
git remote add origin https://github.com/OWNER/hadoop-native-windows-build.git
git push -u origin main
git rev-parse HEAD
```

3. Confirm GitHub main matches the recorded full commit. In Actions select **Hadoop Common Windows x64**, **Run workflow**, branch **main**. Enable **attest** only if supported. Dispatch once. Record run ID, attempt, commit, artifact digests and any failures. No retries without reviewing the cause and budget. Push alone cannot trigger the build.

## Gate C verification only

Download native-342-ATTEMPT and evidence-342-ATTEMPT from that exact successful run to an independent review folder. Extract only GitHub's outer wrappers into separate empty folders. Leave the inner ZIP intact. Check the upload digests against GitHub metadata and the inner ZIP hash against the run log and evidence/archive.sha256. The outer and inner hashes are different. Example from the review folder, replacing all placeholders with independently recorded values:

```powershell
$repo = 'OWNER/hadoop-native-windows-build'
$sha = 'FULL_COMMIT'
$zip = '.\native\hadoop-native-3.4.2-windows-x64.zip'
Get-FileHash -Algorithm SHA256 -LiteralPath $zip
# If attested and an authenticated GitHub CLI is available
gh attestation verify $zip --repo $repo --signer-workflow "$repo/.github/workflows/build-hadoop-native.yml" --source-digest $sha --deny-self-hosted-runners
python -I -B (Join-Path $buildRoot scripts/inspect-package.py) $zip $repo $sha 'RUN_ID' 'ATTEMPT' '.\evidence'
```

Review the runner logs, Maven inventory, imports and JNI test output even when the hashes match. The inner ZIP contains one hadoop-native-3.4.2-windows-x64 directory with bin/winutils.exe, bin/hadoop.dll, BUILD_INFO.json, SOURCE_PROVENANCE.json, SHA256SUMS.txt, LICENSE and NOTICE. SHA256SUMS covers all other files. No local execution, DLL loading or installation follows automatically.

Only after separate Gate C approval, propose the directory <isolated-root>\hadoop-native-3.4.2\bin for the reviewed pair. Pin each SHA-256 before use. The scoped Spark launcher would temporarily set HADOOP_HOME to its parent, add bin to the process PATH and include it in the driver JVM's native search path before JVM startup. Preserve Java 21, restore all variables, retain both 4 GiB checks, and validate local checkpoint permissions before a new bounded streaming and restart test.
