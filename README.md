# AMEII 设备接入

为校园网成员配置 AMEII 的内部 HTTPS 和 DNS 分流。`ameii.com` 及其子域使用校园入口 `172.25.56.83` 的 DNS 服务，已有公网记录仍由该服务按公网优先规则解析。其他域名继续使用设备原来的 DNS。

| 系统 | 支持范围 |
| --- | --- |
| Windows | Windows 10/11，使用 PowerShell、NRPT 和当前用户证书存储。通过同一 Windows 账号打开管理员 PowerShell。 |
| macOS | 使用系统钥匙串和 `/etc/resolver/ameii.com`，安装时用 `sudo`。 |
| Linux | `v0.1.0` 支持已启用 dnsmasq 模式的 NetworkManager。仓库版另支持已与 `resolvconf` 集成的独立 dnsmasq。两种方式都要求 `update-ca-certificates`。 |

先连接校园网。安装需要管理员权限。macOS 和 Linux 需要 `dig`、`curl`、`openssl` 和 `unzip`。Ubuntu 可用 `sudo apt install dnsutils curl openssl unzip` 安装这些命令。若代理启用了 TUN 或 Fake-IP，请先确保它把 `ameii.com` 的 DNS 请求送往校园 DNS。

## 一行安装

以下命令会下载 `v0.1.1` 的发布包，核对固定 SHA-256 后解包并启动安装。复制前请通过协会发布渠道核对发布地址和 SHA-256。校园网访问不到 GitHub 时，可在能访问 GitHub 的网络下载并校验发布包，再到校园网运行解包后的脚本。

**Windows 管理员 PowerShell**

```powershell
$ErrorActionPreference='Stop'; $d=Join-Path ([IO.Path]::GetTempPath()) ('ameii-setup-'+[guid]::NewGuid()); New-Item -ItemType Directory -Path $d | Out-Null; $z=Join-Path $d 'setup.zip'; Invoke-WebRequest -UseBasicParsing 'https://github.com/AMEII-CodeLab/AMEII_DEVICE_SETUP/releases/download/v0.1.1/ameii-device-setup.zip' -OutFile $z; if ((Get-FileHash -Algorithm SHA256 -LiteralPath $z).Hash -ne '109132fab066ee2565933795f6ab7f4504c9b68fbd1d30302ff21067170c0e04') { throw 'AMEII release SHA-256 mismatch' }; Expand-Archive -LiteralPath $z -DestinationPath $d; powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $d 'scripts\windows.ps1') install; if ($LASTEXITCODE -ne 0) { throw 'AMEII setup failed' }
```

Windows 安装命令的执行策略参数只作用于启动已校验脚本的子进程。设备由组织管理时，仍需遵守生效的组策略。

**macOS 或 Linux 终端**

```bash
d=$(mktemp -d) && curl -fLsS --proto '=https' --proto-redir '=https' 'https://github.com/AMEII-CodeLab/AMEII_DEVICE_SETUP/releases/download/v0.1.1/ameii-device-setup.zip' -o "$d/setup.zip" && hash=$(openssl dgst -sha256 "$d/setup.zip" | awk '{print $NF}') && if [ "$hash" = '109132fab066ee2565933795f6ab7f4504c9b68fbd1d30302ff21067170c0e04' ]; then unzip -q "$d/setup.zip" -d "$d" && case "$(uname -s)" in Darwin) sudo /bin/bash "$d/scripts/macos.sh" install ;; Linux) sudo /bin/bash "$d/scripts/linux.sh" install ;; *) printf 'Unsupported operating system\n' >&2; false ;; esac; else printf 'AMEII release SHA-256 mismatch\n' >&2; false; fi
```

## 检查与撤销

进入解包目录或本仓库根目录，选择对应脚本。`check` 不修改系统配置。`uninstall` 需要管理员权限，只清理脚本创建、且仍匹配预期的配置。Windows 的 DNS 规则是设备级的，移除会影响此电脑的其他用户。用户证书的安装与撤销应使用同一 Windows 账号。

| 系统 | 检查 | 撤销 |
| --- | --- | --- |
| Windows | `.\scripts\windows.ps1 check` | `.\scripts\windows.ps1 uninstall` |
| macOS | `bash scripts/macos.sh check` | `sudo bash scripts/macos.sh uninstall` |
| Linux | `bash scripts/linux.sh check` | `sudo bash scripts/linux.sh uninstall` |

检查会直查校园 DNS、检查系统解析结果，再通过系统信任链访问 Keycloak Discovery。`dns-probe-7f39a.ameii.com`、`auth.ameii.com` 和 `wiki.ameii.com` 都应返回 `172.25.56.83`，OIDC issuer 应为 `https://auth.ameii.com/realms/ameii_user`。有自定义证书存储的浏览器须另外验证 HTTPS。

静态 DNS 规则会跨网络保留。离开校园网后，如果校园 DNS 不可达，公网的 `ameii.com` 子域也可能解析失败。可以先执行 `uninstall`，回到校园网再执行 `install`。脚本保留原有 `hosts` 文件。已有手工条目的成员可在验证后自行清理。

### macOS 已配置 DNS，但证书信任失败

若系统钥匙串需要管理员授权，请在目标 Mac 的图形会话中完成。先用 `shasum -a 256 certs/ameii-root.crt` 核对下方的证书文件校验值。用「钥匙串访问」打开「系统」钥匙串，导入该证书。若同一个指纹的证书已存在，可以直接打开它。展开「信任」，将「安全套接字层 (SSL)」设为「始终信任」，关闭窗口时完成管理员确认。其他信任用途保留默认设置。 [Apple 导入证书](https://support.apple.com/en-mide/guide/keychain-access/kyca2431/mac) · [Apple 信任设置](https://support.apple.com/en-euro/guide/keychain-access/kyca11871/mac)

用 `/usr/bin/curl -q -fsS --noproxy '*' https://auth.ameii.com/realms/ameii_user/.well-known/openid-configuration` 验证系统证书信任。若需要区分钥匙串和服务端认证问题，可以在该命令中添加 `--cacert certs/ameii-root.crt` 重试。该参数只为本次请求指定信任 CA，继续校验证书链和主机名。手动导入的证书由钥匙串访问维护。

## Ubuntu 22.04 服务器使用 resolvconf

这一节适用于 `readlink -f /etc/resolv.conf` 返回 `/run/resolvconf/resolv.conf` 的主机。先确认 `dig @172.25.56.83 dns-probe-7f39a.ameii.com A +short` 返回 `172.25.56.83`，并用 `ss -lntup '( sport = :53 )'` 确认本机 `127.0.0.1:53` 未被占用。监听在 `127.0.0.53:53` 的 systemd-resolved 可以并存。如果系统已有独立的 dnsmasq 服务且已绑定本地回环地址，跳过下面的服务安装。

首次部署独立 dnsmasq 时，先限制它只在本机接收请求，再安装 Ubuntu 的 `dnsmasq` 软件包。包自带 `resolvconf` 更新钩子，可把现有解析器用作默认上游。

```bash
sudo install -d /etc/dnsmasq.d
printf 'listen-address=127.0.0.1\nbind-interfaces\n' \
  | sudo tee /etc/dnsmasq.d/ameii-loopback.conf >/dev/null
sudo apt install dnsmasq
```

安装后，确认 `systemctl is-active dnsmasq` 返回 `active`，且 `awk '$1 == "nameserver" {print $2; exit}' /etc/resolv.conf` 返回 `127.0.0.1`。先用 `getent ahostsv4 github.com` 确认原有公网查询可用。若没有满足这些条件，检查原有 `resolvconf` 配置和 `journalctl -u dnsmasq`，再执行安装器。

在包含新 Linux 支持的本地工作副本中，运行 `sudo bash scripts/linux.sh install`。脚本只在 `/etc/dnsmasq.d/ameii-device-setup.conf` 添加 AMEII 后缀转发，并安装、校验 CA。`uninstall` 撤销这两项，独立 dnsmasq 服务和回环监听由系统管理员维护。已有的 `v0.1.0` 下载包仍使用原来的 Linux 后端。

## 证书核对

| 项目 | SHA-256 |
| --- | --- |
| `ameii-root.crt` 文件 | `2760197F428C5C06AF2B0CE8690CBCB693F406ACC3317F4E3C049136F0014EE1` |
| 根证书指纹（DER） | `DE15B30C5633A4993C80B2257BDA34719DE5B3E45966910940E35A0ECB1D81C8` |

仓库中的 `.crt` 是公开根证书。CA 私钥留在签发服务器。安装脚本会在修改设备前校验 `.crt` 文件。

## 维护与发布

在仓库根目录运行 `python3 tools/build_release.py`（Windows 可用 `python`）。脚本生成 `dist/ameii-device-setup.zip` 并打印 SHA-256。每次更新脚本或证书时，使用新版本号生成并上传发布包，同时更新上面的安装地址、SHA-256 和协会独立发布渠道。将 ZIP 作为 GitHub Release 附件上传。

建议在发布前启用仓库的 [Release immutability](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases)，并将生成的 ZIP 附加到 `v0.1.1` 的 Release。附件发布后，上面的一行安装命令才可下载。
