# To Do - Progetto Lab Integrato

## Priorità 1: allineamento architettura e repository

- [x] Verificare la struttura finale del repository e definire la cartella di lavoro Terraform definitiva: `Infrastructure/Terraform/terraform-lab` (+ `terraform-backend` per lo state); `dev/` resta l'ambiente di test
- [x] Decidere il modello di naming standard per risorse, ambiente e project (`project-environment-*`) e mantenerlo coerente in tutti i moduli
- [x] Confermare che i valori di input stabili siano gestiti come variabili per workflow e non come output hardcoded
- [x] Stabilire il flusso di backend Terraform dedicato: bucket S3 state, locking, cifratura e policy IAM
- [x] Documentare la convenzione di output runtime vs input statici per pipeline e Ansible

## Priorità 2: correttezza Terraform

- [x] Validare i moduli Terraform per VPC, subnet, route table, NAT, Internet Gateway, EIP, KMS e security groups (`validate` + Checkov 261 passed / 0 failed, vedi `docs/Cloud/log_verifiche.md`)
- [x] Controllare coerenza tra `main.tf`, `variables.tf`, `outputs.tf` e i moduli figli
- [x] Verificare i nomi di risorse, `depends_on`, `for_each` e riferimenti tra moduli
- [x] Controllare eventuali incongruenze di naming tra `app`, `juiceshop`, `waf`, `bastion`, `wazuh` e i ruoli attesi dal progetto (nessuna incongruenza funzionale: Terraform/SG/inventory usano `juice`, il playbook è `juiceshop.yml` con mappatura esplicita in `locals.vms`; `rules.md` chiama ancora `app` l'SG di Juice Shop)
- [x] Verificare che i Security Group rispettino la policy di least privilege e il pattern “SG come sorgente” previsto dal progetto
- [x] Verificare eventuali lacune su egress/ingress per NAT, bastion, WAF e Wazuh
- [ ] Eseguire `terraform fmt`, `terraform init`, `terraform validate` e `terraform plan` in modo locale/CI (`fmt`/`init`/`validate` eseguiti in locale con esito 0; `plan` richiede credenziali AWS: da eseguire con la pipeline CD)

## Priorità 3: pipeline CI/CD e variabili di deploy

- [x] Allineare la pipeline CI a real path del progetto e ai file Terraform esistenti
- [x] Correggere i workflow di GitHub Actions per usare i directory Terraform corretti
- [x] Definire i secrets e le variabili di ambiente richiesti dal deploy: account AWS, bucket tfstate, lock file S3, OIDC role, project, environment, region
- [x] Definire la logica di passaggio dei valori dinamici tra Terraform e workflow (`terraform output -json` / artifacts)
- [x] Disabilitare placeholder non definiti per prod, mantenere solo ambienti validi e verificati
- [x] Aggiungere gestione esplicita del backend Terraform nel workflow CD
- [x] Verificare che la pipeline includa il gate Checkov prima del deploy
- [x] Verificare il flusso `plan` -> approvazione -> `apply` -> output -> inventory Ansible

## Priorità 4: preparazione Ansible e inventory

- [x] Definire lo schema dell’inventory generato da Terraform per WAF, bastion, Juice Shop e Wazuh
- [x] Verificare che le variabili Ansible usate in `ansible_inventory` siano coerenti con i nomi host e le regole di rete
- [x] Verificare i ruoli e i gruppi Ansible previsti (`waf`, `juice`, `wazuh`, `bastion`)
- [x] Definire come il bastion funge da jump host e come si realizza `ProxyJump` in modo sicuro
- [x] Preparare i passi di bootstrap e smoke test successivi al deploy

## Priorità 5: sicurezza e compliance

- [x] Verificare che non ci siano segreti hardcoded né valori sensibili in repository (Checkov `secrets` + ricerca manuale: nessun segreto; rimosso dal tracking `dev/tfplan-destroy.binary`, piano con snapshot completo dello state, e tolte le chiavi pubbliche scritte nel ruolo `common`. Il piano resta nella cronologia Git: vedi rischi residui in `docs/Cloud/log_verifiche.md`)
- [x] Controllare che IAM, KMS, S3 e bucket tfstate rispettino best practice AWS e least privilege (Checkov 0 failed; aggiunta condizione `aws:SourceAccount` alla trust policy del ruolo Flow Logs)
- [ ] Verificare l’uso di MFA, OIDC e accessi minimizzati (OIDC e permessi dei job verificati nei workflow; MFA, trust policy OIDC e deployment branches dell'ambiente `dev` sono configurazioni AWS/GitHub non verificabili dal repository)
- [x] Esaminare il rispetto delle best practice Checkov e correggere le violazioni rilevate (`.checkov.yaml` + regole custom `CKV_LAB_1..6`; 7 violazioni Ansible corrette)
- [ ] Documentare requisiti, rischi e mitigazioni per ambiente dev/prod

## Priorità 6: documentazione e tracciabilità

- [x] Aggiornare la documentazione di architettura con lo stato finale delle scelte implementate
- [x] Inserire nel repository memory/decision log le scelte rilevanti e le motivazioni tecniche
- [x] Mantenere un log di verifiche eseguite: validazioni Terraform, Checkov, pipeline e smoke test (`docs/Cloud/log_verifiche.md`; gli smoke test vanno aggiunti dopo il primo deploy)
- [x] Verificare la corrispondenza tra documentazione, codice e pipeline (`pipeline.md` e `Architecture.md` allineati a `.checkov.yaml`, regole custom, prefisso `TF_STATE_KEY` e gestione chiavi SSH)

## Sequenza consigliata di esecuzione

1. Allineare la struttura repository + path Terraform + backend
2. Verificare i moduli Terraform e la loro coerenza di naming / variabili / output
3. Correggere pipeline CI/CD in base alla reale struttura del progetto
4. Validare `terraform init`, `validate`, `plan` e Checkov
5. Preparare inventory Ansible & deployment post-apply
6. Documentare decisioni, rischi e verifiche finali

## Stato corrente

- [x] Analisi iniziale del repository
- [x] Verifica di coerenza tra architettura, regole e struttura Terraform
- [x] Identificazione dei punti critici: path pipeline, placeholder AWS, uscita di valori dinamici da Terraform e allineamento ingresso/uscita dati
- [x] Aggiustamento della struttura pipeline e Terraform
- [ ] Validazione end-to-end di plan/apply e output

> 2026-12-10 (branch `checkov`): `fmt`/`init`/`validate` e Checkov (Terraform e
> Ansible, con `.checkov.yaml` e regole custom) eseguiti in locale con esito
> positivo, vedi `docs/Cloud/log_verifiche.md`. Restano da eseguire in CI/AWS
> `ansible-lint`, `terraform plan`/`apply` e gli smoke test: non sono disponibili
> credenziali AWS né la configurazione GitHub OIDC.
