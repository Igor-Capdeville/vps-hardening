# shellcheck shell=bash
# Cabeçalho comum das ferramentas.
set -Eeuo pipefail
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/comum.sh
source "$RAIZ/lib/comum.sh"
# shellcheck source=../lib/wg.sh
source "$RAIZ/lib/wg.sh"
exigir_root
carregar_estado
