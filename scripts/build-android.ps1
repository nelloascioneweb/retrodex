<#
Builds the signed files of a version on Windows: the APK for GitHub and the
.aab for Google Play, both from the commit that is checked out.

  powershell -ExecutionPolicy Bypass -File scripts\build-android.ps1 -Out C:\somewhere [-Only apk|aab] [-Compare old.apk]

The folder needs a short path (C:\rdx-build): the C++ build stops at 260
letters. credentials must be a real folder, not a link (prebuild never ends).
Needs next to app.json (never in git): .env.local, google-services.json (the
notifications), credentials.json and the keystore it names. Nothing is published. With -Compare the certificate must be
the same as the one of an APK already published.
#>
param(
  [Parameter(Mandatory)][string]$Out,
  [ValidateSet('apk', 'aab', 'both')][string]$Only = 'both',
  [string]$Compare
)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot)

function Run([string]$What, [scriptblock]$Command) {
  Write-Host "== $What"
  # Windows PowerShell takes what a program writes on stderr for an error.
  $ErrorActionPreference = 'Continue'
  & $Command
  if ($LASTEXITCODE -ne 0) { throw "$What failed ($LASTEXITCODE)" }
}
function Check([bool]$Ok, [string]$What) {
  if (-not $Ok) { throw "Check failed: $What" }
  Write-Host "ok: $What"
}

foreach ($f in '.env.local', 'credentials.json', 'google-services.json') { Check (Test-Path $f) "$f is here" }
$project = (Get-Content google-services.json -Raw | ConvertFrom-Json).project_info.project_number
Check (-not (git status --porcelain --untracked-files=no)) 'no local changes'
$commit = (git rev-parse HEAD).Trim()
$app = (Get-Content app.json -Raw | ConvertFrom-Json).expo
$version = $app.version
$code = $app.android.versionCode
Write-Host "Retrodex $version ($code) from $commit"

$sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "$env:LOCALAPPDATA\Android\Sdk" }
$tools = Get-ChildItem "$sdk\build-tools" -Directory | Where-Object Name -Match '^\d+(\.\d+)+$' |
  Sort-Object { [version]$_.Name } | Select-Object -Last 1 -ExpandProperty FullName
Check ([bool]$tools) 'Android build tools'
if (-not $env:JAVA_HOME) { $env:JAVA_HOME = "$env:ProgramFiles\Android\Android Studio\jbr" }
$jarsigner = "$env:JAVA_HOME\bin\jarsigner.exe"
$keytool = "$env:JAVA_HOME\bin\keytool.exe"
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path

$key = (Get-Content credentials.json -Raw | ConvertFrom-Json).android.keystore
$store = (Resolve-Path $key.keystorePath).Path
# Through the environment, so that the passwords are on no command line.
$env:CI = "1" # prebuild asks nothing
# Short, and new for each run: see short-paths.gradle.
$env:RDX_CXX_DIR = "$env:SystemDrive\rx$(Get-Random -Maximum 9999)"
$env:RDX_STORE_PASS = $key.keystorePassword
$env:RDX_KEY_PASS = $key.keyPassword

function Fingerprint([string]$Apk) {
  $found = & "$tools\apksigner.bat" verify --print-certs $Apk | Select-String 'certificate SHA-256 digest: ([0-9a-f]+)'
  if (-not $found) { throw "No signature in $Apk" }
  $found[0].Matches[0].Groups[1].Value
}
function Build([string]$Task, [bool]$Play) {
  if ($Play) { $env:RETRODEX_STORE = 'play' } else { Remove-Item Env:RETRODEX_STORE -ErrorAction SilentlyContinue }
  Run "Native project (Play: $Play)" { npx expo prebuild --platform android --clean --no-install }
  Check ((Get-Content android\app\src\main\AndroidManifest.xml -Raw) -match 'expo-channel-name&quot;:&quot;preview&quot;') 'the update channel is "preview"'
  Push-Location android
  try {
    # R8 needs more room than the default.
    # On a computer short of memory a step can fail; what is done is kept, and it goes on from there.
    for ($try = 1; ; $try++) {
      try {
        Run $Task { .\gradlew.bat $Task -I $PSScriptRoot\short-paths.gradle --max-workers=2 '-PreactNativeArchitectures=arm64-v8a' '-Dorg.gradle.jvmargs=-Xmx4g -XX:MaxMetaspaceSize=1g' --no-daemon }
        break
      } catch {
        if ($try -eq 3) { throw }
        Write-Host "$Task stopped (try $try of 3): $_"
      }
    }
  } finally { Pop-Location }
}

try {
  Run 'npm ci' { npm ci }

  if ($Only -ne 'aab') {
    Build 'assembleRelease' $false
    $apk = "$Out\retrodex-$version.apk"
    Run 'zipalign' { & "$tools\zipalign.exe" -f -P 16 4 android\app\build\outputs\apk\release\app-release.apk "$apk" }
    Run 'apksigner' { & "$tools\apksigner.bat" sign --ks $store --ks-key-alias $key.keyAlias --ks-pass env:RDX_STORE_PASS --key-pass env:RDX_KEY_PASS $apk }
    Run 'Signature' { & "$tools\apksigner.bat" verify $apk }
    Run '16 KB pages' { & "$tools\zipalign.exe" -c -P 16 4 $apk }
    $badging = (& "$tools\aapt2.exe" dump badging $apk) -join "`n"
    Check ($badging -match "versionCode='$code' versionName='$([regex]::Escape($version))'") "version $version ($code)"
    Check ($badging -match 'REQUEST_INSTALL_PACKAGES') 'GitHub variant: it can install its updates'
    Check ($badging -match "native-code: 'arm64-v8a'") 'arm64 only'
    Check ((& "$tools\aapt2.exe" dump strings $apk | Out-String) -match "\b$project\b") 'the notifications reach Google'
    if ($Compare) { Check ((Fingerprint $apk) -eq (Fingerprint $Compare)) 'same certificate as the published APK' }
  }

  if ($Only -ne 'apk') {
    Build 'bundleRelease' $true
    $manifest = Get-ChildItem android\app\build\intermediates -Recurse -Filter AndroidManifest.xml |
      Where-Object FullName -Match 'merged_manifests?\\release' | Select-Object -First 1
    Check ([bool]$manifest) 'the merged manifest'
    $text = Get-Content $manifest.FullName -Raw
    foreach ($bad in 'REQUEST_INSTALL_PACKAGES', 'SYSTEM_ALERT_WINDOW', 'UpdateFileProvider') { Check ($text -notmatch $bad) "Play variant: no $bad" }
    Check ($text -match "versionCode=`"$code`"") "version code $code"
    $aab = "$Out\retrodex-$version-play.aab"
    Copy-Item android\app\build\outputs\bundle\release\app-release.aab $aab -Force
    # Gradle signs with the debug key: that signature must go.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::Open($aab, 'Update')
    try {
      @($zip.Entries | Where-Object FullName -Match '^META-INF/[^/]+\.(SF|RSA|DSA|EC|MF)$') | ForEach-Object { $_.Delete() }
    } finally { $zip.Dispose() }
    Run 'jarsigner' { & $jarsigner -sigalg SHA256withRSA -digestalg SHA-256 -keystore $store -storepass:env RDX_STORE_PASS -keypass:env RDX_KEY_PASS $aab $key.keyAlias | Select-Object -Last 3 }
    $sha = ((& $keytool -printcert -jarfile $aab) -match 'SHA256:' | Select-Object -First 1) -replace '.*SHA256:|[:\s]', ''
    $want = if ($Compare) { Fingerprint $Compare } elseif ($apk) { Fingerprint $apk }
    if ($want) { Check ($sha.ToLower() -eq $want) 'the .aab has the same certificate' }
  }

  Write-Host "`nFrom $commit"
  Get-ChildItem $Out -File | Where-Object Name -Like "retrodex-$version*" | ForEach-Object {
    '{0}  {1:N1} MB  {2}' -f (Get-FileHash $_.FullName).Hash.ToLower(), ($_.Length / 1MB), $_.FullName
  }
} finally {
  Remove-Item $env:RDX_CXX_DIR -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item Env:RDX_STORE_PASS, Env:RDX_KEY_PASS, Env:RETRODEX_STORE, Env:RDX_CXX_DIR, Env:CI -ErrorAction SilentlyContinue
}
