# VM Bastion

## Stato documentato

Data di configurazione: 19 novembre 2026.

## Cosa installa il user data Terraform

Il bastion usa una configurazione user data separata definita in `testtf2/main.tf`:

- Crea `/home/ubuntu/.ssh`.
- Imposta `/home/ubuntu/.ssh` con permessi `0700`.
- Crea `/home/ubuntu/.ssh/authorized_keys`.
- Imposta `authorized_keys` con permessi `0600`.
- Configura `apt` e installa `ansible` e `git`.
- Aggiunge le chiavi SSH pubbliche condivise Sara e Marco.

La VM è nella subnet pubblica con Elastic IP. Il security group permette SSH dalla rete internet sulla porta 22.

## Funzione della VM

Il bastion è il punto di accesso SSH alla subnet privata Wazuh.

Funzione prevista:

- SSH in uscita verso Wazuh.
- ProxyJump per i comandi e la connessione alla Dashboard.
- Nessun ruolo Ansible applicativo configurato su questa VM.

## Configurazione SSH raccomandata

Sul PC Windows creare o aggiornare `~/.ssh/config`:

```text
Host bastion
    HostName <IP_PUBBLICO_BASTION>
    User ubuntu
    IdentityFile C:\Users\<utente>\.ssh\id_ed25519
    IdentitiesOnly yes

Host wazuh
    HostName <IP_PRIVATO_WAZUH>
    User ubuntu
    IdentityFile C:\Users\<utente>\.ssh\id_ed25519
    IdentitiesOnly yes
    ProxyJump bastion
```

Il comando diretto equivalente è:

```bash
ssh -i <chiave.pem> -J ubuntu@<IP_BASTION> ubuntu@<IP_PRIVATO_WAZUH>
```

## Storico decisioni e cambiamenti

### 19 novembre 2026

- La chiave privata non viene memorizzata nel repository.
- Le chiavi pubbliche dei membri sono inserite direttamente nel user data Terraform.
- Terraform deve essere riapplicato per aggiungere una chiave a una VM già esistente solo se il user data viene ricostruito; altrimenti l'aggiunta manuale resta necessaria.
- Il security group limita l'accesso SSH Wazuh al security group del bastion.
- Il bastion non è configurato come ansible-pull: gestisce solo la connettività operativa.

## 30 novembre 2026 — modifica bootstrap Wazuh documentata

È stato aggiornato esclusivamente il ruolo Ansible della VM Wazuh: lo swap da 2 GB e `vm.swappiness=10` ora vengono configurati prima dei servizi Wazuh, mentre il blocco persistente `cluster.blocks.create_index` viene rimosso subito dopo la health API dell'Indexer. Nessuna configurazione SSH o bastion è stata modificata.

## Sicurezza

- Mai inserire o committare chiavi private `.pem` o `id_ed25519`.
- Proteggere `authorized_keys` con permessi `0600`.
- Proteggere la directory `.ssh` con permessi `700`.
- Revocare una chiave removendo la riga pubblica da `/home/ubuntu/.ssh/authorized_keys` su tutte le VM interessate.
- Applicare `StrictHostKeyChecking` solo con cautela quando è necessario un laboratorio temporaneo.

## Comandi di verifica

```bash
sudo systemctl status ssh --no-pager
sudo ls -ld /home/ubuntu/.ssh
sudo stat -c '%U:%G %a %n' /home/ubuntu/.ssh /home/ubuntu/.ssh/authorized_keys
sudo cat /home/ubuntu/.ssh/authorized_keys
sudo ss -lntp | grep ':22\b'
curl -I http://<IP_PUBBLICO_WAF>/
curl -I http://<IP_PUBBLICO_JUICE>:3000/
```

Dal PC:

```bash
ssh -i <chiave.pem> ubuntu@<IP_PUBBLICO_BASTION>
ssh bastion
ssh wazuh
ssh -i <chiave.pem> -L 8443:<IP_PRIVATO_WAZUH>:443 -J ubuntu@<IP_PUBBLICO_BASTION> ubuntu@<IP_PRIVATO_WAZUH>
```

### Test tunnel Dashboard

Aprire nel browser:

```text
https://localhost:8443
```

Controllare sul PC che il tunnel resti attivo e che la Dashboard risponda dopo l'avvio Wazuh.

## 9 dicembre 2026 — modifiche dal 30 novembre

Riepilogo delle modifiche introdotte dopo l'ultima sessione documentata (commit dal 30/11 al 10/12).

### Bootstrap (user data)

- Lo user data non è più scritto inline in `main.tf`: ora è il template `user_data/bastion.sh.tftpl`.
- Le chiavi SSH pubbliche del team sono lette da `dev/ssh_keys/*.pub` (alessandro, janice, marco, sara, yousef) e installate in `authorized_keys` come prima operazione, prima di apt.
- Per aggiungere una persona basta inserire il suo file `.pub` in `dev/ssh_keys/` e rifare l'apply: la VM viene ricreata (`user_data_replace_on_change = true`).
- Non viene più usata una key pair AWS (`key_name = null`): il file `miaokey.pem` non serve più. Ognuno usa la propria chiave privata.
- Il bastion continua a installare solo `ansible` e `git`: niente ansible-pull e niente agent Wazuh.

### Rete

- Il bastion è l'unico punto di accesso amministrativo alla subnet privata, che ora contiene **Wazuh e Juice Shop**.
- Nuova variabile `bastion_allowed_cidrs` per limitare l'SSH ai soli IP del team (default `0.0.0.0/0`).
- In uscita: 22 verso WAF, Juice Shop e Wazuh; 443 verso Wazuh per il tunnel della Dashboard; 80/443 verso Internet.

### Configurazione SSH aggiornata (PC)

```text
Host bastion
    HostName <IP_PUBBLICO_BASTION>
    User ubuntu
    IdentityFile ~/.ssh/<tua_chiave>
    IdentitiesOnly yes

Host wazuh
    HostName <IP_PRIVATO_WAZUH>
    User ubuntu
    IdentityFile ~/.ssh/<tua_chiave>
    IdentitiesOnly yes
    ProxyJump bastion
```

Gli IP cambiano a ogni nuova creazione delle VM: si leggono con `terraform output`.

### Tunnel per la Dashboard Wazuh

```bash
ssh -N -L 8443:<IP_PRIVATO_WAZUH>:443 bastion
```

`-N` tiene aperto solo il tunnel, senza shell: il terminale resta fermo ed è il comportamento previsto. La Dashboard è su `https://localhost:8443`. `./build.sh apply` stampa il comando con gli IP correnti.

## 10 dicembre 2026 — rimozione del timer ansible-pull (nessun impatto sul bastion)

Il bastion non esegue ansible-pull (`playbook = ""` in Terraform): riceve solo le chiavi SSH e gli strumenti. La rimozione del timer `ansible-pull-lab.timer` dalle altre VM non lo riguarda.

Cambia invece il modo di lavorare **dal** bastion verso le altre VM durante le sessioni di test manuali (dettagli in `VMWAF.md`, sezione del 10 dicembre 2026):

```bash
# sulla VM su cui si fanno prove a mano (es. WAF), all'inizio della sessione
sudo touch /etc/ansible-pull-lab.paused
# a fine sessione: togliere la pausa e riallineare la VM al repository
sudo rm /etc/ansible-pull-lab.paused
sudo systemctl start ansible-pull-lab.service
```

Il file di pausa funziona solo sulle VM create con il nuovo bootstrap. Sulle VM più vecchie si usa ancora `sudo systemctl stop ansible-pull-lab.timer`, finché il timer non viene rimosso dal ruolo `common`.
