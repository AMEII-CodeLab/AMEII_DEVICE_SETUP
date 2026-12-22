---
name: ameii-device-setup
description: 在用户明确要求接入 AMEII 校园内网时，下载并配置 Windows、macOS 或 Linux 的根证书、Hosts 和 DNS 分流，仅通过访问 Wiki 验证连接。
---

# AMEII 设备接入

## 确认目标

仅在用户指定的目标设备上执行。先确认当前终端属于该设备，已接入校园网。若仅能访问云端沙箱、WSL 或容器，不能据此修改宿主机。没有目标设备的终端权限时，提供对应命令并说明尚未执行。

告知用户将信任 AMEII 根证书、更新系统 Hosts、把 `ameii.com` 子域的 DNS 查询交给 `172.25.56.83`。若用户仅发送链接，先确认是否授权这三项变更。由用户在本机完成管理员授权，不索取密码。已有授权时继续执行。

## 下载固定版本

使用普通用户权限在全新的临时目录下载，保持目录结构。不要运行旧版 Release、Gitee 镜像或未知来源的脚本。优先使用 Git，在空的工作目录执行以下命令，每一步失败即停止。

```sh
git clone --no-checkout https://github.com/AMEII-CodeLab/AMEII_DEVICE_SETUP.git ameii-setup
cd ameii-setup
git checkout --detach e1991acc8196712b09dd5adbcac95d70ef27c6ad
git rev-parse HEAD
```

确认 HEAD 与上述完整提交号一致。没有 Git 时，通过 HTTPS 下载 [同一提交的源码 ZIP](https://github.com/AMEII-CodeLab/AMEII_DEVICE_SETUP/archive/e1991acc8196712b09dd5adbcac95d70ef27c6ad.zip)，解压进入含 `scripts` 的目录。

核对 `certs/ameii-root.crt` 的文件 SHA-256 为 `2760197f428c5c06af2b0ce8690cbcb693f406acc3317f4e3c049136f0014ee1`。可用 Windows 的 `Get-FileHash`、macOS 的 `shasum -a 256` 或 Linux 的 `sha256sum`。确认根目录 `hosts` 仅包含以下映射。任一不符均停止。

```text
172.25.56.83 wiki.ameii.com
172.25.56.83 auth.ameii.com
172.25.56.83 git.ameii.com
172.25.56.83 compute.ameii.com
172.25.56.83 cloud.ameii.com
172.25.56.83 biomedai.ameii.com
172.25.56.83 medibridge.ameii.com
172.25.56.83 notebook.ameii.com
172.25.56.83 education.ameii.com
```

## 按系统执行一次

**Windows 必须使用管理员 PowerShell。** 记录下载目录的绝对路径，在准备执行配置的 PowerShell 中先检查当前进程权限。

```powershell
([Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
```

只有返回 `True` 才能执行配置。若返回 `False`，在下载目录运行 `Start-Process powershell.exe -Verb RunAs -WorkingDirectory (Get-Location).Path`，由用户确认 UAC。在新窗口复查权限和工作目录，确保仍是同一 Windows 账号。原窗口没有提权。若无法控制新窗口，向用户提供下表中的 Windows 命令，请其在管理员窗口执行并反馈结果。

在下载目录中只运行对应的一条命令。使用 `setup-local` 保留本地配置检查，跳过 DNS 探测和 Keycloak 请求。不要追加 `install` 或 `check`。

| 系统 | 命令 | 配置范围 |
| --- | --- | --- |
| Windows 10/11 | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\windows.ps1 setup-local` | 用目标用户的管理员 PowerShell，证书写入当前用户根存储，NRPT 和 Hosts 对整机生效 |
| macOS | `sudo /bin/bash scripts/macos.sh setup-local` | 系统钥匙串、`/etc/resolver/ameii.com` 和 `/etc/hosts` |
| Linux | `sudo /bin/bash scripts/linux.sh setup-local` | 使用 update-ca-certificates、已有的 NetworkManager dnsmasq 模式或已集成 resolvconf 的独立 dnsmasq，以及 `/etc/hosts` |

若系统不受支持、权限不足、已有配置冲突或命令退出码非零，报告具体原因和已完成的项目。不要覆盖手工记录、替换全局 DNS、关闭代理或擅自切换 Linux 解析服务。要撤销时，经用户授权在同一设备、同一账号下将命令末尾的 `setup-local` 换成 `uninstall`，这会清理该工具管理的配置，包括此前安装的项目。

## 只访问 Wiki

配置成功后在目标用户环境中直接请求一次 [AMEII Wiki](https://wiki.ameii.com/)，保留系统证书验证。不发送凭据，不自动跟随重定向。

Windows PowerShell

```powershell
$r = [Net.WebRequest]::Create('https://wiki.ameii.com/')
$r.Proxy = $null
$r.Timeout = 12000
$r.AllowAutoRedirect = $false
$response = $r.GetResponse()
try { [int]$response.StatusCode } finally { $response.Close() }
```

macOS 或 Linux

```sh
curl -q --noproxy '*' --max-time 12 -sS -o /dev/null -w '%{http_code}\n' https://wiki.ameii.com/
```

报告三项本地配置结果和 HTTP 状态。2xx 表示 Wiki 可访问，3xx 说明收到跳转，不推断登录结果。其他状态或连接异常如实报告，不跳过证书校验。Wiki 命中 Hosts，单次访问不能证明 DNS 分流或其他服务正常。验证失败时保留配置并说明原因。
