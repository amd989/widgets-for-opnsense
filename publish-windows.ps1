<#
.SYNOPSIS
Builds the Microsoft Store upload of the Windows widget provider: one unsigned .msixupload with
an x64 + arm64 bundle in artifacts/windows. The Store signs it; upload it in Partner Center >
the app > Packages.

.DESCRIPTION
The version is Identity Version in src/OPNsenseWidgets.Package/Package.appxmanifest, which has
to end in .0 (the Store requires it) and be higher than the last upload. When HEAD has a v* tag,
the manifest has to match it: v1.0.1 needs 1.0.1.0.

The app was published as a bundle, and the Store won't take loose per-architecture packages
after a bundle, so this keeps the bundle the packaging project is set up for.

.PARAMETER Install
Also install this PC's build for a test run (registers the unpacked package; needs Developer
Mode). Replaces a copy deployed from Visual Studio. Settings and the API key survive: they live
in ~/.opnsense-widgets and Credential Manager.

.PARAMETER Wack
Also install this PC's build and run the Windows App Certification Kit on it (needs an
administrator shell; the report goes to artifacts/windows). The kit needs a properly installed
package, so this signs a copy of the bundle (artifacts/windows/test-signed) with a test
certificate for the package's publisher, trusts that certificate on this PC, and installs the copy.

.EXAMPLE
./publish-windows.ps1 -Install
#>
param(
    [switch]$Install,
    [switch]$Wack
)

$ErrorActionPreference = 'Stop'

$Proj = Join-Path $PSScriptRoot 'src/OPNsenseWidgets.Package'
$Wapproj = Join-Path $Proj 'OPNsenseWidgets.Package.wapproj'
$PackageDir = Join-Path $Proj 'AppPackages'
$Out = Join-Path $PSScriptRoot 'artifacts/windows'
$Archs = @('x64', 'arm64')

[xml]$Manifest = Get-Content (Join-Path $Proj 'Package.appxmanifest')
$Identity = $Manifest.Package.Identity
$Version = $Identity.Version
if ($Version -notmatch '^\d+\.\d+\.\d+\.0$') {
    Write-Error "Package.appxmanifest has version '$Version'; the Store needs major.minor.patch.0."
}

$Tag = git -C $PSScriptRoot describe --tags --exact-match --match 'v*' HEAD 2>$null
if ($LASTEXITCODE -eq 0 -and $Tag -and "$($Tag.Substring(1)).0" -ne $Version) {
    Write-Error "HEAD is tagged $Tag but Package.appxmanifest has $Version."
}

# A WAP project needs Visual Studio's MSBuild; dotnet build can't package it.
$VsWhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
if (-not (Test-Path $VsWhere)) { Write-Error 'No vswhere.exe; install Visual Studio.' }
$MSBuild = & $VsWhere -latest -prerelease -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\MSBuild.exe' |
    Select-Object -First 1
if (-not $MSBuild) { Write-Error 'No MSBuild in Visual Studio.' }

New-Item -ItemType Directory -Force $Out | Out-Null
Add-Type -AssemblyName System.IO.Compression.FileSystem

Write-Host "==> Building $Version for $($Archs -join ' + ')..."
# Stale packages from an earlier build would otherwise be picked up below. The incremental
# build also keeps bin/<arch>/Release/Upload from an earlier version (the arm64 package of
# 1.0.1 came out as 1.0.0.0), so clear the Release output too.
Remove-Item -Recurse -Force $PackageDir -ErrorAction SilentlyContinue
foreach ($Arch in $Archs) {
    Remove-Item -Recurse -Force (Join-Path $Proj "bin/$Arch/Release") -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force (Join-Path $Proj "obj/$Arch/Release") -ErrorAction SilentlyContinue
}

# Release turns on the Store bundle (AppxBundle, StoreUpload) in the wapproj; the platform here
# is only the one MSBuild starts from, AppxBundlePlatforms builds both.
& $MSBuild $Wapproj /restore /m /nologo /v:minimal `
    /p:Configuration=Release /p:Platform=x64 `
    "/p:AppxBundlePlatforms=$($Archs -join '|')" `
    "/p:AppxPackageDir=$PackageDir/" `
    /p:AppxPackageSigningEnabled=false
if ($LASTEXITCODE -ne 0) { Write-Error 'MSBuild failed.' }

$Upload = Get-ChildItem $PackageDir -Filter '*.msixupload' | Select-Object -First 1
if (-not $Upload) { Write-Error "No .msixupload under $PackageDir." }

function Read-Entry($Zip, $Entry) {
    $Reader = New-Object System.IO.StreamReader($Entry.Open())
    try { $Reader.ReadToEnd() } finally { $Reader.Dispose() }
}

# Check what the Store will see: upload > bundle > one package per architecture.
$Zip = [System.IO.Compression.ZipFile]::OpenRead($Upload.FullName)
try {
    $Entry = $Zip.Entries | Where-Object Name -like '*.msixbundle' | Select-Object -First 1
    if (-not $Entry) { Write-Error "$($Upload.Name) has no .msixbundle." }
    $Bundle = Join-Path $Out $Entry.Name
    [System.IO.Compression.ZipFileExtensions]::ExtractToFile($Entry, $Bundle, $true)
} finally { $Zip.Dispose() }

$Zip = [System.IO.Compression.ZipFile]::OpenRead($Bundle)
try {
    foreach ($Arch in $Archs) {
        $Entry = $Zip.Entries | Where-Object Name -like "*_$Arch.msix" | Select-Object -First 1
        if (-not $Entry) { Write-Error "The bundle has no $Arch package." }
        $Msix = Join-Path $Out $Entry.Name
        [System.IO.Compression.ZipFileExtensions]::ExtractToFile($Entry, $Msix, $true)

        $Inner = [System.IO.Compression.ZipFile]::OpenRead($Msix)
        try { [xml]$Built = Read-Entry $Inner ($Inner.GetEntry('AppxManifest.xml')) } finally { $Inner.Dispose() }
        $BuiltIdentity = $Built.Package.Identity
        if ($BuiltIdentity.Version -ne $Version) {
            Write-Error "The $Arch package is version $($BuiltIdentity.Version), expected $Version."
        }
        if ($BuiltIdentity.ProcessorArchitecture -ne $Arch) {
            Write-Error "The $Arch package is for $($BuiltIdentity.ProcessorArchitecture)."
        }
        # Without the widget provider extension the board never lists the widgets.
        if ($Built.OuterXml -notmatch 'com\.microsoft\.windows\.widgets') {
            Write-Error "The $Arch package doesn't declare the widget provider."
        }
        Write-Host "    $Arch ok"
    }
} finally { $Zip.Dispose() }

$Target = Join-Path $Out $Upload.Name
Copy-Item $Upload.FullName $Target -Force
Write-Host "    $Target"

$HostArch = if ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq 'Arm64') { 'arm64' } else { 'x64' }
$Package = Get-ChildItem $Out -Filter "*_$($Version)_$HostArch.msix" | Select-Object -First 1
$Layout = [System.IO.Path]::GetFullPath((Join-Path $Out "layout-$HostArch"))

if ($Wack) {
    $Appcert = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10/App Certification Kit/appcert.exe'
    $IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).
        IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not (Test-Path $Appcert)) {
        Write-Error "No Windows App Certification Kit; it comes with the Windows SDK."
    }
    if (-not $IsAdmin) { Write-Error "The certification kit needs an administrator shell." }
}

if ($Install -or $Wack) {
    Write-Host "==> Installing the $HostArch build for testing..."
    # The provider needs the Windows App Runtime. The Store brings it in for users; here it has to
    # be on the PC already (Visual Studio installs it with the first deploy).
    $Dependency = $Manifest.Package.Dependencies.PackageDependency | Where-Object Name -like 'Microsoft.WindowsAppRuntime.*'
    if ($Dependency -and -not (Get-AppxPackage -Name $Dependency.Name)) {
        Write-Warning "$($Dependency.Name) isn't installed; deploy once from Visual Studio or install the Windows App Runtime."
    }

    # Windows won't register the same version again once its files changed, so remove the old
    # copy first. The board drops the widgets; add them again after.
    Get-Process -Name OPNsenseWidgets -ErrorAction SilentlyContinue | Stop-Process -Force
    $Installed = Get-AppxPackage -Name $Identity.Name
    if ($Installed) { Remove-AppxPackage $Installed.PackageFullName }
    Remove-Item -Recurse -Force $Layout -ErrorAction SilentlyContinue
}

if ($Wack) {
    # The kit can't find a package registered from a folder ("Failed to find the package root
    # path"), so install the real bundle. Windows only installs a signed one: sign a copy with a
    # test certificate for the package's publisher and trust it on this PC. The upload stays unsigned.
    $Cert = Get-ChildItem Cert:\CurrentUser\My |
        Where-Object { $_.Subject -eq $Identity.Publisher -and $_.FriendlyName -eq 'Widgets for OPNsense test signing' -and $_.NotAfter -gt (Get-Date).AddDays(1) } |
        Select-Object -First 1
    if (-not $Cert) {
        Write-Host '    Making a test signing certificate...'
        $Cert = New-SelfSignedCertificate -Type Custom -Subject $Identity.Publisher -KeyUsage DigitalSignature `
            -FriendlyName 'Widgets for OPNsense test signing' -CertStoreLocation Cert:\CurrentUser\My `
            -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}')
    }
    if (-not (Get-ChildItem Cert:\LocalMachine\TrustedPeople | Where-Object Thumbprint -eq $Cert.Thumbprint)) {
        $Cer = Join-Path ([IO.Path]::GetTempPath()) 'opnsense-widgets-test-signing.cer'
        Export-Certificate -Cert $Cert -FilePath $Cer | Out-Null
        Import-Certificate -FilePath $Cer -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null
        Remove-Item $Cer
    }

    $SignTool = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\x64\signtool.exe" |
        Sort-Object { [version]$_.Directory.Parent.Name } -Descending | Select-Object -First 1
    if (-not $SignTool) { Write-Error 'No signtool.exe; it comes with the Windows SDK.' }
    $Signed = Join-Path $Out "test-signed/$(Split-Path $Bundle -Leaf)"
    New-Item -ItemType Directory -Force (Split-Path $Signed) | Out-Null
    Copy-Item $Bundle $Signed -Force
    & $SignTool.FullName sign /q /fd SHA256 /sha1 $Cert.Thumbprint $Signed
    if ($LASTEXITCODE -ne 0) { Write-Error 'signtool failed.' }
    Add-AppxPackage -Path $Signed -ForceApplicationShutdown
}
elseif ($Install) {
    # Register the unpacked .msix, not the build folder: packaging pulls in files the build
    # folder doesn't have. No signing needed, but needs Developer Mode.
    [System.IO.Compression.ZipFile]::ExtractToDirectory($Package.FullName, $Layout)
    Add-AppxPackage -Register (Join-Path $Layout 'AppxManifest.xml') -ForceApplicationShutdown
}

if ($Install -or $Wack) {
    Write-Host "    Installed. Open the Widget Board (Win+W) and add the widgets again. Remove with: Get-AppxPackage $($Identity.Name) | Remove-AppxPackage"
}

if ($Wack) {
    $FullName = (Get-AppxPackage -Name $Identity.Name).PackageFullName
    $Report = Join-Path $Out "wack-$HostArch.xml"
    Write-Host "==> Certification kit on $FullName (takes a few minutes)..."
    # The kit won't overwrite a report, and reading the old one would give the last run's result.
    Remove-Item $Report -ErrorAction SilentlyContinue
    & $Appcert reset | Out-Null
    & $Appcert test -packagefullname $FullName -reportoutputpath $Report
    if (-not (Test-Path $Report)) { Write-Error "The certification kit didn't write a report (exit code $LASTEXITCODE)." }
    [xml]$Result = Get-Content $Report
    $Overall = $Result.REPORT.OVERALL_RESULT
    Write-Host "    $Overall ($Report)"
    if ($Overall -eq 'FAIL') { Write-Error "The certification kit reported failures; see $Report." }
}

Write-Host "==> Done: $Version in $Out"
