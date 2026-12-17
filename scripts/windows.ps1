[CmdletBinding()]
param([ValidateSet('setup-local', 'install', 'check', 'uninstall', 'menu', 'dns', 'cert', 'hosts')][string]$Action = 'menu')

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$CampusDns = '172.25.56.83'
$Namespace = '.ameii.com'
$Probe = 'dns-probe-7f39a.ameii.com'
$Issuer = 'https://auth.ameii.com/realms/ameii_user'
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
    $discovery = Get-CampusDiscovery
    if ($discovery.issuer -cne $Issuer) { throw 'Unexpected Keycloak OIDC issuer.' }
    Write-Host "HTTPS OK: $Issuer"
}

function Get-CampusDiscovery {
    $uri = "$Issuer/.well-known/openid-configuration"
    $protocol = [Net.ServicePointManager]::SecurityProtocol
    $response = $null
    $reader = $null
    try {
        # Keep OS defaults on modern systems. Older Windows PowerShell may only offer TLS 1.0.
        if ([int]$protocol -ne 0 -and !($protocol -band [Net.SecurityProtocolType]::Tls12)) {
            [Net.ServicePointManager]::SecurityProtocol = $protocol -bor [Net.SecurityProtocolType]::Tls12
        }
        $request = [Net.HttpWebRequest]::Create($uri)
        $request.Proxy = $null
        $request.Timeout = 12000
        $request.ReadWriteTimeout = 12000
        $request.AllowAutoRedirect = $false
        $response = $request.GetResponse()
        if ([int]$response.StatusCode -ne 200) { throw "HTTP $([int]$response.StatusCode)" }
        $reader = [IO.StreamReader]::new($response.GetResponseStream())
        return (ConvertFrom-Json -InputObject $reader.ReadToEnd())
    } catch {
        $detail = $_.Exception.GetBaseException().Message
        throw "内网 HTTPS 直连验证失败 ($uri)。$detail 请检查校园网、代理/TUN、系统时间和根证书信任。"
    } finally {
        if ($reader) { $reader.Dispose() }
        if ($response) { $response.Dispose() }
        if ([Net.ServicePointManager]::SecurityProtocol -ne $protocol) {
            [Net.ServicePointManager]::SecurityProtocol = $protocol
        }
    }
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

function Sync-CampusHosts([string]$Mode) {
    $path = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
    $names = @()
    $pattern = '^([a-z0-9-]+\.)+ameii\.com$'
    if ($Mode -ne 'uninstall') {
        foreach ($line in Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\hosts')) {
            $fields = $line.Trim() -split '\s+'
            if ($fields.Count -ne 2 -or $fields[0] -ne $CampusDns -or $fields[1] -cnotmatch $pattern) {
                throw "Invalid hosts entry: $line"
            }
            if ($names -notcontains $fields[1]) { $names += $fields[1] }
        }
        if (!$names.Count) { throw 'Empty hosts file' }
    }

    # Round-trip existing bytes, including comments in local encodings.
    $encoding = [Text.Encoding]::GetEncoding(28591)
    $original = $encoding.GetString([IO.File]::ReadAllBytes($path))
    if ($original.Contains([char]0)) { throw 'Unsupported hosts encoding' }
    $result = [Text.StringBuilder]::new()
    $seen = @{}
    foreach ($line in ($original -split '(?<=\n)')) {
        $fields = (($line -split '#', 2)[0].Trim() -split '\s+')
        if ($fields.Count -eq 2 -and $fields[1] -cmatch $pattern -and
            $line.TrimEnd("`r`n") -ceq "$CampusDns $($fields[1]) # AMEII Device Setup" -and
            $names -notcontains $fields[1]) { continue }
        foreach ($aliasName in ($fields | Select-Object -Skip 1)) {
            $name = $aliasName.TrimEnd('.')
            if ($names -notcontains $name) { continue }
            if ($fields[0] -ne $CampusDns) { throw "Conflicting hosts entry: $name" }
            $seen[$name] = $true
        }
        [void]$result.Append($line)
    }
    foreach ($name in $names) {
        if ($seen.ContainsKey($name)) { continue }
        if ($result.Length -and $result[$result.Length-1] -ne "`n") { [void]$result.AppendLine() }
        [void]$result.AppendLine("$CampusDns $name # AMEII Device Setup")
    }
    if ($Mode -eq 'check') { return $original -ceq $result.ToString() }
    if ($original -cne $result.ToString()) {
        $tmp = "$path.$([guid]::NewGuid()).tmp"
        try {
            [IO.File]::WriteAllBytes($tmp, $encoding.GetBytes($result.ToString()))
            [IO.File]::Replace($tmp, $path, "$tmp.bak")
            Remove-Item -LiteralPath "$tmp.bak" -ErrorAction SilentlyContinue
        } finally {
            Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
        }
    }
}

if ($Action -eq 'check') {
    Assert-CampusAccess
    return
}

function Invoke-Setup([string]$Action) {
    Assert-Administrator
    if ($Action -eq 'hosts') { Sync-CampusHosts install; return }
    $rules = @()
    if ($Action -ne 'cert') { $rules = @(Get-CampusRules) }
    if ($Action -eq 'uninstall') {
        foreach ($rule in $rules) {
            if ($rule.Comment -eq $RuleMarker -and (Test-CampusRule $rule)) {
                Remove-DnsClientNrptRule -Name $rule.Name -Confirm:$false
            }
        }
        Remove-ManagedCertificate
        Sync-CampusHosts uninstall
        Clear-DnsClientCache
        Write-Host 'Managed AMEII settings removed. Existing or modified settings were preserved.'
        return
    }

    if ($Action -ne 'dns' -and (Get-FileHash -LiteralPath $CertPath -Algorithm SHA256).Hash -cne $CertFileHash) {
        throw 'Root CA file SHA-256 mismatch.'
    }
    foreach ($rule in $rules) {
        if (-not (Test-CampusRule $rule)) { throw 'An existing NRPT rule for .ameii.com conflicts with this setup.' }
    }
    if ($Action -in @('install', 'dns')) { Assert-CampusDns -Direct }

    $newRule = $null
    $newCert = $false
    try {
        if ($Action -ne 'dns' -and -not (Test-Path "Cert:\CurrentUser\Root\$Thumbprint") -and
            -not (Test-Path "Cert:\LocalMachine\Root\$Thumbprint")) {
            if (-not (Test-Path -LiteralPath $TrustState)) { New-Item -Path $TrustState -Force | Out-Null }
            New-ItemProperty -LiteralPath $TrustState -Name $Thumbprint -Value 1 -PropertyType DWord -Force | Out-Null
            $newCert = $true
            Import-Certificate -FilePath $CertPath -CertStoreLocation 'Cert:\CurrentUser\Root' | Out-Null
        }
        if ($Action -eq 'cert') { return }
        if ($rules.Count -eq 0) {
            $newRule = Add-DnsClientNrptRule -Namespace $Namespace -NameServers $CampusDns `
                -DisplayName 'AMEII Campus DNS' -Comment $RuleMarker -PassThru
        }
        Clear-DnsClientCache
        if ($Action -eq 'dns') { Assert-CampusDns; return }
        if ($Action -eq 'install') { Assert-CampusAccess }
        Sync-CampusHosts install
    } catch {
        $installError = $_
        Write-Warning "配置失败。$installError"
        if ($null -ne $newRule) {
            Write-Host '正在撤销本次新增的 DNS 分流规则。'
            try { Remove-DnsClientNrptRule -Name $newRule.Name -Force -Confirm:$false }
            catch { Write-Warning "DNS 回滚失败。$_" }
        }
        if ($newCert) {
            Write-Host '正在撤销本次新增的根证书。'
            try { Remove-ManagedCertificate }
            catch { Write-Warning "证书回滚失败。$_" }
        }
        if ($Action -ne 'cert') {
            try { Clear-DnsClientCache }
            catch { Write-Warning "清理 DNS 缓存失败。$_" }
        }
        throw $installError
    }

}

function Show-LocalStatus([string]$Selected) {
    $ok = $true
    foreach ($item in 'dns', 'cert', 'hosts') {
        try {
            switch ($item) {
                dns {
                    $rules = @(Get-CampusRules)
                    if (!$rules.Count) { throw '未找到 AMEII 分流规则' }
                    foreach ($rule in $rules) {
                        if (!(Test-CampusRule $rule)) { throw '已有分流规则冲突' }
                    }
                    Write-Host '  DNS    已配置'
                }
                cert {
                    if (!(Test-Path "Cert:\CurrentUser\Root\$Thumbprint") -and
                        !(Test-Path "Cert:\LocalMachine\Root\$Thumbprint")) {
                        throw '未找到受信任的 AMEII 根证书'
                    }
                    Write-Host '  证书   已在受信任的根证书存储中'
                }
                hosts {
                    if (!(Sync-CampusHosts check)) { throw '映射缺失或需要同步' }
                    Write-Host '  Hosts  映射正确'
                }
            }
        } catch {
            Write-Host "  $item   未就绪，$_" -ForegroundColor Yellow
            if ($Selected -in @('install', 'setup-local', $item)) { $ok = $false }
        }
    }
    return $ok
}

if ($Action -eq 'uninstall') { Invoke-Setup $Action; return }
Write-Host '欢迎使用 AMEII 设备接入助手' -ForegroundColor Cyan
Write-Host '本地配置检查'
$null = Show-LocalStatus initial
while ($Action -eq 'menu') {
    Write-Host '1) 一键全部配置    2) 单项配置    3) 退出脚本'
    $choice = Read-Host '请选择 [1-3]'
    if ($null -eq $choice) { return }
    switch ($choice) {
        '1' { $Action = 'install' }
        '2' {
            Write-Host '1) DNS    2) 证书    3) Hosts    4) 返回'
            switch (Read-Host '请选择 [1-4]') {
                '1' { $Action = 'dns' }
                '2' { $Action = 'cert' }
                '3' { $Action = 'hosts' }
                '4' { }
                default { Write-Host '输入无效，请重新选择。' }
            }
        }
        '3' { Write-Host '已退出，未修改配置。'; return }
        default { Write-Host '输入无效，请重新选择。' }
    }
}
try {
    Invoke-Setup $Action
} catch {
    Write-Warning "所选配置未完成，请根据提示处理后重试。$_"
    throw
} finally {
    Write-Host '本地配置复查'
    $ok = Show-LocalStatus $Action
}
if (!$ok) { throw '所选配置未通过复查，请检查上方提示。' }
if ($Action -eq 'install') { Write-Host '全部配置完成，DNS 和 HTTPS 验证通过。' }
elseif ($Action -eq 'setup-local') { Write-Host '本地配置完成，请访问 https://wiki.ameii.com 验证连接。' }
else { Write-Host '所选项目已通过复查。可运行 check 验证完整连接。' }
