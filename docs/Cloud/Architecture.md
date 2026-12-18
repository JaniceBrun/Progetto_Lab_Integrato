# Componenti dell'architettura

Laboratorio integrato Cloud Security & DevSecOps su AWS: una web application vulnerabile viene costruita, attaccata e difesa.

## Rete

| Componente | Ruolo |
| --- | --- |
| VPC (`10.0.0.0/16`) | Rete privata che contiene tutto il laboratorio |
| Subnet pubblica (`10.0.1.0/24`) | Ospita VM WAF, VM bastion e NAT Gateway |
| Subnet privata (`10.0.2.0/24`) | Ospita VM Juice Shop e VM Wazuh, non raggiungibili da Internet |
| Internet Gateway | Collega la subnet pubblica a Internet (route `0.0.0.0/0`) |
| NAT Gateway | In subnet pubblica, permette alle VM private di uscire verso Internet (pacchetti, immagini Docker). Solo traffico iniziato dall'interno |
| Elastic IP | IP pubblico fisso per VM WAF e VM bastion |
| Security Group | Un SG per ruolo (`waf`, `juice`, `wazuh`, `bastion`); le regole usano come sorgente altri SG, non indirizzi IP |

## Macchine virtuali (Ubuntu)

| VM | Subnet | Software | Funzione |
| --- | --- | --- | --- |
| WAF | Pubblica | Nginx + ModSecurity + OWASP Core Rule Set, Wazuh agent | Reverse proxy, unico punto di ingresso pubblico (porte 80/443). Inoltra a Juice Shop sulla porta 3000 |
| Bastion | Pubblica | SSH | Unico punto di accesso amministrativo alle VM private (porta 22 solo dagli IP del team) |
| Juice Shop | Privata | Docker (`bkimminich/juice-shop`), Wazuh agent | Applicazione web vulnerabile, bersaglio degli attacchi. Accetta traffico solo dal WAF |
| Wazuh | Privata | Wazuh Manager, Indexer, Dashboard | SIEM: raccoglie i log (porte 1514/1515), applica le regole di detection e mostra i dashboard. Dimensionata con più RAM (4-8 GB) |

## Flussi di rete

- **Utenti e attaccanti**: Internet → Internet Gateway → WAF → Juice Shop (porta 3000).
- **Accesso del team**: PC → bastion → VM private, con SSH `ProxyJump`. La dashboard Wazuh si raggiunge con tunnel SSH verso la porta 443.
- **Log**: gli agent su WAF e Juice Shop inviano i log a Wazuh (porte 1514/1515).
- **Uscita Internet delle VM private**: route `0.0.0.0/0` verso il NAT Gateway.

## Fasi attacco e difesa

Il WAF resta sempre davanti a Juice Shop, senza modificare la rete tra le fasi:

- **Fase Red Team**: ModSecurity in `SecRuleEngine DetectionOnly`. Gli attacchi passano e vengono solo registrati.
- **Fase Blue Team**: ModSecurity in `SecRuleEngine On`. Gli stessi attacchi vengono bloccati.

## Strumenti di automazione

| Strumento | Uso | Dove gira |
| --- | --- | --- |
| Terraform | Crea rete, Security Group, VM, KMS e VPC Flow Logs (`Infrastructure/Terraform/terraform-lab`) | PC del team |
| Checkov | Scansiona il codice Terraform e Ansible prima del deploy, con configurazione in `.checkov.yaml` e regole custom `CKV_LAB_*` in `Infrastructure/Checkov/custom_checks` | PC del team / CI |
| Ansible (YAML) | Installa e configura le componenti con ruoli `common`, `juice`, `waf`, `wazuh`, `wazuh_agent` | Sulle VM stesse, in modalità **pull**: cloud-init installa `ansible-pull` come servizio systemd, eseguito al primo avvio e poi su richiesta (timer ogni 15 minuti rimosso il 10/12/2026) |
| S3 | Conserva il tfstate (versioning, cifratura, Block Public Access, lock con `use_lockfile`) | Fuori dalla VPC, creato con un mini progetto Terraform separato (`Infrastructure/Terraform/terraform-backend`) |
| GitHub Actions | CI con `fmt`, `validate`, Checkov e `ansible-lint`; CD manuale solo per `dev`, con OIDC, piano e approvazione prima dell'apply | `.github/workflows/` |

### Convenzioni e trasferimento dei dati

- I nomi delle risorse seguono `project-environment-risorsa`; `project` ed
  `environment` sono input Terraform, in minuscolo e separati da trattini.
- Gli input stabili (regione, AZ, progetto, ambiente, CIDR SSH e chiave pubblica)
  provengono da variabili Terraform/GitHub. Gli IP e gli ID assegnati da AWS
  sono output Terraform, non valori di configurazione hardcoded.
- Il backend usa il bucket S3, la CMK e il lockfile nativo S3. L'accesso è
  ristretto tramite policy IAM e policy del bucket; non è configurata una
  DynamoDB lock table.
- `ansible_inventory` è un output runtime generato da Terraform. Include i gruppi
  `bastion`, `waf`, `juice` e `wazuh`, e usa il bastion come `ProxyJump` per i
  nodi gestiti. La CI/CD lo pubblica come artifact dopo l'apply; il bootstrap
  delle VM usa invece `ansible-pull`.

## Accessi

- **AWS**: un utente IAM (o SSO) per ciascun collega, con MFA. Accesso al bucket tfstate limitato dalle policy IAM.
- **VM**: ogni persona ha la propria coppia di chiavi SSH; le private restano sui PC. Terraform registra una chiave pubblica di bootstrap come key pair EC2 e installa le chiavi pubbliche del team (`team_ssh_public_keys`) su tutte le VM via cloud-init; il ruolo Ansible `common` aggiunge a ogni giro di `ansible-pull` le chiavi presenti in `dev/ssh_keys/*.pub` (un file per persona, nessuna chiave scritta nel codice dei ruoli). Le validation Terraform rifiutano chiavi con apici o a-capo, che finirebbero nello script di bootstrap.
- **Pipeline CI/CD**: OIDC per l'accesso ad AWS, senza chiavi statiche. Solo
  `dev` è abilitato; l'ambiente GitHub deve avere reviewer configurati per
  approvare l'apply.


## Aggiornamento 18 dicembre 2026 — WAF in HTTPS

Il WAF resta l'unico punto di ingresso pubblico, ma il traffico applicativo è ora solo HTTPS: la porta 443 (certificato autofirmato generato da Ansible) inoltra a Juice Shop sulla 3000 passando per ModSecurity, mentre la porta 80 risponde solo con redirect 301 verso `https://`. Utenti e Red Team usano lo stesso ingresso: `https://<IP_PUBBLICO_WAF>`.
