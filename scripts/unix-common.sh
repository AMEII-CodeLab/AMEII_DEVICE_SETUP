# Shared by the macOS and Linux entry points.
campus_dns=172.25.56.83
probe=dns-probe-7f39a.ameii.com
issuer=https://auth.ameii.com/realms/ameii_user
cert_file="$script_dir/../certs/ameii-root.crt"
cert_hash=2760197f428c5c06af2b0ce8690cbcb693f406acc3317f4e3c049136f0014ee1
cert_fingerprint=DE15B30C5633A4993C80B2257BDA34719DE5B3E45966910940E35A0ECB1D81C8
system_keychain=/Library/Keychains/System.keychain

fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

require_commands() {
    local program
    for program in "$@"; do
        command -v "$program" >/dev/null 2>&1 || fail "Required command not found: $program"
    done
}

configure_platform() {
    case "$platform:$(uname -s)" in
        macos:Darwin)
            dns_file=/etc/resolver/ameii.com
            dns_config=$(printf 'nameserver %s\n' "$campus_dns")
            state_dir=/var/db/ameii-device-setup
            ;;
        linux:Linux)
            dns_file=/etc/NetworkManager/dnsmasq.d/ameii-device-setup.conf
            dns_config=$(printf 'server=/ameii.com/%s\nrebind-domain-ok=/ameii.com/\n' "$campus_dns")
            state_dir=/var/lib/ameii-device-setup
            installed_cert=/usr/local/share/ca-certificates/ameii-device-setup.crt
            ;;
        *) fail "This installer is for $platform." ;;
    esac
    dns_marker="$state_dir/dns-created"
    cert_marker="$state_dir/ca-$cert_fingerprint"
}

file_hash() { openssl dgst -sha256 "$1" | awk '{ print tolower($NF) }'; }

dns_matches() {
    [[ -f "$dns_file" && ! -L "$dns_file" ]] && printf '%s\n' "$dns_config" | cmp -s - "$dns_file"
}

query_dns() {
    local mode=$1 name=$2 output
    if [[ "$mode" == direct ]]; then
        output=$(dig "@$campus_dns" "$name" A +time=2 +tries=1 +noall +answer) || return
        printf '%s\n' "$output" | awk '$4 == "A" {print $5}' | sort -u
    elif [[ "$platform" == macos ]]; then
        dscacheutil -q host -a name "$name" | awk '$1 == "ip_address:" {print $2}' | sort -u
    else
        getent ahostsv4 "$name" | awk '{print $1}' | sort -u
    fi
}

assert_dns() {
    local mode=$1 name addresses
    for name in "$probe" auth.ameii.com wiki.ameii.com; do
        addresses=$(query_dns "$mode" "$name") || fail "$mode DNS query for $name failed. Check the campus connection and proxy/TUN DNS settings."
        [[ "$addresses" == "$campus_dns" ]] || fail "$mode DNS for $name returned '$addresses', expected $campus_dns."
        printf '%s: %s -> %s\n' "$mode" "$name" "$addresses"
    done
}

check_access() {
    local discovery actual_issuer curl_command=curl
    if [[ "$platform" == macos ]]; then curl_command=/usr/bin/curl; fi
    assert_dns direct
    assert_dns system
    if ! discovery=$("$curl_command" -q -fsS --noproxy '*' --connect-timeout 5 --max-time 12 "$issuer/.well-known/openid-configuration"); then
        if [[ "$platform" == macos ]]; then
            fail 'Keycloak HTTPS verification failed. Read the curl error above. A CA already in Keychain Access may still need to be trusted for SSL. See README.'
        fi
        fail 'Keycloak HTTPS verification failed.'
    fi
    actual_issuer=$(printf '%s\n' "$discovery" | sed -nE 's/.*"issuer"[[:space:]]*:[[:space:]]*"([^"]*)".*/\1/p')
    [[ "$actual_issuer" == "$issuer" ]] || fail 'Unexpected Keycloak OIDC issuer.'
    printf 'HTTPS OK: %s\n' "$issuer"
}

select_linux_backend() {
    linux_backend=$1
    dns_file=/etc/NetworkManager/dnsmasq.d/ameii-device-setup.conf
    dns_marker="$state_dir/dns-created"
    if [[ "$linux_backend" == resolvconf ]]; then
        dns_file=/etc/dnsmasq.d/ameii-device-setup.conf
        dns_marker="$state_dir/dns-resolvconf-created"
    fi
}

detect_linux_backend() {
    local mode first_server
    require_commands systemctl
    if [[ "$(readlink -f /etc/resolv.conf)" == /run/resolvconf/resolv.conf ]] &&
        [[ -x /etc/resolvconf/update.d/dnsmasq ]] && systemctl is-active --quiet dnsmasq; then
        first_server=$(awk '$1 == "nameserver" {print $2; exit}' /etc/resolv.conf)
        if [[ "$first_server" == 127.0.0.1 ]]; then
            select_linux_backend resolvconf
            return
        fi
    fi
    if command -v busctl >/dev/null 2>&1 && command -v nmcli >/dev/null 2>&1; then
        mode=$(busctl get-property org.freedesktop.NetworkManager /org/freedesktop/NetworkManager/DnsManager org.freedesktop.NetworkManager.DnsManager Mode 2>/dev/null) || mode=''
        if [[ "$mode" == 's "dnsmasq"' ]]; then
            select_linux_backend networkmanager
            return
        fi
    fi
    fail 'Linux setup needs NetworkManager dnsmasq mode or a local dnsmasq already integrated with resolvconf. See README.'
}

reload_dns() {
    if [[ "$platform" == macos ]]; then
        dscacheutil -flushcache && killall -HUP mDNSResponder
    elif [[ "$linux_backend" == resolvconf ]]; then
        if systemctl is-active --quiet dnsmasq; then systemctl restart dnsmasq; fi
    else
        nmcli general reload dns-full
    fi
}

mac_system_certificates() { security find-certificate -a -Z "$system_keychain"; }

install_ca() {
    local existing
    if [[ "$platform" == macos ]]; then
        existing=$(mac_system_certificates) || fail 'Could not read the macOS System keychain.'
        if [[ "$existing" == *"$cert_fingerprint"* ]]; then
            printf 'AMEII CA is present in the System keychain. HTTPS verification will check the trust settings.\n'
            return 0
        fi
        new_cert=1
        touch "$cert_marker"
        if ! security add-trusted-cert -d -r trustRoot -p ssl -k "$system_keychain" "$cert_file"; then
            fail 'macOS could not set SSL trust. Complete administrator authorization in the local graphical session, or use Keychain Access as described in the README.'
        fi
    elif [[ -e "$installed_cert" || -L "$installed_cert" ]]; then
        [[ -f "$installed_cert" && ! -L "$installed_cert" && "$(file_hash "$installed_cert")" == "$cert_hash" ]] || fail "Existing CA file conflicts: $installed_cert"
    elif openssl verify -CAfile /etc/ssl/certs/ca-certificates.crt "$cert_file" >/dev/null 2>&1; then
        return 0
    else
        new_cert=1
        touch "$cert_marker"
        (umask 022; set -o noclobber; cat "$cert_file" > "$installed_cert")
        update-ca-certificates
    fi
}

remove_ca() {
    local existing
    [[ -f "$cert_marker" ]] || return 0
    if [[ "$platform" == macos ]]; then
        existing=$(mac_system_certificates) || return 1
        if [[ "$existing" == *"$cert_fingerprint"* ]]; then
            security remove-trusted-cert -d "$cert_file" || return 1
            security delete-certificate -Z "$cert_fingerprint" "$system_keychain" || return 1
        fi
    else
        if [[ -e "$installed_cert" || -L "$installed_cert" ]]; then
            if [[ -L "$installed_cert" || "$(file_hash "$installed_cert")" != "$cert_hash" ]]; then
                printf 'Preserving modified certificate file: %s\n' "$installed_cert" >&2
                return 0
            fi
            rm -- "$installed_cert" || return 1
        fi
        update-ca-certificates --fresh || return 1
    fi
    rm -- "$cert_marker"
}

remove_dns() {
    [[ -f "$dns_marker" ]] || return 0
    if dns_matches; then
        rm -- "$dns_file" || return 1
    elif [[ -e "$dns_file" || -L "$dns_file" ]]; then
        printf 'Preserving modified DNS file: %s\n' "$dns_file" >&2
        return 0
    fi
    reload_dns || return 1
    rm -- "$dns_marker"
}

rollback() {
    local result=$?
    if [[ "$result" -ne 0 ]]; then
        if [[ "$new_dns" -eq 1 ]]; then remove_dns || printf 'DNS rollback failed. Run uninstall to retry.\n' >&2; fi
        if [[ "$new_cert" -eq 1 ]]; then remove_ca || printf 'CA rollback failed. Run uninstall to retry.\n' >&2; fi
    fi
}

main() {
    local action=${1:-check}
    [[ $# -le 1 ]] || fail 'Usage: install | check | uninstall'
    configure_platform
    case "$action" in
        check) require_commands dig curl; check_access; return ;;
        install|uninstall) ;;
        *) fail 'Usage: install | check | uninstall' ;;
    esac
    [[ $EUID -eq 0 ]] || fail "Run $action with sudo."
    require_commands openssl
    [[ "$(file_hash "$cert_file")" == "$cert_hash" ]] || fail 'Root CA file SHA-256 mismatch.'
    [[ ! -L "$state_dir" ]] || fail "Unexpected symbolic link: $state_dir"
    if [[ "$platform" == linux ]]; then
        require_commands update-ca-certificates
        if [[ "$action" == install ]]; then detect_linux_backend; fi
    fi
    if [[ "$action" == uninstall ]]; then
        if [[ "$platform" == linux ]]; then
            if [[ -f "$state_dir/dns-resolvconf-created" ]]; then
                require_commands systemctl
                select_linux_backend resolvconf
                remove_dns
            fi
            select_linux_backend networkmanager
        fi
        remove_dns
        remove_ca
        printf 'Managed AMEII settings removed. Existing or modified settings were preserved.\n'
        return
    fi

    require_commands dig curl
    if [[ -e "$dns_file" || -L "$dns_file" ]]; then
        dns_matches || fail "Existing DNS file conflicts: $dns_file"
    fi
    assert_dns direct
    install -d -m 0700 "$state_dir"
    new_dns=0
    new_cert=0
    trap rollback EXIT
    install_ca
    if [[ ! -e "$dns_file" ]]; then
        if [[ ! -d "$(dirname -- "$dns_file")" ]]; then install -d "$(dirname -- "$dns_file")"; fi
        new_dns=1
        touch "$dns_marker"
        (umask 022; set -o noclobber; printf '%s\n' "$dns_config" > "$dns_file")
        reload_dns
    fi
    check_access
    trap - EXIT
    printf 'AMEII DNS and CA are ready.\n'
}
