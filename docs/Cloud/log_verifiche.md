# Log delle verifiche

Registro delle validazioni eseguite su Terraform, Checkov, pipeline e smoke
test. Aggiungere una sezione per ogni sessione di verifica, con comandi ed esiti
reali (exit code), senza riportare dati sensibili.

## 2026-12-10 — branch `checkov` (da `dev-terraform` `e6c0421` + merge di `dev` `ebd4aa4`)

Ambiente: Windows, Terraform 1.15.7, Checkov 3.3.8. Nessuna credenziale AWS:
`terraform plan`/`apply` e smoke test non eseguiti.

### Terraform

| Comando | Prima delle fix | Dopo le fix |
| --- | --- | --- |
| `terraform -chdir=Infrastructure/Terraform fmt -check -recursive` | 0 | 0 |
| `terraform -chdir=dev fmt -check -recursive` | 0 | 0 |
| `init -backend=false` + `validate` su `terraform-lab`, `terraform-backend`, `dev` | 0 / 0 | 0 / 0 |
| Validation delle variabili `terraform-lab` (plan su modulo di sole variabili, 10 casi) | — | 3 casi validi accettati, 7 casi di iniezione/valori errati rifiutati |
| Rendering di `templates/bootstrap.sh.tftpl` + `bash -n` | — | 0 `\r` nello user_data, `bash -n` exit 0 |

### Checkov (`.checkov.yaml`)

| Perimetro | Prima delle fix (config + regole custom) | Dopo le fix |
| --- | --- | --- |
| `Infrastructure/Terraform` (terraform) | 261 passed, 0 failed, 28 skipped | 261 passed, 0 failed, 28 skipped — exit 0 |
| `dev/ansible` (ansible) | 49 passed, **7 failed** (`CKV_LAB_5` ×6, `CKV_LAB_6` ×1), 4 skipped | 52 passed, 0 failed, 4 skipped — exit 0 |

Baseline con i comandi CI precedenti (senza config e senza regole custom):
`terraform-lab` 161/0/20, `terraform-backend` 63/0/8, `dev/ansible` 33/0/4,
tutti exit 0.

Regole custom `CKV_LAB_1..6` verificate anche su fixture negative: ogni regola
fallisce sul caso non conforme e passa su quello conforme.

Scansioni informative fuori dal gate:

- `github_actions` su `.github`: 163 passed, 1 failed (`CKV_GHA_7`, input
  `operation` di `workflow_dispatch`: rischio accettato, vedi `pipeline.md`).
- `secrets` sull'intero repository (escluso `node_modules`): nessun risultato;
  ricerca manuale di chiavi AWS, chiavi private e password: nessun risultato.
- `terraform` su `dev/` (ambiente di test, fuori dal gate): 25 failed, tra cui
  SSH aperto a `0.0.0.0/0` su bastion e WAF (`CKV_AWS_24`), IMDSv2 non
  obbligatorio (`CKV_AWS_79`), subnet pubblica con IP pubblico automatico
  (`CKV_AWS_130`), VPC senza flow log (`CKV2_AWS_11`). Già risolti in
  `terraform-lab`; da decidere con il team se correggere anche `dev/`.

### Ansible

- Parsing YAML con rilevamento delle chiavi duplicate su 33 file (vault
  cifrato escluso): tutti validi dopo le fix; prima delle fix
  `inventory/aws_ec2.yml` aveva la chiave `ansible_host` duplicata.
- `ansible-lint` non eseguito in locale (Ansible non gira su Windows e non è
  stato possibile installarlo in WSL): resta verificato dalla CI.

### Pipeline

- `ci.yml`: Checkov con `.checkov.yaml` e regole custom, Checkov pinnato a
  3.3.8, installazione delle collection Ansible prima di `ansible-lint`.
- `deploy.yml`: aggiunta `concurrency` per serializzare plan/apply su `dev`.
- Da verificare alla prima esecuzione su GitHub: job `validate` verde, poi
  `plan` → approvazione → `apply` → artifact `terraform-outputs-<run_id>`.

### Rischi residui (richiedono una decisione del team)

- `dev/tfplan-destroy.binary` è stato rimosso dal tracking ma resta nella
  cronologia Git di un repository pubblico: contiene lo state completo del
  18/11 (ID account, ARN, ID istanze, IP). Rimuoverlo dalla cronologia richiede
  una riscrittura (`git filter-repo`) e un force push concordati con tutti.
- `dev/ansible/group_vars/vault.yml` non viene mai caricato: il nome del file
  lo associa al gruppo `vault`, inesistente. Spostarlo in `group_vars/all/`
  farebbe fallire `ansible-pull` sulle VM senza `/etc/wazuh/ansible-vault-password`;
  oggi il ruolo `wazuh` genera la password sulla VM.
- Il Terraform di `dev/` (ambiente di test) espone SSH a `0.0.0.0/0` su bastion
  e WAF (default di `bastion_allowed_cidrs` e regola `ssh_internet`).
- Gli artifact della pipeline (plan, output, inventory) sono scaricabili da
  qualsiasi utente GitHub autenticato finché il repository è pubblico.
- `ansible.cfg` e `inventory/aws_ec2.yml` disattivano il controllo delle host
  key SSH (`host_key_checking = False`, `StrictHostKeyChecking=no`).
- Le cartelle `lab/` e `Infrastructure/Ansible/` sono bozze non usate da
  pipeline né da ansible-pull (`lab/infra/beckend.tf` usa `var.region` nel
  blocco backend, non valido): da archiviare o rimuovere.
