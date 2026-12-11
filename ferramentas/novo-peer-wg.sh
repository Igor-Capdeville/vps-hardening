#!/usr/bin/env bash
# Adiciona um aparelho (peer) à VPN WireGuard.
# Uso: sudo ./ferramentas/novo-peer-wg.sh <nome>     ex.: celular
# shellcheck source=_base.sh
source "$(dirname "${BASH_SOURCE[0]}")/_base.sh"
[[ $# -eq 1 ]] || morrer "Uso: $0 <nome>"
[[ -n "${WG_REDE:-}" && -n "${ENDPOINT:-}" ]] || morrer "WireGuard não configurado. Rode o harden.sh primeiro."
wg_novo_peer "$1"
