# shellcheck shell=bash
# Endurece o OpenSSH com um drop-in. O arquivo começa com "00-" porque no
# sshd vale o PRIMEIRO valor lido, e assim ele vence o 50-cloud-init.conf
# que alguns provedores usam para religar o login por senha.

SSHD_DROPIN="/etc/ssh/sshd_config.d/00-vps-hardening.conf"

mod_40_ssh() {
  titulo "40 · SSH"
  local ak="/home/$ADMIN_USER/.ssh/authorized_keys"
  if [[ "$DRY_RUN" != 1 ]]; then
    # Trava: precisa existir ao menos uma chave que o login vai aceitar.
    local linha aceitas=0
    while IFS= read -r linha; do
      [[ -z "$linha" || "$linha" == \#* ]] && continue
      [[ -z "$(motivo_recusa_chave "$linha")" ]] && aceitas=$((aceitas + 1))
    done < <(cat "$ak" 2>/dev/null)
    (( aceitas > 0 )) || morrer "Trava de segurança: nenhuma chave em $ak seria aceita no login. Nada foi alterado no SSH."
    membros_admin | grep -qx "$ADMIN_USER" || morrer "Trava de segurança: '$ADMIN_USER' não está no grupo $VH_GRUPO_ADMIN. Rode o módulo 10 antes."
    grep -qE '^Include +/etc/ssh/sshd_config\.d/\*\.conf' /etc/ssh/sshd_config \
      || morrer "/etc/ssh/sshd_config não inclui sshd_config.d; ajuste manualmente."
  fi

  local kex ciphers macs sigs hostsigs
  kex="$(algs_suportados kex mlkem768x25519-sha256 sntrup761x25519-sha512 sntrup761x25519-sha512@openssh.com curve25519-sha256 curve25519-sha256@libssh.org)"
  ciphers="$(algs_suportados cipher chacha20-poly1305@openssh.com aes256-gcm@openssh.com aes128-gcm@openssh.com)"
  macs="$(algs_suportados mac hmac-sha2-512-etm@openssh.com hmac-sha2-256-etm@openssh.com umac-128-etm@openssh.com)"
  sigs="$(algs_login)"
  hostsigs="$(algs_suportados key-sig ssh-ed25519 ssh-ed25519-cert-v01@openssh.com rsa-sha2-512 rsa-sha2-256)"

  escrever_arquivo "$SSHD_DROPIN" 644 <<EOF
# Gerado pelo vps-hardening. Não edite à mão: rode o harden.sh de novo.
PermitRootLogin no
AllowGroups $VH_GRUPO_ADMIN
PubkeyAuthentication yes
AuthenticationMethods publickey
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitEmptyPasswords no
# 6 = padrão do OpenSSH. Agentes com várias chaves (Bitwarden, 1Password) oferecem
# uma por uma; com menos, o login cai antes da chave certa. Força bruta não é risco
# aqui: só chave pública, e o SSH só fica acessível pela VPN.
MaxAuthTries 6
MaxSessions 4
MaxStartups 10:30:60
LoginGraceTime 20
ClientAliveInterval 300
ClientAliveCountMax 2
X11Forwarding no
AllowAgentForwarding no
AllowTcpForwarding no
GatewayPorts no
PermitTunnel no
PermitUserEnvironment no
UseDNS no
LogLevel VERBOSE
KexAlgorithms $kex
Ciphers $ciphers
MACs $macs
HostKeyAlgorithms $hostsigs
PubkeyAcceptedAlgorithms $sigs
EOF

  # Remove grupos Diffie-Hellman fracos (< 3072 bits).
  if [[ "$DRY_RUN" != 1 ]] && awk '$1 !~ /^#/ && $5 < 3071 {f=1} END {exit !f}' /etc/ssh/moduli; then
    awk '$1 ~ /^#/ || $5 >= 3071' /etc/ssh/moduli | escrever_arquivo /etc/ssh/moduli 644
  fi

  [[ "$DRY_RUN" == 1 ]] && return 0

  # Valida antes de aplicar; se falhar, desfaz na hora.
  if ! sshd -t 2>/tmp/vh-sshd.err; then
    cp -a "$VH_BACKUP_DIR/arquivos/etc/ssh/moduli" /etc/ssh/moduli 2>/dev/null || true
    rm -f "$SSHD_DROPIN"
    morrer "Config do SSH inválida, nada foi aplicado: $(cat /tmp/vh-sshd.err)"
  fi

  local efetivo
  efetivo="$(sshd -T -C "user=$ADMIN_USER,host=teste,addr=203.0.113.1")"
  grep -qx 'passwordauthentication no' <<<"$efetivo" || aviso "Outro arquivo em sshd_config.d está religando PasswordAuthentication."
  grep -qx 'permitrootlogin no' <<<"$efetivo" || aviso "Outro arquivo em sshd_config.d está liberando o root."

  # Sessões abertas continuam vivas; só novas conexões usam a config nova.
  if systemctl is-active --quiet ssh; then run systemctl reload-or-restart ssh; fi
  ok "SSH endurecido: só chave, só o grupo $VH_GRUPO_ADMIN, sem root, algoritmos modernos."
}
