# Signs a Store package with a new certificate that only this machine trusts. For tests.
param([Parameter(Mandatory)][string]$Package)
$ErrorActionPreference = 'Stop'
[xml]$manifest = Get-Content app/windows/store/AppxManifest.xml
$certificate = New-SelfSignedCertificate -Type CodeSigningCert -Subject $manifest.Package.Identity.Publisher -CertStoreLocation Cert:\CurrentUser\My
Export-Certificate -Cert $certificate -FilePath "$env:RUNNER_TEMP\test.cer" | Out-Null
Import-Certificate -FilePath "$env:RUNNER_TEMP\test.cer" -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null
$signtool = Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin\10.*\x64\signtool.exe' | Select-Object -Last 1
& $signtool sign /fd SHA256 /sha1 $certificate.Thumbprint $Package
if ($LASTEXITCODE) { exit 1 }
