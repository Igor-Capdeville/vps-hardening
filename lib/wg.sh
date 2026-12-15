# shellcheck shell=bash
# Funções do WireGuard. Requer lib/comum.sh carregado.
#
# Perfis de peer (a rede é sempre um /24, ex.: 10.66.0.0/24):
#   admin   -> .2  a .63   (primeiro /26: o único que alcança o SSH)
#   usuario -> .64 a .254  (só alcança as portas abertas para a VPN inteira)

WG_IF="wg0"
WG_CONF="/etc/wireguard/$WG_IF.conf"
WG_CLIENTES_DIR="/root/wg-clientes"
WG_PEERS_LOG="$VH_ESTADO_DIR/peers.log"

wg_ip_servidor() { echo "${WG_REDE}.1"; }
wg_rede_admin()  { echo "${WG_REDE}.0/26"; }

# Último octeto -> perfil.
wg_perfil_do_ip() {
  local n="${1##*.}"
  if (( n >= 2 && n <= 63 )); then echo admin; else echo usuario; fi
}

wg_proximo_ip() { # perfil
  local n ini fim
  if [[ "$1" == admin ]]; then ini=2; fim=63; else ini=64; fim=254; fi
  for n in $(seq "$ini" "$fim"); do
    grep -qE "AllowedIPs *= *${WG_REDE//./\\.}\.${n}/32" "$WG_CONF" || { echo "${WG_REDE}.${n}"; return 0; }
  done
  morrer "Sem IPs livres para o perfil '$1' em ${WG_REDE}.${ini}-${fim}."
}

registrar_peer() { # acao nome perfil ip
  [[ "$DRY_RUN" == 1 ]] && return 0
  install -d -m 700 "$VH_ESTADO_DIR"
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date -Is)" "$1" "$2" "$3" "$4" >> "$WG_PEERS_LOG"
}

# Lista os peers do wg0.conf: nome<TAB>perfil<TAB>ip<TAB>chave-publica.
# Peers criados antes dos perfis (sem "perfil=") são deduzidos pelo IP.
wg_peers() {
  [[ -f "$WG_CONF" ]] || return 0
  # Sem campos vazios: o read do bash junta tabs seguidos e desalinharia as colunas.
  awk '
    /^# peer: / { nome=$3; perfil=""; if (match($0, /perfil=[a-z]+/)) perfil=substr($0, RSTART+7, RLENGTH-7); pub="-"; next }
    nome != "" && /^PublicKey *=/  { sub(/^PublicKey *= */, ""); pub=$0; next }
    nome != "" && /^AllowedIPs *=/ {
      sub(/^AllowedIPs *= */, ""); sub(/\/32.*/, ""); ip=$0
      if (perfil == "") { n=ip; sub(/.*\./, "", n); perfil = (n+0 >= 2 && n+0 <= 63) ? "admin" : "usuario" }
      print nome "\t" perfil "\t" ip "\t" pub; nome=""
    }
  ' "$WG_CONF"
}

wg_peer_existe() { grep -qE "^# peer: $1( |\$)" "$WG_CONF" 2>/dev/null; }

# wg_novo_peer <nome> [admin|usuario]  — cria o peer, aplica sem derrubar o
# túnel e mostra a config do cliente (texto + QR code).
wg_novo_peer() {
  local nome="$1" perfil="${2:-admin}" priv pub psk ip pub_srv endpoint cfg
  [[ "$nome" =~ ^[a-zA-Z0-9_-]{1,32}$ ]] || morrer "Nome de peer inválido: '$nome' (use letras, números, - e _)."
  [[ "$perfil" == admin || "$perfil" == usuario ]] || morrer "Perfil inválido: '$perfil' (use admin ou usuario)."
  if [[ "$DRY_RUN" == 1 ]]; then
    info "[dry-run] criaria o peer '$nome' (perfil $perfil) com o próximo IP livre da faixa"
    return 0
  fi
  [[ -f "$WG_CONF" ]] || morrer "$WG_CONF não existe. Rode o harden.sh primeiro."
  wg_peer_existe "$nome" && morrer "Já existe um peer chamado '$nome'."

  ip="$(wg_proximo_ip "$perfil")"
  priv="$(wg genkey)"; pub="$(wg pubkey <<<"$priv")"; psk="$(wg genpsk)"
  pub_srv="$(wg pubkey < /etc/wireguard/servidor.key)"
  endpoint="$ENDPOINT"; [[ "$endpoint" == *:* ]] && endpoint="[$endpoint]"

  salvar_original "$WG_CONF"
  cat >> "$WG_CONF" <<EOF

# peer: $nome perfil=$perfil
[Peer]
PublicKey = $pub
PresharedKey = $psk
AllowedIPs = $ip/32
EOF
  if systemctl is-active --quiet "wg-quick@$WG_IF" 2>/dev/null; then
    wg set "$WG_IF" peer "$pub" preshared-key <(printf '%s\n' "$psk") allowed-ips "$ip/32"
  fi
  registrar_peer CRIADO "$nome" "$perfil" "$ip"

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

  ok "Peer '$nome' criado: perfil $perfil, IP $ip."
  [[ "$perfil" == usuario ]] && info "Perfil usuario: não alcança o SSH, só as portas abertas com abrir-porta.sh --somente-vpn."
  printf '\n----- %s.conf (importe no app WireGuard) -----\n%s\n----------------------------------------------\n' "$nome" "$cfg"
  if command -v qrencode >/dev/null; then
    echo "QR code para o celular:"
    qrencode -t ansiutf8 <<<"$cfg"
  fi
  aviso "Cópia salva em $WG_CLIENTES_DIR/$nome.conf (contém a chave privada do cliente). Apague depois de importar: sudo shred -u $WG_CLIENTES_DIR/$nome.conf"
}

# wg_revogar_peer <nome> [--forcar]  — corta o acesso na hora, sem derrubar
# os outros peers, e tira o bloco do wg0.conf (com backup para o rollback).
wg_revogar_peer() {
  local nome="$1" forcar="${2:-}" linha perfil ip pub admins tmp
  [[ -f "$WG_CONF" ]] || morrer "$WG_CONF não existe."
  linha="$(wg_peers | awk -F'\t' -v n="$nome" '$1 == n')"
  [[ -n "$linha" ]] || morrer "Peer '$nome' não encontrado. Veja os nomes com listar-peers-wg.sh."
  IFS=$'\t' read -r _ perfil ip pub <<<"$linha"

  # Travas para não se trancar do lado de fora.
  if [[ "$forcar" != --forcar ]]; then
    if origens_ssh | grep -qx "$ip"; then
      morrer "Você está conectado agora pelo peer '$nome' ($ip). Revogue de outro aparelho, ou use --forcar."
    fi
    admins="$(wg_peers | awk -F'\t' '$2 == "admin"' | grep -c . || true)"
    if [[ "$perfil" == admin && "$admins" -le 1 && "${SSH_PUBLICO_FECHADO:-0}" == 1 ]]; then
      morrer "'$nome' é o único peer admin e o SSH público está fechado: revogar tiraria todo o acesso SSH. Crie outro peer admin antes, ou use --forcar."
    fi
  fi

  salvar_original "$WG_CONF"
  tmp="$(mktemp "$WG_CONF.vh.XXXXXX")"
  # Remove o bloco "# peer: nome" até a próxima linha em branco ou o próximo peer.
  awk -v n="$nome" '
    $0 ~ "^# peer: " n "( |$)" { pular=1; next }
    pular && (/^$/ || /^# peer: /) { pular=0 }
    !pular
  ' "$WG_CONF" | cat -s > "$tmp"
  chmod 600 "$tmp"; mv -f "$tmp" "$WG_CONF"

  if [[ -n "$pub" ]] && systemctl is-active --quiet "wg-quick@$WG_IF" 2>/dev/null; then
    wg set "$WG_IF" peer "$pub" remove
  fi
  [[ -f "$WG_CLIENTES_DIR/$nome.conf" ]] && shred -u "$WG_CLIENTES_DIR/$nome.conf"
  registrar_peer REVOGADO "$nome" "$perfil" "$ip"
  ok "Peer '$nome' ($perfil, $ip) revogado. O acesso dele foi cortado na hora."
}
