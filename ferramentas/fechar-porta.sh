#!/usr/bin/env bash
# Fecha uma porta aberta com abrir-porta.sh (pública e/ou só-VPN).
# Uso: sudo ./ferramentas/fechar-porta.sh <porta>/<tcp|udp>
# shellcheck source=_base.sh
source "$(dirname "${BASH_SOURCE[0]}")/_base.sh"
[[ $# -eq 1 && "$1" =~ ^([0-9]{1,5})/(tcp|udp)$ ]] || morrer "Uso: $0 <porta>/<tcp|udp>"
porta="${BASH_REMATCH[1]}"; proto="${BASH_REMATCH[2]}"
[[ "$porta/$proto" == "${WG_PORTA:-51820}/udp" ]] && morrer "Essa é a porta do WireGuard; fechar cortaria seu acesso."
for p in $(portas_ssh); do
  [[ "$porta/$proto" == "$p/tcp" ]] && morrer "Essa é a porta do SSH. Para o SSH público use fechar-ssh-publico.sh."
done
ufw delete allow "$porta/$proto" >/dev/null 2>&1 || true
ufw delete allow in on "$WG_IF" to any port "$porta" proto "$proto" >/dev/null 2>&1 || true
ufw delete allow in on "$WG_IF" from "$(wg_rede_admin)" to any port "$porta" proto "$proto" >/dev/null 2>&1 || true
ufw route delete allow proto "$proto" from any to any port "$porta" >/dev/null 2>&1 || true
ufw delete allow in on tailscale0 to any port "$porta" proto "$proto" >/dev/null 2>&1 || true
registrar_porta FECHADA "$porta/$proto" todas "-"
ok "$porta/$proto fechada."
ufw status verbose
