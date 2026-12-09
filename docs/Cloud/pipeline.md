# Pipeline CI/CD

## CI

Il workflow `.github/workflows/ci.yml` verifica entrambi gli stack Terraform
(`Infrastructure/Terraform/terraform-lab` e `terraform-backend`) con `fmt`,
`validate` e Checkov (Terraform e Ansible), e controlla i playbook in
`dev/ansible` con `ansible-lint`. Il workflow CD richiama lo stesso job di
validazione prima di accedere ad AWS.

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
| `TF_STATE_KEY` | Chiave dello state, per esempio `dev/terraform.tfstate` |
| `TF_STATE_KMS_KEY_ID` | ARN della CMK del backend |
| `PROJECT` | Identificatore minuscolo del progetto, senza spazi |
| `AVAILABILITY_ZONE` | AZ nella regione selezionata |
| `TEAM_SSH_CIDRS` | Lista HCL di CIDR `/32`, per esempio `["203.0.113.10/32"]` |

Definire `BOOTSTRAP_PUBLIC_KEY` come **repository secret** (è la chiave
pubblica SSH, mai la privata). Limitare la trust policy OIDC al repository e
al branch che può eseguire il deploy. Il ruolo deve avere permessi minimi per
le risorse Terraform e accesso S3/KMS allo state.

Creare l'ambiente GitHub `dev` e configurare i reviewer richiesti prima di
usare il workflow: il gate di approvazione si trova tra `plan` e
`apply`/`destroy`.
Scaricare l'artifact `terraform-outputs-<run_id>` dopo un deploy per ottenere
`ansible-inventory.yml` e gli altri output. L'inventory usa il bastion come
`ProxyJump`; la configurazione delle VM continua a convergere con
`ansible-pull` avviato dal bootstrap, non tramite SSH dal runner GitHub.

Il plan Terraform è conservato come artifact privato per un giorno e contiene
dati di stato: limitarne l'accesso ai collaboratori autorizzati.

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

3. Verificare che il bootstrap abbia installato e avviato il timer sulle VM
   gestite e che i servizi principali siano attivi:

   ```sh
   ansible -i ansible-inventory.yml managed -b -m ansible.builtin.command \
     -a "systemctl is-active ansible-pull-lab.timer"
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
