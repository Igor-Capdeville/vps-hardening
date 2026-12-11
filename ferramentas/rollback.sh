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
[[ -n "$alvo" ]] || alvo="$(find "$VH_BACKUP_RAIZ" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -1)"
[[ -n "$alvo" && -f "$alvo/manifesto" ]] || morrer "Nenhum backup encontrado em $VH_BACKUP_RAIZ."

info "Backup: $alvo"
sed 's/^/    /' "$alvo/manifesto"
confirmar "Restaurar estes arquivos?" || morrer "Cancelado."

tac "$alvo/manifesto" | while read -r tipo arq; do
  case "$tipo" in
    copia) cp -a "$alvo/arquivos$arq" "$arq" && ok "restaurado $arq" ;;
    novo)  rm -f "$arq" && ok "removido $arq" ;;
  esac
done

if sshd -t; then
  systemctl is-active --quiet ssh && systemctl reload-or-restart ssh
else
  erro "Config do SSH inválida após o rollback; verifique pelo console."
fi
if grep -q '^ENABLED=yes' /etc/ufw/ufw.conf 2>/dev/null; then ufw reload; else ufw --force disable >/dev/null 2>&1 || true; fi
if [[ -f "$WG_CONF" ]]; then systemctl restart "wg-quick@$WG_IF"; else systemctl disable --now "wg-quick@$WG_IF" 2>/dev/null || true; fi
ok "Rollback concluído."
