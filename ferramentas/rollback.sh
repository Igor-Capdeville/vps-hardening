#!/usr/bin/env bash
# Desfaz as alterações de arquivos de uma execução (a mais recente por padrão).
# Não remove o usuário criado nem pacotes instalados.
# Uso: sudo ./ferramentas/rollback.sh [pasta-de-backup] [--sim]
# shellcheck source=_base.sh
source "$(dirname "${BASH_SOURCE[0]}")/_base.sh"
alvo=""
for a in "$@"; do
  if [[ "$a" == --sim ]]; then VH_SIM=1; else alvo="$a"; fi
done
# Sem argumento: o backup mais recente que de fato tem arquivos registrados
# (ignora pastas vazias de versões antigas ou de execuções canceladas).
if [[ -z "$alvo" ]]; then
  for d in $(find "$VH_BACKUP_RAIZ" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -r); do
    if [[ -s "$d/manifesto" ]]; then alvo="$d"; break; fi
  done
fi
[[ -n "$alvo" && -s "$alvo/manifesto" ]] || morrer "Nenhum backup com alterações encontrado em $VH_BACKUP_RAIZ."

info "Backup: $alvo"
sed 's/^/    /' "$alvo/manifesto"
confirmar "Restaurar estes arquivos?" || morrer "Cancelado."

tac "$alvo/manifesto" | while read -r tipo arq; do
  case "$tipo" in
    copia) cp -a "$alvo/arquivos$arq" "$arq" && ok "restaurado $arq" ;;
    novo)  rm -f "$arq" && ok "removido $arq" ;;
  esac
done

# Os arquivos já foram restaurados; daqui em diante uma falha ao recarregar
# um serviço vira aviso, para não interromper o resto.
if sshd -t; then
  if systemctl is-active --quiet ssh 2>/dev/null; then
    systemctl reload-or-restart ssh || aviso "Não consegui recarregar o SSH."
  fi
else
  erro "Config do SSH inválida após o rollback; verifique pelo console."
fi
if grep -q '^ENABLED=yes' /etc/ufw/ufw.conf 2>/dev/null; then
  ufw reload >/dev/null || aviso "Não consegui recarregar o UFW."
else
  ufw --force disable >/dev/null 2>&1 || true
fi
# Se o rollback tirou o bloco do Docker do after.rules, o UFW deixa de
# gerenciar a chain DOCKER-USER e não a limpa sozinho: volta ao padrão do Docker.
if ! grep -q "BEGIN vps-hardening docker" /etc/ufw/after.rules 2>/dev/null && iptables -S vh-docker-deny >/dev/null 2>&1; then
  { iptables -F DOCKER-USER && iptables -A DOCKER-USER -j RETURN && iptables -F vh-docker-deny && iptables -X vh-docker-deny; } \
    || aviso "Não consegui limpar as regras do Docker (DOCKER-USER); elas somem no próximo reinício."
fi
if [[ -f "$WG_CONF" ]]; then
  systemctl restart "wg-quick@$WG_IF" 2>/dev/null || aviso "Não consegui reiniciar o WireGuard (wg-quick@$WG_IF)."
else
  systemctl disable --now "wg-quick@$WG_IF" 2>/dev/null || true
fi
ok "Rollback concluído."
