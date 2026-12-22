# AMEII 设备接入

## Agent 配置指南

连接校园网后，将下面的提示词复制给能访问本机终端的 AI Agent。若 AI 只能聊天，请使用下方的[交互式配置](#交互式配置)。

```text
请阅读并遵循 AMEII 设备接入指南
https://github.com/AMEII-CodeLab/AMEII_DEVICE_SETUP/blob/main/skills/ameii-device-setup/SKILL.md

请在本机识别操作系统，下载并核对指定版本，配置 AMEII 根证书、Hosts 和 DNS 分流。
Windows 请使用当前账号的管理员 PowerShell，macOS 和 Linux 请使用 sudo。
完成后只访问 https://wiki.ameii.com/ 验证，分别报告本地配置结果和 Wiki 访问结果。
```

**权限提示**　接入会信任 AMEII 根证书，并修改本机 Hosts 和 DNS 分流。请在本机确认 UAC 或 sudo 授权，不要向 Agent 发送密码。

[查看 Agent 指南](skills/ameii-device-setup/SKILL.md) · [检查与撤销](#检查与撤销)

指南使用固定版本的 `setup-local` 完成本地配置，再由 Agent 访问一次 Wiki。使用 Clash 的设备无需为了通过检查而关闭代理。若 Wiki 访问失败，请检查校园网连接、TUN 路由和证书信任。

## 系统要求

为校园网成员配置 AMEII 的内部 HTTPS 和 DNS 分流。`ameii.com` 及其子域使用校园入口 `172.25.56.83` 的 DNS 服务，已有公网记录仍由该服务按公网优先规则解析。其他域名继续使用设备原来的 DNS。

| 系统 | 支持范围 |
| --- | --- |
| Windows | Windows 10/11，使用 PowerShell、NRPT 和当前用户证书存储。通过同一 Windows 账号打开管理员 PowerShell。 |
| macOS | 使用系统钥匙串和 `/etc/resolver/ameii.com`，安装时用 `sudo`。 |
| Linux | `v0.1.0` 支持已启用 dnsmasq 模式的 NetworkManager。v0.1.2 另支持已与 `resolvconf` 集成的独立 dnsmasq。两种方式都要求 `update-ca-certificates`。 |

安装需要管理员权限。仓库版 macOS 和 Linux 使用 `openssl` 和 `curl`，解压 ZIP 还需要 `unzip`。Ubuntu 可用 `sudo apt install curl openssl unzip` 安装这些命令。

## 交互式配置

进入仓库根目录或新版解压目录，选择对应命令。无参数启动会先显示本地 DNS 分流、根证书和 Hosts 映射状态，选择退出不会写入配置。

| 系统 | 启动菜单 |
| --- | --- |
| Windows 管理员 PowerShell | `.\scripts\windows.ps1` |
| macOS | `sudo bash scripts/macos.sh` |
| Linux | `sudo bash scripts/linux.sh` |

1. **一键全部配置**会配置证书和 DNS，同步 Hosts，再访问一次 Wiki。
2. **单项配置**可选择 DNS、证书或 Hosts，输入 4 返回主菜单。
3. **退出脚本**会结束本次操作。

每次配置后都会重新显示三项状态，单项配置只根据所选项目判断成功与否。macOS 本地检查只确认系统钥匙串中有对应指纹，SSL 信任请通过 `check` 验证。单独配置 Hosts 无需连接校园网。

自动化调用可在命令后追加 `install`、`dns`、`cert` 或 `hosts` 跳过菜单。原有 `check` 和 `uninstall` 命令保持非交互。

## Hosts 配置

仓库版 `install` 读取仓库根目录的 `hosts`，将 `wiki.ameii.com`、`auth.ameii.com`、`git.ameii.com`、`compute.ameii.com`、`cloud.ameii.com`、`biomedai.ameii.com`、`medibridge.ameii.com`、`notebook.ameii.com` 和 `education.ameii.com` 固定解析到 `172.25.56.83`。这些记录优先于 DNS。

在仓库根目录或新版解压目录中，使用管理员 PowerShell 运行 `.\scripts\windows.ps1 install`，或在终端运行 `sudo bash scripts/macos.sh install`、`sudo bash scripts/linux.sh install`。

每行填写 `172.25.56.83` 和一个小写的 `ameii.com` 子域名，以空格分隔。更新后重新运行安装命令即可同步。已有相同映射会保留，地址冲突时安装会报错。卸载仅删除带有 `# AMEII Device Setup` 标记且符合脚本格式的映射。

## 一行安装

GitHub `v0.1.4` 包含四条 Hosts 映射，安装后仅访问 Wiki。以下命令直接执行全量安装。如需交互菜单，请按上文无参数启动。若校验失败，请停止安装并核对版本。

> [Gitee 备用命令](#gitee-备用下载) 仍使用 v0.1.2，缺少 Git 和 Compute 映射及 Windows HTTPS 修复。该版会执行 DNS 探测和 Keycloak 校验，Unix 脚本还需要 `dig`。

### GitHub 发布包

以下命令会下载发布包，核对固定 SHA-256 后解包并启动安装。复制前请通过协会发布渠道核对发布地址和 SHA-256。

**Windows 管理员 PowerShell**

```powershell
$ErrorActionPreference='Stop'; $d=Join-Path ([IO.Path]::GetTempPath()) ('ameii-setup-'+[guid]::NewGuid()); New-Item -ItemType Directory -Path $d | Out-Null; $z=Join-Path $d 'setup.zip'; Invoke-WebRequest -UseBasicParsing 'https://github.com/AMEII-CodeLab/AMEII_DEVICE_SETUP/releases/download/v0.1.4/ameii-device-setup.zip' -OutFile $z; if ((Get-FileHash -Algorithm SHA256 -LiteralPath $z).Hash -ne 'ae22366b8a828875962ab7f5cc0d0648c7dba8dad3af8e3a73be5fe432073d83') { throw 'AMEII release SHA-256 mismatch' }; Expand-Archive -LiteralPath $z -DestinationPath $d; powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $d 'scripts\windows.ps1') install; if ($LASTEXITCODE -ne 0) { throw 'AMEII setup failed' }
```

Windows 安装命令的执行策略参数只作用于启动已校验脚本的子进程。设备由组织管理时，仍需遵守生效的组策略。

**macOS 或 Linux 终端**

```bash
d=$(mktemp -d) && curl -fLsS --proto '=https' --proto-redir '=https' 'https://github.com/AMEII-CodeLab/AMEII_DEVICE_SETUP/releases/download/v0.1.4/ameii-device-setup.zip' -o "$d/setup.zip" && hash=$(openssl dgst -sha256 "$d/setup.zip" | awk '{print $NF}') && if [ "$hash" = 'ae22366b8a828875962ab7f5cc0d0648c7dba8dad3af8e3a73be5fe432073d83' ]; then unzip -q "$d/setup.zip" -d "$d" && case "$(uname -s)" in Darwin) sudo /bin/bash "$d/scripts/macos.sh" install ;; Linux) sudo /bin/bash "$d/scripts/linux.sh" install ;; *) printf 'Unsupported operating system\n' >&2; false ;; esac; else printf 'AMEII release SHA-256 mismatch\n' >&2; false; fi
```

### Gitee 备用下载

需要已安装 Git，可用 `git --version` 检查。以下命令从 [Gitee 同步仓库](https://gitee.com/jerrycaocao/AMEII_DEVICE_SETUP) 下载源码，在临时目录中检出与 GitHub `v0.1.2` 对应的固定提交，再运行当前系统的安装脚本。无需下载 GitHub 发布包。

**Windows 管理员 PowerShell**

```powershell
$ErrorActionPreference='Stop'; $d=Join-Path ([IO.Path]::GetTempPath()) ('ameii-setup-'+[guid]::NewGuid()); git clone --no-checkout https://gitee.com/jerrycaocao/AMEII_DEVICE_SETUP.git $d; if ($LASTEXITCODE -ne 0) { throw 'Gitee download failed' }; git -C $d checkout --detach 097cf72fc8ed524887f7653a46272dd4b8bd40b7; if ($LASTEXITCODE -ne 0) { throw 'Cannot check out AMEII v0.1.2 from Gitee' }; powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $d 'scripts\windows.ps1') install; if ($LASTEXITCODE -ne 0) { throw 'AMEII setup failed' }
```

**macOS 或 Linux 终端**

```bash
d=$(mktemp -d) && git clone --no-checkout https://gitee.com/jerrycaocao/AMEII_DEVICE_SETUP.git "$d" && git -C "$d" checkout --detach 097cf72fc8ed524887f7653a46272dd4b8bd40b7 && case "$(uname -s)" in Darwin) sudo /bin/bash "$d/scripts/macos.sh" install ;; Linux) sudo /bin/bash "$d/scripts/linux.sh" install ;; *) printf 'Unsupported operating system\n' >&2; false ;; esac
```

如果下载成功但无法检出指定提交，请等待镜像同步后重试。请勿跳过检出步骤直接执行默认分支的脚本。若两个下载源都不可用，可在其他网络下载并校验 GitHub 发布包，再回到校园网解压安装。

## 检查与撤销

进入解包目录或本仓库根目录，选择对应脚本。`check` 不修改系统配置。`uninstall` 需要管理员权限，只清理脚本创建、且仍匹配预期的配置。Windows 的 DNS 规则是设备级的，移除会影响此电脑的其他用户。用户证书的安装与撤销应使用同一 Windows 账号。

| 系统 | 检查 | 撤销 |
| --- | --- | --- |
| Windows | `.\scripts\windows.ps1 check` | `.\scripts\windows.ps1 uninstall` |
| macOS | `bash scripts/macos.sh check` | `sudo bash scripts/macos.sh uninstall` |
| Linux | `bash scripts/linux.sh check` | `sudo bash scripts/linux.sh uninstall` |

仓库版 `check` 只通过系统解析和证书信任链访问一次 https://wiki.ameii.com/，允许命中 Hosts，不再直查 DNS 或请求 Keycloak。2xx 表示可访问，常见 HTTP 跳转会单独提示，不继续跟随。Wiki 可访问不能证明其他域名的 DNS 分流正常。

`install` 在本地复查通过后访问 Wiki。访问失败会显示警告并保留配置，可稍后运行 `check` 重试。单独的 `check` 失败会返回非零退出码。`dns`、`cert`、`hosts` 和 `setup-local` 只检查本地配置。

静态 DNS 规则会跨网络保留。离开校园网后，如果校园 DNS 不可达，公网的 `ameii.com` 子域也可能解析失败。可以先执行 `uninstall`，回到校园网再执行 `install`。手工添加的 hosts 记录会保留。

### macOS 已配置 DNS，但证书信任失败

若系统钥匙串需要管理员授权，请在目标 Mac 的图形会话中完成。先用 `shasum -a 256 certs/ameii-root.crt` 核对下方的证书文件校验值。用「钥匙串访问」打开「系统」钥匙串，导入该证书。若同一个指纹的证书已存在，可以直接打开它。展开「信任」，将「安全套接字层 (SSL)」设为「始终信任」，关闭窗口时完成管理员确认。其他信任用途保留默认设置。 [Apple 导入证书](https://support.apple.com/en-mide/guide/keychain-access/kyca2431/mac) · [Apple 信任设置](https://support.apple.com/en-euro/guide/keychain-access/kyca11871/mac)

用 `/usr/bin/curl -q -fsS --noproxy '*' https://wiki.ameii.com/` 验证系统证书信任。若需要区分钥匙串和服务端认证问题，可以在该命令中添加 `--cacert certs/ameii-root.crt` 重试。该参数只为本次请求指定信任 CA，继续校验证书链和主机名。手动导入的证书由钥匙串访问维护。

## Ubuntu 22.04 服务器使用 resolvconf

这一节适用于 `readlink -f /etc/resolv.conf` 返回 `/run/resolvconf/resolv.conf` 的主机。先用 `ss -lntup '( sport = :53 )'` 确认本机 `127.0.0.1:53` 未被占用。监听在 `127.0.0.53:53` 的 systemd-resolved 可以并存。如果系统已有独立的 dnsmasq 服务且已绑定本地回环地址，跳过下面的服务安装。

首次部署独立 dnsmasq 时，先限制它只在本机接收请求，再安装 Ubuntu 的 `dnsmasq` 软件包。包自带 `resolvconf` 更新钩子，可把现有解析器用作默认上游。

```bash
sudo install -d /etc/dnsmasq.d
printf 'listen-address=127.0.0.1\nbind-interfaces\n' \
  | sudo tee /etc/dnsmasq.d/ameii-loopback.conf >/dev/null
sudo apt install dnsmasq
```

安装后，确认 `systemctl is-active dnsmasq` 返回 `active`，且 `awk '$1 == "nameserver" {print $2; exit}' /etc/resolv.conf` 返回 `127.0.0.1`。先用 `getent ahostsv4 github.com` 确认原有公网查询可用。若没有满足这些条件，检查原有 `resolvconf` 配置和 `journalctl -u dnsmasq`，再执行安装器。

在解压目录中，运行 `sudo bash scripts/linux.sh install`。脚本在 `/etc/dnsmasq.d/ameii-device-setup.conf` 添加 AMEII 后缀转发，安装并校验 CA，随后同步 Hosts。`uninstall` 撤销脚本管理的配置，独立 dnsmasq 服务和回环监听由系统管理员维护。已有的 `v0.1.0` 下载包仍使用原来的 Linux 后端。

## 证书核对

| 项目 | SHA-256 |
| --- | --- |
| `ameii-root.crt` 文件 | `2760197F428C5C06AF2B0CE8690CBCB693F406ACC3317F4E3C049136F0014EE1` |
| 根证书指纹（DER） | `DE15B30C5633A4993C80B2257BDA34719DE5B3E45966910940E35A0ECB1D81C8` |

仓库中的 `.crt` 是公开根证书。CA 私钥留在签发服务器。安装脚本会在修改设备前校验 `.crt` 文件。

## 维护与发布

更新 Agent 使用的版本时，同步修改指南中的提交号、下载地址和预期 Hosts 映射。

在仓库根目录运行 `python3 tools/build_release.py`（Windows 可用 `python`）。脚本生成 `dist/ameii-device-setup.zip` 并打印 SHA-256。每次更新脚本或证书时，使用新版本号生成并上传发布包，同时更新上面的安装地址、SHA-256 和协会独立发布渠道。将 ZIP 作为 GitHub Release 附件上传。

建议在发布前启用仓库的 [Release immutability](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases)，并将生成的 ZIP 附加到 `v0.1.4` 的 Release。附件发布后，上面的一行安装命令才可下载。
