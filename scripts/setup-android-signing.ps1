<#
.SYNOPSIS
  Securely sets up permanent Android release signing for My Bike (oneclicksolutiononline-max/bike).
  - Creates a permanent PKCS12 RSA-2048 keystore OUTSIDE the Git repository if one does not exist.
  - Saves a timestamped backup copy in %USERPROFILE%\.mybike-signing\backups\.
  - Prints ONLY public SHA-1 / SHA-256 certificate fingerprints (for MAPS_API_KEY restriction).
  - Uploads all 4 Android signing secrets to GitHub Actions via stdin (never CLI args or stdout).
  - Optionally sets MAPS_API_KEY securely (masked input; press Enter to skip).
  - Never stores passwords, private keys, or Base64 plaintext files on disk or in Git.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Repo = 'oneclicksolutiononline-max/bike'
$KeyDir = Join-Path $env:USERPROFILE '.mybike-signing'
$BackupDir = Join-Path $KeyDir 'backups'
$KeystorePath = Join-Path $KeyDir 'mybike-release.jks'
$KeyAlias = 'mybike'

function Find-Keytool {
    $cmd = Get-Command keytool -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $candidates = @(
        $(if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin\keytool.exe' }),
        'C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe',
        'C:\Program Files\Eclipse Adoptium\jdk-17*\bin\keytool.exe',
        'C:\Program Files\Eclipse Adoptium\jdk-21*\bin\keytool.exe',
        'C:\Program Files\Java\jdk*\bin\keytool.exe'
    )
    foreach ($pattern in $candidates) {
        if (-not $pattern) { continue }
        $match = Get-Item $pattern -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($match) { return $match.FullName }
    }
    throw 'keytool.exe not found. Install OpenJDK 17+ or Android Studio first.'
}

function ConvertFrom-SecureStringPlain([Security.SecureString]$Sec) {
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Sec)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Set-GhSecretFromStdin([string]$Name, [string]$Value, [string]$TargetRepo) {
    $ghPath = (Get-Command gh -ErrorAction Stop).Source
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $ghPath
    $psi.Arguments = "secret set $Name -R $TargetRepo"
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true

    $proc = [System.Diagnostics.Process]::Start($psi)
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $bytes = $utf8NoBom.GetBytes($Value)
    $proc.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
    $proc.StandardInput.BaseStream.Flush()
    $proc.StandardInput.Close()
    $stderr = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()
    if ($proc.ExitCode -ne 0) {
        throw "Failed to set GitHub secret '$Name' (exit $($proc.ExitCode)): $stderr"
    }
}

$storePassPlain = $null
$keyPassPlain = $null
$keystoreB64 = $null
$mapsKeyPlain = $null

try {
    Write-Host '=== My Bike Permanent Android Signing Setup ===' -ForegroundColor Cyan

    # 1. Verify prerequisites
    $keytool = Find-Keytool
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
        throw 'GitHub CLI (gh) not found. Install from https://cli.github.com/ and run: gh auth login'
    }
    gh auth status | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'GitHub CLI is not authenticated. Run: gh auth login'
    }

    # 2. Ensure signing folder exists outside Git
    New-Item -ItemType Directory -Force -Path $KeyDir, $BackupDir | Out-Null

    # 3. Ask for alias & passwords securely (hidden input)
    $aliasInput = Read-Host "Key alias [$KeyAlias]"
    if (-not [string]::IsNullOrWhiteSpace($aliasInput)) {
        $KeyAlias = $aliasInput.Trim()
    }

    $storeSec = Read-Host 'Enter keystore password (min 6 chars, hidden)' -AsSecureString
    $storePassPlain = ConvertFrom-SecureStringPlain $storeSec
    if ($storePassPlain.Length -lt 6) {
        throw 'Keystore password must be at least 6 characters.'
    }

    $exists = Test-Path $KeystorePath
    if (-not $exists) {
        $storeConfirmSec = Read-Host 'Confirm keystore password (hidden)' -AsSecureString
        $storeConfirmPlain = ConvertFrom-SecureStringPlain $storeConfirmSec
        if ($storePassPlain -ne $storeConfirmPlain) {
            throw 'Keystore passwords did not match.'
        }
        $storeConfirmPlain = $null

        $samePass = Read-Host 'Use the same password for the key alias? [Y/n]'
        if ($samePass -match '^[nN]') {
            $keySec = Read-Host 'Enter key password (min 6 chars, hidden)' -AsSecureString
            $keyPassPlain = ConvertFrom-SecureStringPlain $keySec
            if ($keyPassPlain.Length -lt 6) {
                throw 'Key password must be at least 6 characters.'
            }
        } else {
            $keyPassPlain = $storePassPlain
        }

        $env:MB_KS_PASS = $storePassPlain
        $env:MB_KEY_PASS = $keyPassPlain
        Write-Host "Generating permanent PKCS12 keystore at: $KeystorePath" -ForegroundColor Yellow
        & $keytool -genkeypair -noprompt `
            -keystore $KeystorePath `
            -storetype PKCS12 `
            -keyalg RSA -keysize 2048 -validity 10000 `
            -alias $KeyAlias `
            -dname 'CN=My Bike, OU=Mobile, O=OneClickSolution, L=Pune, ST=Maharashtra, C=IN' `
            -storepass:env MB_KS_PASS `
            -keypass:env MB_KEY_PASS
        if ($LASTEXITCODE -ne 0) {
            throw 'keytool failed to generate the keystore.'
        }
        Write-Host 'Keystore created successfully.' -ForegroundColor Green
    } else {
        Write-Host "Existing keystore found at: $KeystorePath (reusing safely)" -ForegroundColor Green
        $samePass = Read-Host 'Is the key alias password the same as keystore password? [Y/n]'
        if ($samePass -match '^[nN]') {
            $keySec = Read-Host 'Enter key password (hidden)' -AsSecureString
            $keyPassPlain = ConvertFrom-SecureStringPlain $keySec
        } else {
            $keyPassPlain = $storePassPlain
        }
        $env:MB_KS_PASS = $storePassPlain
        $env:MB_KEY_PASS = $keyPassPlain
    }

    # 4. Restrict Windows ACL on keystore directory to current user only
    try {
        icacls $KeyDir /inheritance:r /grant:r "$($env:USERNAME):(OI)(CI)F" | Out-Null
    } catch {
        Write-Warning 'Could not tighten folder ACL automatically; keep this folder private.'
    }

    # 5. Create timestamped backup OUTSIDE Git
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backupPath = Join-Path $BackupDir "mybike-release-$stamp.jks"
    Copy-Item -Path $KeystorePath -Destination $backupPath -Force
    Write-Host "Backup saved at: $backupPath" -ForegroundColor Green
    Write-Host 'IMPORTANT: Copy this backup to a USB drive or encrypted cloud/password manager.' -ForegroundColor Yellow

    # 6. Verify keystore opens & print ONLY public certificate fingerprints
    Write-Host ''
    Write-Host 'Public Certificate Fingerprints (safe for Google Cloud Maps restriction):' -ForegroundColor Cyan
    $certOut = & $keytool -list -v -keystore $KeystorePath -alias $KeyAlias -storepass:env MB_KS_PASS 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw 'Failed to open keystore with the provided password/alias.'
    }
    $certOut | Select-String -Pattern 'Owner:|Valid from:|SHA1:|SHA256:' | ForEach-Object {
        Write-Host "  $($_.Line.Trim())"
    }

    # 7. Upload 4 required Android signing secrets to GitHub Actions via stdin
    Write-Host ''
    Write-Host "Uploading 4 Android signing secrets to GitHub repo ($Repo)..." -ForegroundColor Cyan
    $keystoreB64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($KeystorePath))
    Set-GhSecretFromStdin 'ANDROID_KEYSTORE_BASE64' $keystoreB64 $Repo
    Set-GhSecretFromStdin 'ANDROID_KEYSTORE_PASSWORD' $storePassPlain $Repo
    Set-GhSecretFromStdin 'ANDROID_KEY_ALIAS' $KeyAlias $Repo
    Set-GhSecretFromStdin 'ANDROID_KEY_PASSWORD' $keyPassPlain $Repo
    Write-Host 'All 4 Android signing secrets configured.' -ForegroundColor Green

    # 8. Optional MAPS_API_KEY configuration (masked input)
    Write-Host ''
    $mapsSec = Read-Host 'Optional: Paste Android MAPS_API_KEY (hidden, press Enter to skip)' -AsSecureString
    $mapsKeyPlain = ConvertFrom-SecureStringPlain $mapsSec
    if (-not [string]::IsNullOrWhiteSpace($mapsKeyPlain)) {
        Set-GhSecretFromStdin 'MAPS_API_KEY' $mapsKeyPlain.Trim() $Repo
        Write-Host 'MAPS_API_KEY secret configured.' -ForegroundColor Green
    } else {
        Write-Host 'Skipped MAPS_API_KEY for now (you can set it anytime later).' -ForegroundColor Yellow
    }

    # 9. Verify secret names exist (never prints values)
    Write-Host ''
    Write-Host 'Configured GitHub Actions secrets:' -ForegroundColor Cyan
    gh secret list -R $Repo

    Write-Host ''
    Write-Host 'DONE! You can now tell the assistant: "Secrets configured"' -ForegroundColor Green
} finally {
    Remove-Item Env:MB_KS_PASS -ErrorAction SilentlyContinue
    Remove-Item Env:MB_KEY_PASS -ErrorAction SilentlyContinue
    $storePassPlain = $null
    $keyPassPlain = $null
    $keystoreB64 = $null
    $mapsKeyPlain = $null
    [System.GC]::Collect()
}
