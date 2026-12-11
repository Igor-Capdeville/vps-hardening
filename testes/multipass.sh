#!/usr/bin/env bash
# Testa o harden.sh numa VM Ubuntu local e gratuita (Multipass), no seu laptop.
# Uso: ./testes/multipass.sh [24.04|26.04]     (instale antes: sudo snap install multipass)
set -Eeuo pipefail
VERSAO="${1:-24.04}"
VM="vh-teste-${VERSAO//./}"
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHAVE="${CHAVE:-$HOME/.ssh/id_ed25519.pub}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10)

command -v multipass >/dev/null || { echo "Instale o Multipass: sudo snap install multipass"; exit 1; }
[[ -f "$CHAVE" ]] || { echo "Chave pública não encontrada em $CHAVE (defina CHAVE=...)."; exit 1; }

echo "== Criando VM $VM (Ubuntu $VERSAO)"
multipass delete --purge "$VM" 2>/dev/null || true
multipass launch "$VERSAO" --name "$VM" --cpus 1 --memory 1G --disk 5G
IP="$(multipass info "$VM" --format csv | awk -F, 'NR==2 {print $3}')"

echo "== Copiando o repositório"
multipass exec "$VM" -- mkdir -p /home/ubuntu/vps-hardening
tar -C "$RAIZ" --exclude=.git -cf - . | multipass exec "$VM" -- tar -C /home/ubuntu/vps-hardening -xf -
H=(multipass exec "$VM" -- sudo /home/ubuntu/vps-hardening/harden.sh --usuario admin
   --chave-ssh "$(cat "$CHAVE")" --endpoint "$IP" --sudo-sem-senha)

echo "== Dry-run";         "${H[@]}" --dry-run
echo "== Aplicando";       "${H[@]}" --sim
# A partir daqui só o usuário 'admin' entra (o 'multipass exec' usa o usuário ubuntu e para de funcionar).
R=(ssh "${SSH_OPTS[@]}" "admin@$IP")
echo "== Idempotência (2ª execução)"
"${R[@]}" sudo /home/ubuntu/vps-hardening/harden.sh --usuario admin --endpoint "$IP" --sim
echo "== Verificação";     "${R[@]}" sudo /home/ubuntu/vps-hardening/testes/verificar.sh
echo "== Root deve ser recusado"
if ssh "${SSH_OPTS[@]}" -o BatchMode=yes "root@$IP" true 2>/dev/null; then echo "FALHA: root entrou"; exit 1; else echo "ok: root recusado"; fi

echo
echo "VM '$VM' mantida para você inspecionar:  ssh admin@$IP"
echo "Apagar quando terminar:                 multipass delete --purge $VM"
