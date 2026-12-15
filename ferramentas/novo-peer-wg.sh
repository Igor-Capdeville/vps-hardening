#!/usr/bin/env bash
# Adiciona um aparelho (peer) à VPN WireGuard.
# Uso: sudo ./ferramentas/novo-peer-wg.sh <nome> [--perfil admin|usuario]
#   admin   (padrão): alcança o SSH e todas as portas abertas para a VPN.
#   usuario: não alcança o SSH; só as portas abertas com abrir-porta.sh --somente-vpn.
# shellcheck source=_base.sh
source "$(dirname "${BASH_SOURCE[0]}")/_base.sh"
nome=""; perfil="admin"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --perfil) perfil="${2:?}"; shift 2 ;;
    -*) morrer "Opção desconhecida: $1" ;;
    *) nome="$1"; shift ;;
  esac
done
[[ -n "$nome" ]] || morrer "Uso: $0 <nome> [--perfil admin|usuario]"
[[ -n "${WG_REDE:-}" && -n "${ENDPOINT:-}" ]] || morrer "WireGuard não configurado. Rode o harden.sh primeiro."
wg_novo_peer "$nome" "$perfil"
