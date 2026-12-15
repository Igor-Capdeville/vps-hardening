#!/usr/bin/env bash
# Confere se a VPS está no estado esperado. Rode na VPS: sudo ./testes/verificar.sh
set -uo pipefail
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/comum.sh
source "$RAIZ/lib/comum.sh"
# shellcheck source=../lib/wg.sh
source "$RAIZ/lib/wg.sh"
# shellcheck source=../lib/admin.sh
source "$RAIZ/lib/admin.sh"
exigir_root
carregar_estado
falhas=0
checar() { # descrição, comando...
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then ok "$desc"; else erro "$desc"; falhas=$((falhas + 1)); fi
}
efetivo="$(sshd -T -C "user=${ADMIN_USER:-x},host=t,addr=203.0.113.1" 2>/dev/null)"
tem() { grep -qx "$1" <<<"$efetivo"; }

titulo "SSH"
checar "sshd -t sem erros"                 sshd -t
checar "root bloqueado"                    tem 'permitrootlogin no'
checar "login por senha desligado"         tem 'passwordauthentication no'
checar "só chave pública"                  tem 'authenticationmethods publickey'
checar "só o grupo $VH_GRUPO_ADMIN entra"      tem "allowgroups $VH_GRUPO_ADMIN"
checar "${ADMIN_USER:-?} está em $VH_GRUPO_ADMIN"  bash -c "getent group $VH_GRUPO_ADMIN | cut -d: -f4 | tr , '\n' | grep -qx '${ADMIN_USER:-?}'"
checar "sem grupos DH fracos em moduli"    bash -c "! awk '\$1 !~ /^#/ && \$5 < 3071 {f=1} END {exit !f}' /etc/ssh/moduli"
tem_chave_aceita() {
  local l
  while IFS= read -r l; do
    [[ -z "$l" || "$l" == \#* ]] && continue
    [[ -z "$(motivo_recusa_chave "$l")" ]] && return 0
  done < "/home/${ADMIN_USER:-x}/.ssh/authorized_keys"
  return 1
}
checar "admin tem chave aceita no login"   tem_chave_aceita
checar "authorized_keys do admin com 600"  bash -c "[[ \$(stat -c %a /home/${ADMIN_USER:-x}/.ssh/authorized_keys) == 600 ]]"

titulo "WireGuard"
checar "wg-quick@wg0 ativo"                systemctl is-active --quiet wg-quick@wg0
checar "interface wg0 existe"              ip link show wg0
checar "chave do servidor com 600"         bash -c "[[ \$(stat -c %a /etc/wireguard/servidor.key) == 600 ]]"

titulo "Firewall"
status="$(ufw status verbose 2>/dev/null)"
checar "UFW ativo"                         grep -q 'Status: active' <<<"$status"
checar "entrada negada por padrão"         grep -q 'deny (incoming)' <<<"$status"
checar "WireGuard liberado"                grep -q "${WG_PORTA:-51820}/udp" <<<"$status"
if [[ "${SSH_PUBLICO_FECHADO:-0}" == 1 ]]; then
  ssh_publico() { # regra do SSH sem "on wg0" = aberta para a internet
    local p
    for p in $(portas_ssh); do
      ufw status | grep -E "^${p}/tcp( \(v6\))? +(ALLOW|LIMIT)" && return 0
    done
    return 1
  }
  checar "SSH público fechado"             bash -c "$(declare -f portas_ssh ssh_publico); ! ssh_publico"
fi

titulo "Docker"
# O Docker publica portas direto no iptables e passa por cima do UFW: um
# "-p 3000:3000" fica aberto para a internet mesmo com o firewall negando tudo.
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  expostos="$(docker ps --format '{{.Names}}\t{{.Ports}}' | grep -E '(0\.0\.0\.0|\[?::\]?):[0-9]+->' || true)"
  if [[ -z "$expostos" ]]; then
    ok "nenhum container publica porta para a internet"
  else
    while IFS=$'\t' read -r nome portas; do
      erro "container '$nome' publica para a internet, passando por cima do UFW: $portas"
    done <<<"$expostos"
    info "Publique só na VPN (-p ${WG_REDE:-10.66.0}.1:3000:3000) ou só local (-p 127.0.0.1:3000:3000)."
    falhas=$((falhas + 1))
  fi
else
  info "Docker não está instalado (ou parado); nada a conferir."
fi

echo
if (( falhas == 0 )); then ok "Tudo certo."; else erro "$falhas verificação(ões) falharam."; exit 1; fi
