# shellcheck shell=bash
# Sobe o WireGuard (wg0) e cria o primeiro peer (seu laptop).
# A VPS vira 10.66.0.1; cada aparelho seu ganha um IP .2, .3...

mod_20_wireguard() {
  titulo "20 · WireGuard"
  run apt-get install -y -qq wireguard-tools qrencode

  if [[ -f "$WG_CONF" ]]; then
    ok "$WG_CONF já existe; mantendo as chaves e peers atuais."
  else
    run install -d -m 700 /etc/wireguard
    if [[ "$DRY_RUN" == 1 ]]; then
      info "[dry-run] geraria a chave do servidor e $WG_CONF (Address $(wg_ip_servidor)/24, porta $WG_PORTA/udp)"
    else
      salvar_original /etc/wireguard/servidor.key
      (umask 077; wg genkey > /etc/wireguard/servidor.key)
      escrever_arquivo "$WG_CONF" 600 <<EOF
# Gerado pelo vps-hardening. Novos aparelhos: ferramentas/novo-peer-wg.sh
[Interface]
Address = $(wg_ip_servidor)/24
ListenPort = $WG_PORTA
PostUp = wg set %i private-key /etc/wireguard/servidor.key
EOF
    fi
  fi

  run systemctl enable --now "wg-quick@$WG_IF"
  salvar_estado WG_PORTA "$WG_PORTA"
  salvar_estado WG_REDE "$WG_REDE"
  salvar_estado ENDPOINT "$ENDPOINT"

  if [[ "$DRY_RUN" == 1 ]] || ! grep -q '^\[Peer\]' "$WG_CONF"; then
    wg_novo_peer "$PEER_NOME"
  else
    ok "Já existem peers; para outro aparelho use ferramentas/novo-peer-wg.sh <nome>."
  fi
}
