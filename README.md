# vps-hardening

Configuração e proteção base de VPS **Ubuntu LTS (24.04, 26.04 e seguintes)** com um único comando.
Bash puro e idempotente: não depende de IA, de serviços pagos nem de terceiros.

**Princípio:** nenhuma porta fica aberta para a internet além do WireGuard (UDP), que descarta em silêncio
todo pacote sem chave válida, então para um scanner a VPS parece fechada. SSH só pela VPN. Qualquer outra porta
é aberta sob demanda, com motivo registrado.

## O que faz (v0.1)

| Módulo | Faz |
|---|---|
| `00-preflight` | Confere o Ubuntu LTS, mostra portas e sessões SSH, detecta o IP público e cria a pasta de backup |
| `10-usuario` | Cria o admin `hardened` (ou o nome de `--usuario`) com sudo, a sua chave SSH e uma senha aleatória para sudo e para o console de emergência |
| `20-wireguard` | Sobe o `wg0` (VPS = `10.66.0.1`) e gera a config + QR code do primeiro aparelho |
| `30-firewall` | UFW nega toda entrada; libera o WireGuard e o SSH **dentro** da VPN (SSH público fica temporário) |
| `40-ssh` | Só chave, só o admin, sem root, algoritmos modernos, sem grupos DH fracos. Valida com `sshd -t` antes de aplicar |

## Guia passo a passo

São 6 passos. Leva uns 15 minutos.

### Antes: o que é a "chave SSH"

É o que substitui a senha para entrar na VPS. Ela tem duas partes:

- **Chave privada**: fica só com você (no seu computador ou no seu gerenciador de senhas). Nunca compartilhe.
- **Chave pública**: é a parte que você entrega para a VPS. É uma única linha de texto parecida com:

  ```
  ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKM1AFkA2acQcZ6pNNXdTwA7lSCma0Jaowoo8bITDXX7 meu-laptop
  ```

  `ssh-ed25519` é o tipo, `AAAA...` é a chave (sempre 68 caracteres) e `meu-laptop` é só um comentário
  opcional para você lembrar de qual aparelho ela é.

O script cadastra a sua **chave pública** na VPS. Depois disso, só quem tem a chave privada correspondente entra.

### Passo 1: tenha a sua chave pública em mãos

Escolha o seu caso:

**A) Você já tem uma chave em arquivo no computador**

```powershell
# Windows (PowerShell)
Get-Content $env:USERPROFILE\.ssh\id_ed25519.pub
```
```bash
# Linux / macOS
cat ~/.ssh/id_ed25519.pub
```

Copie a linha inteira que aparecer.

**B) A sua chave está no Bitwarden (ou outro gerenciador com agente SSH)**

1. No item da chave SSH, use o botão de copiar do campo **chave pública**.
2. Ative o agente SSH do gerenciador no computador de onde você vai conectar. No Bitwarden:
   - **Windows:** desative o serviço do Windows que ocupa o lugar do agente (PowerShell **como administrador**):
     `Stop-Service ssh-agent; Set-Service ssh-agent -StartupType Disabled`.
     Depois, no aplicativo desktop do Bitwarden: **Configurações → Ativar agente SSH**.
   - Deixe o cofre desbloqueado. O Bitwarden vai pedir autorização a cada conexão.
   - No Windows, conecte pelo **PowerShell**. O WSL não enxerga o agente do Bitwarden.

**C) Você ainda não tem nenhuma chave**

Crie uma no seu computador (aperte Enter para aceitar o local padrão e escolha uma frase-senha):

```bash
ssh-keygen -t ed25519 -C "meu-laptop"
```

Depois mostre a chave pública como no caso A.

> **E se a VPS não tiver nenhuma chave SSH?** Não tem problema. A VPS não precisa ter chave nenhuma:
> você pode entrar como root com a senha do provedor. O que importa é passar a **sua** chave pública
> com `--chave-ssh`. Sem esse parâmetro, o script tenta reaproveitar as chaves que já estão no root
> (mostrando as impressões digitais para você conferir). Se o root não tiver nenhuma, ele para sem
> alterar nada e pede o `--chave-ssh`.

### Passo 2: prepare a VPS

1. Crie (ou reinstale) a VPS com **Ubuntu 24.04 LTS ou mais novo**.
2. No painel do provedor, tire um **snapshot** e confirme que o **console web** (VNC/serial) abre.
   Ele é o acesso de emergência, caso você perca o SSH.
3. Entre como root do jeito que o provedor oferecer (senha ou chave). **Mantenha essa sessão aberta até o fim.**

### Passo 3: instale o app WireGuard

No computador (e no celular, se quiser): [wireguard.com/install](https://www.wireguard.com/install/).
É nele que você vai importar a VPN que o script cria.

### Passo 4: rode o script na VPS

Na sessão root, troque `COLE_SUA_CHAVE` pela linha copiada no passo 1. Use **aspas simples**.

```bash
git clone --branch v0.1.2 https://github.com/Igor-Capdeville/vps-hardening.git /opt/vps-hardening
cd /opt/vps-hardening

# confere a chave: deve mostrar "256 SHA256:... (ED25519)"
echo 'COLE_SUA_CHAVE' | ssh-keygen -lf -

# mostra tudo o que será feito, sem alterar nada
./harden.sh --chave-ssh 'COLE_SUA_CHAVE' --dry-run

# aplica
./harden.sh --chave-ssh 'COLE_SUA_CHAVE'
```

No fim, o script mostra três coisas importantes:

- a **config da VPN** (texto e QR code);
- a **senha do usuário `hardened`**: guarde no seu gerenciador de senhas. Ela serve para o `sudo` e para o console de emergência;
- os próximos passos.

### Passo 5: conecte a VPN e teste

1. No app WireGuard: **Adicionar túnel vazio**, apague o texto que vem preenchido, cole a config, salve e **ative**.
   No celular, dá para ler o QR code.
2. Num **novo** terminal do seu computador (sem fechar a sessão root):

   ```bash
   ssh hardened@10.66.0.1
   ```

### Passo 6: feche o SSH público

Dentro da sessão `hardened` que você abriu **pela VPN**:

```bash
sudo /opt/vps-hardening/ferramentas/fechar-ssh-publico.sh
sudo shred -u /root/wg-clientes/laptop.conf
sudo /opt/vps-hardening/testes/verificar.sh
```

- O primeiro comando fecha o SSH para a internet. Ele se recusa a rodar se você não estiver conectado pela VPN, para você não ficar trancado do lado de fora.
- O segundo apaga a cópia da config da VPN que ficou na VPS.
- O terceiro confere tudo.

Quando aparecer **"Tudo certo"**, pode fechar a sessão root. Se o provedor tiver firewall próprio, deixe aberto lá só `51820/udp`.

> Use sempre uma **tag fixa** (`--branch v0.1.2`), nunca a `main`. Assim você sabe exatamente qual código está rodando como root.

## Se algo der errado

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| `Nenhuma chave SSH válida em --chave-ssh` | Chave incompleta (faltou caractere ao copiar) ou você passou o caminho do arquivo | Copie de novo com o botão de copiar e confira com `echo '...' \| ssh-keygen -lf -` |
| `Nenhuma chave SSH encontrada` | Você não passou `--chave-ssh` e o root não tem chaves | Passe a sua chave com `--chave-ssh` |
| `Permission denied (publickey)` | O seu terminal está oferecendo outra chave, ou nenhuma | Veja qual chave ele oferece: `ssh -v hardened@10.66.0.1`. No Windows, o WSL e o PowerShell têm pastas de chaves diferentes. Com Bitwarden, confira se o agente está ativo e o cofre desbloqueado |
| `Connection timed out` no `10.66.0.1` | Túnel do WireGuard desligado | Ative o túnel no app e teste `ping 10.66.0.1` |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | A VPS foi reinstalada e gerou chaves novas | `ssh-keygen -R 10.66.0.1` e `ssh-keygen -R IP_DA_VPS`. Apague também o túnel antigo no app WireGuard |
| Perdeu o acesso SSH | — | Console web do provedor, entrando como `hardened` com a senha gerada. Para desfazer: `sudo /opt/vps-hardening/ferramentas/rollback.sh` |

## Ferramentas do dia a dia

Como usuário `hardened`, conectado pela VPN:

```bash
cd /opt/vps-hardening
sudo ./ferramentas/novo-peer-wg.sh celular                        # novo aparelho na VPN
sudo ./ferramentas/abrir-porta.sh 443/tcp "site em producao"      # aberta para a internet
sudo ./ferramentas/abrir-porta.sh 5432/tcp "postgres" --somente-vpn
sudo ./ferramentas/fechar-porta.sh 443/tcp
sudo ./ferramentas/rollback.sh                                     # desfaz a última execução
sudo ./testes/verificar.sh                                         # confere o estado
```

Estado e histórico de portas: `/etc/vps-hardening/`. Backups: `/var/backups/vps-hardening/<data>/`.

## Opções do `harden.sh`

`--usuario` (hardened) · `--chave-ssh` · `--endpoint` · `--wg-porta` (51820) · `--wg-rede` (10.66.0) ·
`--peer` (laptop) · `--modulos 00,30` · `--sudo-sem-senha` · `--dry-run` · `--sim` · `--ajuda`

## Decisões que valem saber

- **`AllowTcpForwarding no`**: túneis SSH (`ssh -L`) ficam desligados. Para acessar um serviço da VPS, use a VPN
  (`abrir-porta.sh ... --somente-vpn`).
- **Split tunnel**: o laptop só manda pela VPN o tráfego para `10.66.0.1`. A sua internet continua saindo normal.
- **Ubuntu 24.04+ usa `ssh.socket`**: o script detecta a porta do SSH pelo socket, não só pelo `sshd_config`.
- **Algoritmos SSH** são filtrados pelo que a versão instalada suporta, então a mesma config serve no 24.04 e no 26.04.
- **Rollback** restaura os arquivos alterados, mas não remove o usuário criado nem os pacotes instalados.

## Testar localmente (grátis)

```bash
sudo snap install multipass
./testes/multipass.sh 24.04
./testes/multipass.sh 26.04
```

Cria uma VM, roda dry-run, aplica, roda de novo (idempotência), verifica e confere que o root é recusado.

## Roadmap

- [ ] `50-updates`: unattended-upgrades e needrestart
- [ ] `60-fail2ban` (ou CrowdSec)
- [ ] `70-kernel`: sysctl de rede e kernel, módulos desnecessários bloqueados
- [ ] `80-auditoria`: auditd, journald persistente, AIDE
- [ ] `85-docker`: impedir que o Docker fure o UFW
- [ ] Nota do Lynis antes e depois
- [ ] Perfis `basico` / `padrao` / `maximo`
- [ ] Skill do Claude como camada opcional sobre os scripts

## Licença

MIT
