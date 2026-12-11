[CmdletBinding()]
param([ValidateSet('install', 'check', 'uninstall')][string]$Action = 'check')

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$CampusDns = '172.25.56.83'
$Namespace = '.ameii.com'
$Probe = 'dns-probe-7f39a.ameii.com'
$Issuer = 'https://auth.ameii.com/realms/medibridge'
$RuleMarker = 'Managed by AMEII Device Setup (AMEII-CodeLab)'
$TrustState = 'HKCU:\Software\AMEII\DeviceSetup'
$CertPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'certs\ameii-root.crt'
$CertFileHash = '2760197F428C5C06AF2B0CE8690CBCB693F406ACC3317F4E3C049136F0014EE1'
$Thumbprint = '8D1F65A6DC9A18DDB7ED630B19D05B0A85CF5F59'

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run this command in an Administrator PowerShell under the account that will use AMEII services.'
    }
}

function Assert-CampusDns([switch]$Direct) {
    $query = @{ Type = 'A'; DnsOnly = $true; NoHostsFile = $true; QuickTimeout = $true }
    if ($Direct) { $query.Server = $CampusDns }
    foreach ($hostname in @($Probe, 'auth.ameii.com', 'wiki.ameii.com')) {
        $addresses = @(Resolve-DnsName -Name $hostname @query | Where-Object Type -eq A | Select-Object -ExpandProperty IPAddress -Unique)
        if ($addresses.Count -ne 1 -or $addresses[0] -ne $CampusDns) {
            throw "DNS for $hostname returned '$($addresses -join ', ')', expected $CampusDns. Check the campus connection and proxy/TUN DNS settings."
        }
        Write-Host "$hostname -> $CampusDns"
    }
}

function Assert-CampusAccess {
    Assert-CampusDns -Direct
    Assert-CampusDns
    $discovery = Invoke-RestMethod -Uri "$Issuer/.well-known/openid-configuration" -TimeoutSec 12
    if ($discovery.issuer -cne $Issuer) { throw 'Unexpected Keycloak OIDC issuer.' }
    Write-Host "HTTPS OK: $Issuer"
}

function Get-CampusRules {
    Get-DnsClientNrptRule | Where-Object { $_.Namespace -contains $Namespace }
}

function Test-CampusRule($Rule) {
    @($Rule.Namespace).Count -eq 1 -and (@($Rule.NameServers) -join ',') -eq $CampusDns
}

function Remove-ManagedCertificate {
    $state = Get-ItemProperty -LiteralPath $TrustState -Name $Thumbprint -ErrorAction SilentlyContinue
    if ($null -ne $state) {
        $entry = "Cert:\CurrentUser\Root\$Thumbprint"
        if (Test-Path -LiteralPath $entry) { Remove-Item -LiteralPath $entry }
        Remove-ItemProperty -LiteralPath $TrustState -Name $Thumbprint
    }
}

if ($Action -eq 'check') {
    Assert-CampusAccess
    return
}

Assert-Administrator
$rules = @(Get-CampusRules)
if ($Action -eq 'uninstall') {
    foreach ($rule in $rules) {
        if ($rule.Comment -eq $RuleMarker -and (Test-CampusRule $rule)) {
            Remove-DnsClientNrptRule -Name $rule.Name -Confirm:$false
        }
    }
    Remove-ManagedCertificate
    Clear-DnsClientCache
    Write-Host 'Managed AMEII settings removed. Existing or modified settings were preserved.'
    return
}

if ((Get-FileHash -LiteralPath $CertPath -Algorithm SHA256).Hash -cne $CertFileHash) {
    throw 'Root CA file SHA-256 mismatch.'
}
foreach ($rule in $rules) {
    if (-not (Test-CampusRule $rule)) { throw 'An existing NRPT rule for .ameii.com conflicts with this setup.' }
}
Assert-CampusDns -Direct

$newRule = $null
$newCert = $false
try {
    if (-not (Test-Path "Cert:\CurrentUser\Root\$Thumbprint") -and
        -not (Test-Path "Cert:\LocalMachine\Root\$Thumbprint")) {
        if (-not (Test-Path -LiteralPath $TrustState)) { New-Item -Path $TrustState -Force | Out-Null }
        New-ItemProperty -LiteralPath $TrustState -Name $Thumbprint -Value 1 -PropertyType DWord -Force | Out-Null
        $newCert = $true
        Import-Certificate -FilePath $CertPath -CertStoreLocation 'Cert:\CurrentUser\Root' | Out-Null
    }
    if ($rules.Count -eq 0) {
        $newRule = Add-DnsClientNrptRule -Namespace $Namespace -NameServers $CampusDns `
            -DisplayName 'AMEII Campus DNS' -Comment $RuleMarker -PassThru
    }
    Clear-DnsClientCache
    Assert-CampusAccess
} catch {
    $installError = $_
    try {
        if ($null -ne $newRule) { Remove-DnsClientNrptRule -Name $newRule.Name -Confirm:$false }
        if ($newCert) { Remove-ManagedCertificate }
        Clear-DnsClientCache
    } catch {
        Write-Warning "Automatic rollback failed: $_. Run uninstall to retry."
    }
    throw $installError
}

Write-Host 'AMEII DNS and CA are ready.'
