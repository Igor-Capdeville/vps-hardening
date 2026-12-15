#!/usr/bin/env bash
# Lista os aparelhos da VPN com perfil, IP e último contato (handshake).
# Uso: sudo ./ferramentas/listar-peers-wg.sh
# shellcheck source=_base.sh
source "$(dirname "${BASH_SOURCE[0]}")/_base.sh"
[[ -n "${WG_REDE:-}" ]] || morrer "WireGuard não configurado. Rode o harden.sh primeiro."

declare -A visto=()
if systemctl is-active --quiet "wg-quick@$WG_IF" 2>/dev/null; then
  while read -r pub ts; do visto[$pub]="$ts"; done < <(wg show "$WG_IF" latest-handshakes)
fi

agora="$(date +%s)"
printf '%-20s %-8s %-14s %s\n' NOME PERFIL IP "ÚLTIMO CONTATO"
wg_peers | while IFS=$'\t' read -r nome perfil ip pub; do
  ts="${visto[$pub]:-0}"
  if (( ts == 0 )); then
    quando="nunca"
  else
    s=$(( agora - ts ))
    if   (( s < 180 ));   then quando="agora (há ${s}s)"
    elif (( s < 86400 )); then quando="há $(( s / 3600 ))h$(( s % 3600 / 60 ))min"
    else                       quando="há $(( s / 86400 )) dia(s)"
    fi
  fi
  printf '%-20s %-8s %-14s %s\n' "$nome" "$perfil" "$ip" "$quando"
done
