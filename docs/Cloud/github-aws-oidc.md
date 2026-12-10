# GitHub Actions e AWS tramite OIDC

Il workflow su `dev` ottiene credenziali AWS temporanee. La trust policy richiede
l'audience `sts.amazonaws.com` e il subject del repository e del branch `dev`.
La policy del ruolo consente solo `s3:ListBucket` sul bucket del backend con il
prefisso della chiave Terraform. Il workflow verifica la sessione STS e
l'autorizzazione S3 senza leggere il contenuto dello stato. Il controllo S3
può riuscire anche se lo stato non è ancora stato creato.

## Attivazione

1. In `Infrastructure/Terraform/Backendtf`, aggiungi al file di variabili
   locale `github_oidc = {}`. Se il provider
   `token.actions.githubusercontent.com` esiste già nell'account e accetta
   `sts.amazonaws.com`, usa `github_oidc = { create_provider = false }`.
   La trust policy usa il subject predefinito di questo repository, con gli ID
   del proprietario e del repository. Conserva gli ARN del team già configurati in
   `allowed_principal_arns`, incluso il principal che esegue il bootstrap.
2. Dallo stesso stato Terraform usato per il backend, esegui `terraform plan`.
   Verifica il provider OIDC, il ruolo di verifica e l'aggiunta del suo ARN
   all'elenco dei principal S3 autorizzati. Dopo l'approvazione del piano,
   applicalo con le credenziali AWS del team.
3. Leggi `terraform output -json github_aws_backend_check_variables` e
   aggiungi i quattro valori in **Settings → Secrets and variables → Actions
   → Variables** del repository. Il primo push su `dev` successivo
   all'installazione del workflow e alla configurazione delle variabili avvia
   il controllo. L'avvio manuale è disponibile quando il file del workflow
   è presente anche sul branch predefinito. In quel caso seleziona `dev`.

La policy già esistente per il team gestisce lo stato Terraform separatamente.
Per automatizzare un futuro deploy servirà un ruolo dedicato con policy per
le risorse del laboratorio e un flusso di approvazione.
