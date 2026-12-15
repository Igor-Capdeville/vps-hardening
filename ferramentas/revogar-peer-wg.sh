#!/usr/bin/env bash
# Revoga um aparelho da VPN na hora (aparelho perdido, pessoa que saiu).
# Os outros peers não caem. A cópia da config do cliente, se existir, é apagada.
# Uso: sudo ./ferramentas/revogar-peer-wg.sh <nome> [--forcar]
#   Trava: recusa revogar o peer da sua sessão atual, ou o último peer admin
#   quando o SSH público já está fechado. --forcar ignora as travas.
# shellcheck source=_base.sh
source "$(dirname "${BASH_SOURCE[0]}")/_base.sh"
[[ $# -ge 1 ]] || morrer "Uso: $0 <nome> [--forcar]"
[[ -n "${WG_REDE:-}" ]] || morrer "WireGuard não configurado. Rode o harden.sh primeiro."
wg_revogar_peer "$1" "${2:-}"
