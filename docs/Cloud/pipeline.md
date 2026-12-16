# Pipeline CI/CD

## CI

Il workflow `.github/workflows/ci.yml` verifica entrambi gli stack Terraform
(`Infrastructure/Terraform/terraform-lab` e `terraform-backend`) con `fmt`,
`validate` e Checkov (Terraform e Ansible), e controlla i playbook in
`dev/ansible` con `ansible-lint`. Il workflow CD richiama lo stesso job di
validazione prima di accedere ad AWS.

### Gate Checkov

La configurazione è centralizzata in `.checkov.yaml` (root del repository):
framework `terraform` e `ansible`, perimetro `Infrastructure/Terraform` e
`dev/ansible`, regole custom caricate da `Infrastructure/Checkov/custom_checks`
(`external-checks-dir`, la cartella deve contenere `__init__.py`). Qualsiasi
check fallito blocca la pipeline (`soft-fail: false`). Comandi, identici in
locale e in CI:

```sh
checkov --config-file .checkov.yaml --directory Infrastructure/Terraform
checkov --config-file .checkov.yaml --directory dev/ansible
```

Si esegue un perimetro per volta perché Checkov 3.3.x, con più directory nella
stessa esecuzione, ripete nel report i risultati della prima. La CI usa
Checkov `3.3.8`, la versione con cui configurazione e regole sono verificate.

| ID | Regola di progetto (`docs/Cloud/guide/rules.md`) | Framework |
| --- | --- | --- |
| `CKV_LAB_1` | Ingress da Internet solo su 80/443 (il WAF è l'unico ingresso pubblico) | Terraform |
| `CKV_LAB_2` | SSH da indirizzi IP solo con CIDR `/32` (altrimenti SG come sorgente) | Terraform |
| `CKV_LAB_3` | Bucket S3 senza `force_destroy` (deletion protection del tfstate) | Terraform |
| `CKV_LAB_4` | Volume root EC2 cifrato con CMK dedicata (`kms_key_id`) | Terraform |
| `CKV_LAB_5` | `copy`/`template` con permessi espliciti (`mode`) | Ansible |
| `CKV_LAB_6` | Nessun download `curl`/`wget` in pipe (usare `get_url`) | Ansible |

Le eccezioni si dichiarano sulla risorsa o sul task con
`# checkov:skip=<ID>: motivazione`, mai disattivando check a livello globale.

`ansible-lint` richiede le collection elencate in `dev/ansible/requirements.yml`
(`pip install ansible-lint` porta solo `ansible-core`); la CI le installa con
`ansible-galaxy collection install -r dev/ansible/requirements.yml`.

## Deploy manuale su dev

`.github/workflows/deploy.yml` espone solo `apply` e `destroy` per l'ambiente
`dev`; `prod` non è configurato. Entrambe le operazioni seguono questo flusso:

1. Validazione CI.
2. OIDC verso il ruolo AWS e generazione di un piano Terraform usando il backend
   S3 cifrato.
3. Attesa dell'approvazione configurata sull'ambiente GitHub `dev`.
4. Applicazione del piano approvato. Dopo `apply`, gli output Terraform e
   `ansible_inventory` sono pubblicati come artifact a breve durata.

L'infrastruttura usa il lockfile nativo S3 (`use_lockfile = true`), non una
DynamoDB lock table. Il workflow costruisce `backend.hcl` sul runner: non
salvare il file con i parametri reali nel repository.

### Configurazione GitHub

Definire queste **repository variables**:

| Nome | Contenuto |
| --- | --- |
| `AWS_ACCOUNT_ID` | ID a 12 cifre dell'account dev |
| `AWS_ROLE_ARN` | ARN del ruolo IAM assunto tramite OIDC, nello stesso account |
| `AWS_REGION` | Regione AWS |
| `TF_STATE_BUCKET` | Bucket S3 creato da `terraform-backend`, con prefisso `PROJECT-dev-` |
| `TF_STATE_KEY` | Chiave dello state `<state_key_prefix>/terraform.tfstate`, per esempio `lab/terraform.tfstate`: il prefisso deve coincidere con `state_key_prefix` di `terraform-backend`, perché la policy IAM `tfstate-access` concede lettura/scrittura solo sotto quel prefisso |
| `TF_STATE_KMS_KEY_ID` | ARN della CMK del backend |
| `PROJECT` | Identificatore minuscolo del progetto, senza spazi |
| `AVAILABILITY_ZONE` | AZ nella regione selezionata |
| `TEAM_SSH_CIDRS` | Lista HCL di CIDR `/32`, per esempio `["203.0.113.10/32"]` |

Definire `BOOTSTRAP_PUBLIC_KEY` come **repository secret** (è la chiave
pubblica SSH, mai la privata). Limitare la trust policy OIDC al repository e
al branch che può eseguire il deploy. Il ruolo deve avere permessi minimi per
le risorse Terraform e accesso S3/KMS allo state.

Variabili e secret vanno definiti a livello di **repository**, non di ambiente:
il job `plan` non è legato all'ambiente `dev` e non vedrebbe valori definiti
solo lì. Per lo stesso motivo il `sub` del token OIDC è diverso tra i job
(`repo:<owner>/<repo>:ref:refs/heads/<branch>` per `plan`,
`repo:<owner>/<repo>:environment:dev` per `apply`/`destroy`): la trust policy
del ruolo deve accettare entrambi e nient'altro.

Creare l'ambiente GitHub `dev` e configurare i reviewer richiesti prima di
usare il workflow: il gate di approvazione si trova tra `plan` e
`apply`/`destroy`. Nelle impostazioni dell'ambiente limitare anche i
**deployment branches** al branch di deploy: `workflow_dispatch` può essere
avviato da qualsiasi branch. Il workflow usa `concurrency` (`terraform-dev`):
un secondo avvio resta in coda finché il precedente non termina.

L'input `operation` (`apply`/`destroy`) di `workflow_dispatch` è segnalato dal
check `CKV_GHA_7` di Checkov (framework `github_actions`, fuori dal gate):
è un rischio accettato, perché l'input è una `choice` chiusa, passa agli step
solo tramite variabile d'ambiente e ogni esecuzione richiede l'approvazione
dell'ambiente `dev`.
Scaricare l'artifact `terraform-outputs-<run_id>` dopo un deploy per ottenere
`ansible-inventory.yml` e gli altri output. L'inventory usa il bastion come
`ProxyJump`; la configurazione delle VM continua a convergere con
`ansible-pull` avviato dal bootstrap, non tramite SSH dal runner GitHub.

Il plan Terraform è conservato come artifact per un giorno e contiene dati di
stato (ID account, ARN, IP, user_data). Gli artifact non sono privati: in un
repository pubblico li può scaricare qualsiasi utente GitHub autenticato.
Finché il repository resta pubblico valutare la cifratura del plan prima
dell'upload (es. con un secret dedicato) o un repository privato. Non salvare
mai piani Terraform nel repository (`.gitignore` esclude `tfplan*`).

### Bootstrap e smoke test dopo il deploy

1. Scaricare `terraform-outputs-<run_id>` e usare il file
   `ansible-inventory.yml` come inventory dinamico generato da Terraform.
2. Assicurarsi che la chiave privata corrispondente alle chiavi pubbliche
   configurate sia disponibile localmente all'utente SSH, poi verificare
   risoluzione e raggiungibilità:

   ```sh
   ansible-inventory -i ansible-inventory.yml --graph
   ansible -i ansible-inventory.yml managed -m ansible.builtin.ping
   ```

3. Verificare che il primo giro di ansible-pull sia terminato sulle VM gestite
   (dal 10/12/2026 non c'è più il timer) e che i servizi principali siano attivi:

   ```sh
   ansible -i ansible-inventory.yml managed -b -m ansible.builtin.command \
     -a "systemctl show -p Result ansible-pull-lab.service"
   ansible -i ansible-inventory.yml waf -b -m ansible.builtin.command \
     -a "systemctl is-active wazuh-agent"
   ansible -i ansible-inventory.yml juice -b -m ansible.builtin.command \
     -a "systemctl is-active wazuh-agent"
   ansible -i ansible-inventory.yml wazuh -b -m ansible.builtin.command \
     -a "systemctl is-active wazuh-manager"
   ```

4. Recuperare `waf_public_ip` dagli output Terraform e controllare la risposta
   del reverse proxy:

   ```sh
   curl --fail --show-error --retry 12 --retry-delay 10 \
     "http://${WAF_PUBLIC_IP}/" --output /dev/null
   ```

   Consultare l'output `wazuh_dashboard_tunnel` per aprire il tunnel SSH e
   verificare dalla dashboard che gli agent WAF e Juice Shop siano connessi.
   Se un controllo fallisce, consultare `/var/log/bootstrap.log` e
   `/var/log/ansible-pull.log` sulla VM tramite l'inventory/bastion; non
   ignorare l'errore o ripetere l'apply senza prima identificarne la causa.
