# shellcheck shell=bash
# Funções do WireGuard. Requer lib/comum.sh carregado.

WG_IF="wg0"
WG_CONF="/etc/wireguard/$WG_IF.conf"
WG_CLIENTES_DIR="/root/wg-clientes"

wg_ip_servidor() { echo "${WG_REDE}.1"; }

wg_proximo_ip() {
  local n
  for n in $(seq 2 254); do
    grep -qE "AllowedIPs *= *${WG_REDE//./\\.}\.${n}/32" "$WG_CONF" || { echo "${WG_REDE}.${n}"; return 0; }
  done
  morrer "Sem IPs livres em ${WG_REDE}.0/24."
}

# wg_novo_peer <nome>  — cria o peer, aplica sem derrubar o túnel e
# mostra a config do cliente (texto + QR code).
wg_novo_peer() {
  local nome="$1" priv pub psk ip pub_srv endpoint cfg
  [[ "$nome" =~ ^[a-zA-Z0-9_-]{1,32}$ ]] || morrer "Nome de peer inválido: '$nome' (use letras, números, - e _)."
  if [[ "$DRY_RUN" == 1 ]]; then
    info "[dry-run] criaria o peer '$nome' com o próximo IP livre em ${WG_REDE}.0/24"
    return 0
  fi
  [[ -f "$WG_CONF" ]] || morrer "$WG_CONF não existe. Rode o harden.sh primeiro."
  grep -qx "# peer: $nome" "$WG_CONF" && morrer "Já existe um peer chamado '$nome'."

  ip="$(wg_proximo_ip)"
  priv="$(wg genkey)"; pub="$(wg pubkey <<<"$priv")"; psk="$(wg genpsk)"
  pub_srv="$(wg pubkey < /etc/wireguard/servidor.key)"
  endpoint="$ENDPOINT"; [[ "$endpoint" == *:* ]] && endpoint="[$endpoint]"

  salvar_original "$WG_CONF"
  cat >> "$WG_CONF" <<EOF

# peer: $nome
[Peer]
PublicKey = $pub
PresharedKey = $psk
AllowedIPs = $ip/32
EOF
  if systemctl is-active --quiet "wg-quick@$WG_IF"; then
    wg set "$WG_IF" peer "$pub" preshared-key <(printf '%s\n' "$psk") allowed-ips "$ip/32"
  fi

  # Split tunnel: o cliente só manda pela VPN o tráfego para a VPS.
  cfg="[Interface]
PrivateKey = $priv
Address = $ip/32

[Peer]
PublicKey = $pub_srv
PresharedKey = $psk
Endpoint = $endpoint:$WG_PORTA
AllowedIPs = $(wg_ip_servidor)/32
PersistentKeepalive = 25"

  install -d -m 700 "$WG_CLIENTES_DIR"
  (umask 077; printf '%s\n' "$cfg" > "$WG_CLIENTES_DIR/$nome.conf")

  ok "Peer '$nome' criado com IP $ip."
  printf '\n----- %s.conf (importe no app WireGuard) -----\n%s\n----------------------------------------------\n' "$nome" "$cfg"
  if command -v qrencode >/dev/null; then
    echo "QR code para o celular:"
    qrencode -t ansiutf8 <<<"$cfg"
  fi
  aviso "Cópia salva em $WG_CLIENTES_DIR/$nome.conf (contém a chave privada do cliente). Apague depois de importar: sudo shred -u $WG_CLIENTES_DIR/$nome.conf"
}
