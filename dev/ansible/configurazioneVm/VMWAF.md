# VM WAF

## Stato documentato

Data di configurazione: 19 novembre 2026.

## Cosa installa il user data Terraform

Il bootstrap comune installa:

- Git e Ansible.
- Script `/usr/local/bin/ansible-pull-lab`.
- Timer systemd che esegue ansible-pull ogni 15 minuti.
- Repository remoto `JaniceBrun/Progetto_Lab_Integrato` sul branch `janice-synctest`.
- Playbook `testtf2/ansible/waf.yml`.
- IP privato Wazuh come `wazuh_manager_ip`.
- IP privato Juice Shop come `juiceshop_ip`.
- Chiavi SSH pubbliche condivise.

La VM WAF è in subnet pubblica con Elastic IP e security group dedicato. Le porte aperte verso internet sono SSH 22, HTTP 80 e HTTPS 443.

## Installazioni gestite da Ansible

Il playbook attivo è `testtf2/ansible/waf.yml`.

Roles attivi:

1. `waf`.
2. `wazuh_agent`.

Il ruolo `waf` installa:

- nginx.
- ModSecurity 2 tramite `libnginx-mod-security2`.
- Git.
- OWASP CRS nel repository `/etc/nginx/modsecurity-crs`.
- Configurazione CRS di esempio copiata in `/etc/modsecurity/crs-setup.conf`.
- Configurazione `/etc/modsecurity/modsecurity.conf`.
- Vhost nginx in `/etc/nginx/sites-available/default`.

## Configurazione nginx

Il vhost attuale:

- Ascolta sulla porta 80.
- Attiva ModSecurity nel server.
- Usa `/etc/modsecurity/modsecurity.conf`.
- Effettua proxy verso `http://<IP_PRIVATO_JUICE_SHOP>:3000`.
- Propaga `Host`, `X-Real-IP` e `X-Forwarded-For`.

Il passaggio all'IP privato Juice sostituisce i vecchi endpoint/host fissi e permette alle VM di comunicare nella stessa VPC.

## Stato ModSecurity attuale

Configurazione attuale: traffico permesso.

`modsec_engine` è impostato su `Off` nel gruppo `ansible/group_vars/all.yml`, quindi il template genera:

```text
SecRuleEngine Off
```

Permangono l'accesso al body, i limiti di protezione, l'audit engine `RelevantOnly` e il log in `/var/log/modsec_audit.log`. Questa impostazione permette tutto il traffico per consentire l'uso del laboratorio finché non vengono create/rate regole di blocco.

## Configurazione Wazuh Agent

L'agente monitora:

- `/var/log/nginx/access.log` con formato syslog.
- `/var/log/nginx/error.log` con formato syslog.
- `/var/log/modsec_audit.log` con formato JSON.

L'indirizzo Manager è impostato tramite `wazuh_manager_ip`, fornito da Terraform.

## Storico decisioni e cambiamenti

### 19 novembre 2026

- Individuata causa iniziale dell'assenza del reverse proxy: il ruolo `waf` era commentato nel playbook.
- Attivato il ruolo `waf`.
- Attivato il ruolo `wazuh_agent` nello stesso run.
- Aggiunta la variabile `juiceshop_ip` al bootstrap Terraform e ad `ansible-pull`.
- Configurato il proxy verso l'IP privato Juice Shop invece di usare una configurazione fissa o il diretto pubblico.
- Impostato ModSecurity su `Off` per consentire tutto il traffico durante questa fase.
- Le porte `80` e `3000` restano aperte dal security group; nessuna regola ModSecurity attuale blocca la richiesta.

### 30 novembre 2026 — modifica bootstrap Wazuh documentata

È stata aggiornata la sequenza del ruolo Wazuh utilizzato dal laboratorio: il blocco persistente `cluster.blocks.create_index` viene ora rimosso subito dopo la verifica health dell'Indexer, evitando che la Dashboard resti bloccata prima della creazione dell'indice `.kibana`. Il bootstrap configura inoltre lo swap da 2 GB e `vm.swappiness=10` prima dell'avvio dei servizi Wazuh. Non sono state modificate configurazioni WAF, Wazuh Agent o ModSecurity.

### Modifiche future da registrare

Ogni futura regola ModSecurity deve essere documentata in questa sezione con data, regola aggiunta, modalità Detection/Blocking e risultato testato.

## Comandi di verifica

```bash
sudo systemctl status ansible-pull-lab.timer
sudo systemctl start ansible-pull-lab.service
sudo systemctl status ansible-pull-lab.service
sudo tail -n 200 /var/log/ansible-pull.log
sudo nginx -t
sudo systemctl status nginx --no-pager
sudo ss -lntp | grep -E ':(80|443)\b'
curl -I http://127.0.0.1/
curl -I http://<IP_PRIVATO_JUICE>:3000/
sudo grep -n 'SecRuleEngine' /etc/modsecurity/modsecurity.conf
sudo systemctl status wazuh-agent --no-pager
sudo tail -n 100 /var/ossec/logs/ossec.log
sudo ls -l /var/log/nginx/access.log /var/log/nginx/error.log /var/log/modsec_audit.log
sudo tail -n 100 /var/log/nginx/access.log
sudo tail -n 100 /var/log/nginx/error.log
```

Dall'esterno:

```bash
curl -I http://<IP_PUBBLICO_WAF>/
```

## 9 dicembre 2026 — modifiche dal 30 novembre

Riepilogo delle modifiche introdotte dopo l'ultima sessione documentata (commit dal 30/11 al 10/12).

### Rete e Terraform

- Il WAF è ora l'**unico ingresso pubblico** dell'applicazione: Juice Shop è in subnet privata e accetta la porta 3000 solo dal security group del WAF.
- Security group in ingresso: 80 e 443 da Internet, 22 dal bastion e 22 da Internet (SSH diretto del team).
- Security group in uscita: 3000 verso Juice Shop, 1514/1515 verso Wazuh, 80/443 verso Internet.
- Elastic IP fisso del WAF esposto nell'output `waf_public_ip`.

### Bootstrap (user data)

Stesse modifiche del bootstrap comune (vedi `VMJuice.md`): chiavi del team da `dev/ssh_keys/*.pub`, nessuna key pair AWS, logrotate per il log di ansible-pull, lock con `flock`, primo giro tramite systemd e branch `dev`.

### ModSecurity

- **Correzione della documentazione:** `SecRuleEngine` risulta impostato su `On` (`roles/waf/defaults/main.yml`, `modsec_engine: "On"`), non `Off` come indicato nella sezione del 19 novembre.
- Aggiunte al template `modsecurity.conf.j2` le regole di parsing del body prima dell'OWASP CRS:
  - `200000`: body XML (`Content-Type` xml) analizzato con il processore XML;
  - `200001`: body JSON (`Content-Type: application/json`) analizzato con il processore JSON;
  - `200002`: se il parsing del body fallisce (`REQBODY_ERROR`), la richiesta viene bloccata con HTTP 400.

### Integrazione con Wazuh

Sul Manager Wazuh sono state installate regole dedicate all'audit log JSON di ModSecurity inviato dall'agente del WAF (dettagli in `VMWazuh.md`).

### Ruolo `common`

Pulizia della cache APT prima e dopo l'upgrade; riavvio di SSH tramite handler, solo se `sshd_config` cambia.

### Verifica

```bash
sudo grep -nE 'SecRuleEngine|id:20000[0-2]' /etc/modsecurity/modsecurity.conf
sudo nginx -t
curl -I http://127.0.0.1/
# test di blocco (atteso 400): JSON non valido
curl -s -o /dev/null -w '%{http_code}\n' -H 'Content-Type: application/json' -d '{bad' http://127.0.0.1/
sudo tail -n 20 /var/log/modsec_audit.log
```

## 10 dicembre 2026 — regole WAF personalizzate (Socket.IO, anti-brute-force) e rimozione del timer ansible-pull

Le regole sono state provate prima **a mano via SSH** sulla VM WAF, con il timer di ansible-pull fermato per evitare che sovrascrivesse le prove. Poi sono state riportate nel ruolo `waf`. Questa sezione descrive cosa è emerso dalla sessione e cosa è stato cambiato nel repository.

### 1. Stato di partenza verificato sulla VM

| Verifica | Esito |
|---|---|
| `sudo nginx -t` / `systemctl status nginx` | sintassi OK, nginx `active (running)`, ModSecurity-nginx v1.0.3 con 791 regole |
| `SecRuleEngine` | `On`; presenti le regole 200000–200002 (parsing del body XML/JSON, errore → 400) |
| `curl -I http://127.0.0.1/` | 200 |
| XSS `q=<script>alert(1)</script>` | 403 |
| SQLi `q=' OR 1=1--` | 403 |
| Path traversal `f=../../etc/passwd` | 403 |
| Socket.IO: `POST /socket.io/?EIO=4&transport=polling` con `Content-Type: text/plain;charset=UTF-8` | **403 (falso positivo)** |

Dall'audit log (`/var/log/modsec_audit.log`, letto con `jq`) le richieste Socket.IO bloccate avevano tutte le regole `920350`, `920420` e `949110`:

- **920420**: Content-Type non ammesso dal CRS (`text/plain`). Gravità CRITICAL, 5 punti.
- **920350**: Host header uguale a un indirizzo IP. Gravità WARNING, 3 punti. Scatta perché il WAF si raggiunge tramite IP (non c'è un nome DNS).
- **949110**: regola di blocco finale, scatta quando il punteggio raggiunge la soglia di 5.

Il file CRS effettivamente usato è `/etc/nginx/modsecurity-crs/crs-setup.conf`, non `/etc/modsecurity/crs-setup.conf`: quest'ultimo percorso non esiste. Al suo interno le impostazioni non commentate sono `SecDefaultAction` (modalità anomaly scoring, paranoia level 1, soglia 5) e la regola `900990`, che imposta `tx.crs_setup_version`.

> **Correzione (18/12/2026):** in una prima versione di questa nota si diceva che `SecDefaultAction` fosse l'unica impostazione attiva. Nel `crs-setup.conf.example` del CRS v4 è attiva anche la `900990`, ed è obbligatoria: senza di essa la regola `901001` del CRS segnala che la configurazione manca e blocca le richieste. Le altre impostazioni (paranoia level, soglie, Content-Type ammessi) restano commentate e valgono i default del CRS. Per verificarlo sulla VM: `grep -nvE '^\s*(#|$)' /etc/nginx/modsecurity-crs/crs-setup.conf`.

### 2. Modifiche fatte a mano sulla VM

Prima delle modifiche sono stati fatti due backup: `/etc/modsecurity/modsecurity.conf.bak` e `.bak2`. Dopo ogni modifica sono stati eseguiti `sudo nginx -t && sudo systemctl reload nginx`.

```apache
Include /etc/nginx/modsecurity-crs/crs-setup.conf

SecRule REQUEST_URI "@beginsWith /socket.io/" \
    "id:10001,phase:1,pass,nolog,ctl:ruleRemoveById=920420"

Include /etc/nginx/modsecurity-crs/rules/*.conf

SecRuleRemoveById 920350
SecAction "id:10002,phase:1,pass,nolog,initcol:ip=%{REMOTE_ADDR}"

SecRule REQUEST_METHOD "@streq POST" \
  "id:10003,phase:1,pass,nolog,chain,setvar:ip.login_attempts=+1,expirevar:ip.login_attempts=60"
  SecRule REQUEST_URI "@beginsWith /login" "t:none"

SecRule IP:LOGIN_ATTEMPTS "@gt 5" \
  "id:10004,phase:1,deny,status:429,log,msg:'Brute force attempt blocked on login endpoint'"
```

Una variante precedente con la variabile `ip.bf_counter` è stata scritta ma non risulta sul server. Fa fede la versione con `ip.login_attempts` qui sopra, letta con `grep` e `tail` sul file.

Risultati dopo le modifiche:

- Socket.IO: **400** invece di 403. Il 400 arriva da Juice Shop (la richiesta di test non ha una sessione valida), non dal WAF. Dopo il reload delle 14:35:16 l'audit log non contiene più richieste Socket.IO bloccate con 403.
- XSS, SQLi e path traversal: ancora **403**.
- 7 `POST /login` di seguito: i primi 6 rispondono 200, il 7° risponde **429**.
- Subito dopo, **anche Socket.IO e XSS rispondono 429**: vedi problema (a) qui sotto.

### 3. Problemi emersi dalla sessione e corretti nella versione Ansible

a) **La regola 10004 bloccava tutto il sito.** Controllava solo il contatore, senza filtrare URI e metodo. Dopo 6 tentativi di login, ogni richiesta di quell'IP riceveva 429 per 60 secondi. In più, anche le richieste bloccate aumentavano il contatore e facevano ripartire la scadenza: chi continuava a provare restava bloccato per sempre.
   → Ora 10004 è una catena `POST` + URI di login + contatore, e viene valutata **prima** dell'incremento (10003). Le richieste bloccate quindi non fanno ripartire la finestra.

b) **`/login` non è l'endpoint di login di Juice Shop.** Il login reale è `POST /rest/user/login`. Il 200 restituito da `POST /login` è solo la risposta generica dell'applicazione, quindi la regola provata non proteggeva il login vero.
   → Il percorso è ora una variabile (`modsec_bruteforce_login_path`) con default `/rest/user/login`.

c) **`SecRuleRemoveById 920350` vale per tutto il sito: è una decisione di progetto, non una soluzione provvisoria.** Il WAF non ha un nome DNS ed è raggiungibile solo tramite IP pubblico, quindi la 920350 (Host numerico, WARNING, 3 punti) dà solo falsi positivi. Insieme alla 920420 (Content-Type `text/plain`, 5 punti) portava il traffico Socket.IO oltre la soglia 949110 e quindi al 403. La rimozione è dichiarata nella lista `modsec_removed_rule_ids` (`roles/waf/defaults/main.yml`) e caricata dopo il CRS da `custom-after-crs.conf`.
   - Effetto: dai log, e quindi da Wazuh, sparisce solo il segnale "Host numerico". Le regole di rilevamento di XSS, SQLi, path traversal e la valutazione finale 949110 restano attive (test: 403).
   - L'esclusione della 920420 resta limitata a `/socket.io/`: sul resto del sito la 920420 è attiva.
   - **Quando riattivarla:** solo se al WAF verrà associato un nome di dominio. In quel caso si toglie `920350` da `modsec_removed_rule_ids` e si rifanno i test di Socket.IO.

d) **Da verificare: contatori e worker nginx.** Con 2 worker nginx, è possibile che la collezione `ip` di libmodsecurity3 non sia condivisa tra i worker. Questo spiegherebbe il blocco al 7° tentativo invece che al 6°. Se i test confermano il problema, l'alternativa è `limit_req` di nginx (risposta 429) su `location = /rest/user/login`.

### 4. Implementazione nel ruolo `waf`

Le regole personalizzate sono ora in **due template separati**, inclusi da `modsecurity.conf` nell'ordine richiesto dal CRS:

```text
Include /etc/nginx/modsecurity-crs/crs-setup.conf   # 1. impostazioni CRS
Include /etc/modsecurity/custom-before-crs.conf      # 2. esclusioni runtime (ctl:ruleRemoveById)
Include /etc/nginx/modsecurity-crs/rules/*.conf      # 3. regole OWASP CRS
Include /etc/modsecurity/custom-after-crs.conf       # 4. SecRuleRemoveById + regole del progetto
```

| File nel repository | Sulla VM | Contenuto |
|---|---|---|
| `roles/waf/templates/modsecurity-before-crs.conf.j2` | `/etc/modsecurity/custom-before-crs.conf` | 10001 (esclusione Socket.IO) |
| `roles/waf/templates/modsecurity-after-crs.conf.j2` | `/etc/modsecurity/custom-after-crs.conf` | rimozione 920350, 10002–10004 (anti-brute-force) |
| `roles/waf/templates/modsecurity.conf.j2` | `/etc/modsecurity/modsecurity.conf` | aggiunti i due `Include` e il commento sull'ordine |

Motivi della separazione: ogni file ha un solo scopo e l'ordine di caricamento si legge a colpo d'occhio. Per Checkov ogni file è un task `template` con `mode`, `owner` e `group` espliciti (CKV_LAB_5). Le regole del progetto usano l'intervallo di ID 10000–10999.

Nuove variabili in `roles/waf/defaults/main.yml`:

| Variabile | Default | Significato |
|---|---|---|
| `modsec_socketio_exclusion_enabled` | `true` | attiva la regola 10001 |
| `modsec_socketio_path` | `/socket.io/` | prefisso URI di Socket.IO |
| `modsec_removed_rule_ids` | `[920350]` | regole CRS disattivate per tutto il sito |
| `modsec_bruteforce_enabled` | `true` | attiva le regole 10002–10004 |
| `modsec_bruteforce_login_path` | `/rest/user/login` | endpoint di login protetto |
| `modsec_bruteforce_max_attempts` | `5` | tentativi ammessi nella finestra; il successivo riceve 429 |
| `modsec_bruteforce_window` | `60` | finestra in secondi |

Altre modifiche al ruolo:

- L'handler `Riavvia nginx` è diventato `Ricarica nginx` (`state: reloaded`). Il reload non chiude le connessioni e non azzera i contatori in memoria di ModSecurity.
- I template ModSecurity hanno `backup: true`: prima di sovrascrivere, Ansible salva una copia con data, utile se `nginx -t` fallisce.

Esito delle verifiche locali sul repository: Checkov (`dev/ansible`) 53 controlli passati e 0 falliti. ansible-lint dà gli stessi 8 errori già presenti prima di queste modifiche, dovuti alle collection non installate nell'ambiente di verifica.

### 5. Timer di ansible-pull rimosso (opzione A)

Comune a tutte le VM: vedi la stessa sezione in `VMJuice.md` e `VMWazuh.md`.

**Perché:**

1. **Sessioni di test via SSH.** Ogni 15 minuti ansible-pull riapplicava i template e cancellava le modifiche fatte a mano. Bisognava ricordarsi `systemctl stop ansible-pull-lab.timer`, e lo stop **non sopravvive a un riavvio** (`OnBootSec=3min`).
2. **Controlli CI aggirati.** ansible-pull scaricava l'ultima versione del branch `dev`: ogni push arrivava sulle VM entro 15 minuti senza passare da Checkov e ansible-lint, che girano solo nella pipeline GitHub.

**Cosa cambia** (`dev/user_data/bootstrap.sh.tftpl` e `Infrastructure/Terraform/templates/bootstrap.sh.tftpl`):

- Non viene più creato `ansible-pull-lab.timer`. Il servizio `ansible-pull-lab.service` gira **una volta al primo avvio**, poi solo a mano:
  ```bash
  sudo systemctl start ansible-pull-lab.service
  ```
- Il timer garantiva anche una cosa utile: ripeteva il primo giro se falliva (es. WAF e Juice Shop pronti prima del Manager Wazuh). Al suo posto il servizio ha `Restart=on-failure` con `RestartSec=10min`, al massimo 6 tentativi in 3 ore (`StartLimitBurst=6`, `StartLimitIntervalSec=3h`).
- **File di pausa**: se esiste `/etc/ansible-pull-lab.paused`, lo script non fa nulla e lo scrive nel log. Si usa durante le sessioni di test manuali e, a differenza di `systemctl stop`, resta valido dopo un riavvio:
  ```bash
  sudo touch /etc/ansible-pull-lab.paused    # inizio sessione di test
  sudo rm /etc/ansible-pull-lab.paused       # fine sessione, poi riallineare con systemctl start
  ```
- **VM già create:** lo user_data gira solo alla creazione della VM. Per questo il ruolo `common` ha tre nuovi task che, se trovano il vecchio timer, lo fermano, lo disabilitano e cancellano la unit. Su queste VM il timer si rimuove da solo al prossimo giro di ansible-pull. Lo script `ansible-pull-lab` già installato su queste VM resta la versione vecchia, quindi non ha il controllo del file di pausa né il retry: li ha solo chi viene ricreato.
- `dev/build.sh`: aggiornati i messaggi finali.

### 6. Opzione B (prevista, non ancora applicata): branch `ansible-approved`

Obiettivo: le VM applicano **solo** codice che ha superato i controlli della CI.

1. ansible-pull smette di leggere `dev` e legge un branch dedicato, ad esempio `ansible-approved`. In Terraform basta cambiare `repo_branch` (`ansible_repo_branch` in `terraform-lab`), che finisce in `-C '${repo_branch}'`.
2. Nessuno scrive a mano su `ansible-approved`. Una regola di protezione su GitHub blocca i push diretti e consente l'aggiornamento solo all'utente della GitHub Action.
3. Un nuovo job in `.github/workflows/ci.yml` parte **dopo** Checkov e ansible-lint, solo se sono passati e solo sui push a `dev`. Sposta `ansible-approved` sul commit appena validato (`git push origin HEAD:ansible-approved`). Ha bisogno di `permissions: contents: write`, solo per quel job.
4. Con questo vincolo si può anche rimettere un aggiornamento periodico: il timer leggerebbe solo codice già approvato. Le sessioni manuali restano protette dal file di pausa.

Prerequisito: riattivare i trigger `push` (e `pull_request`) in `ci.yml`, oggi disattivati.

Alternativa valutata e scartata: passare lo SHA del deploy (`github.sha`) come `repo_branch`. Lo user_data cambierebbe a ogni deploy, con stop e riavvio delle istanze, e ansible-pull avrebbe bisogno di `--full` per fare checkout di un commit.

### 7. Verifica dopo il deploy

```bash
# Regole e ordine degli include
sudo grep -n 'Include' /etc/modsecurity/modsecurity.conf
sudo cat /etc/modsecurity/custom-before-crs.conf /etc/modsecurity/custom-after-crs.conf
sudo nginx -t

# Attacchi (atteso 403)
curl -s -o /dev/null -w '%{http_code}\n' -G --data-urlencode "q=<script>alert(1)</script>" http://127.0.0.1/
curl -s -o /dev/null -w '%{http_code}\n' -G --data-urlencode "q=' OR 1=1--" http://127.0.0.1/
curl -s -o /dev/null -w '%{http_code}\n' "http://127.0.0.1/?f=../../etc/passwd"

# Socket.IO (atteso: NON 403; 400 da Juice Shop senza sessione)
curl -s -o /dev/null -w '%{http_code}\n' -X POST -H 'Content-Type: text/plain;charset=UTF-8' -d '40' 'http://127.0.0.1/socket.io/?EIO=4&transport=polling'

# Brute force sul login reale (atteso: 5 risposte dall'app, dal 6° in poi 429)
for i in {1..7}; do
  curl -s -o /dev/null -w "Tentativo $i -> HTTP %{http_code}\n" -X POST \
    -H 'Content-Type: application/json' -d '{"email":"x@x.x","password":"x"}' \
    http://127.0.0.1/rest/user/login
done

# Il resto del sito deve restare raggiungibile anche durante il blocco del login (atteso 200)
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1/

# Eventi di brute force nell'audit log
sudo grep 'Brute force attempt' /var/log/modsec_audit.log | jq -r '.transaction.time_stamp' | tail

# Timer rimosso e stato del servizio
systemctl list-timers --all | grep ansible-pull || echo "nessun timer"
systemctl status ansible-pull-lab.service --no-pager
```

## 18 dicembre 2026 — HTTPS sulla 443 e redirect 301 dalla porta 80

Prima di questa modifica nginx ascoltava solo sulla porta 80 (HTTP in chiaro): la 443 era aperta nel security group ma nessun servizio rispondeva, quindi `https://<IP_PUBBLICO_WAF>` andava in timeout. Juice Shop era raggiungibile solo in HTTP.

Cosa cambia:

- **Porta 443**: nuovo `server` nginx con `listen 443 ssl`. È l'unico blocco che inoltra a Juice Shop (`http://<IP_PRIVATO_JUICE_SHOP>:3000`) e ha `modsecurity on`: CRS, esclusione Socket.IO, regola 920350 rimossa e anti-brute-force valgono come prima.
- **Porta 80**: non serve più contenuti; risponde solo con `301` verso `https://$host$request_uri`. ModSecurity non è attivo su questo blocco perché non arriva nulla a Juice Shop.
- **Header aggiunto**: `X-Forwarded-Proto $scheme` verso Juice Shop.
- **Certificato autofirmato** generato dal ruolo `waf` con `openssl` (pacchetto aggiunto alla lista apt):
  - directory `/etc/nginx/ssl` (0700), chiave `/etc/nginx/ssl/waf.key` (0600), certificato `/etc/nginx/ssl/waf.crt`;
  - CN `juiceshop-waf`, validità 365 giorni, RSA 2048;
  - generato una sola volta (`creates:`): i successivi `ansible-pull` non lo rigenerano. Per rinnovarlo cancellare i due file e rilanciare `sudo systemctl start ansible-pull-lab.service`.
  - Le task dei certificati sono prima del deploy del vhost: `nginx -t` non fallisce al primo avvio.
- Variabili nuove in `roles/waf/defaults/main.yml`: `waf_ssl_dir`, `waf_ssl_cert`, `waf_ssl_key`, `waf_ssl_cn`, `waf_ssl_days`.
- Nessun adattamento richiesto al playbook `waf.yml`, al bootstrap cloud-init o all'inventario: il ruolo è autosufficiente.
- Il browser mostra un avviso di certificato non attendibile (non c'è un nome DNS): va accettato, come per la dashboard Wazuh. Con `curl` usare `-k`.

Security group: le porte non cambiano (80 e 443 da Internet erano già aperte). Cambiano solo le descrizioni delle regole, aggiornate in place da Terraform senza ricreare il gruppo:

- 80 → `HTTP pubblico - solo redirect 301 a HTTPS` (prima `HTTP utenti e Red Team`);
- 443 → `HTTPS pubblico - Juice Shop via WAF` (prima `HTTPS utenti e Red Team`).

Il Red Team non ha una porta dedicata: attacca lo stesso ingresso pubblico degli utenti, cioè il WAF. SSH 22 da Internet sul WAF resta invariato.

Verifica:

```bash
# Dal PC
curl -sI http://<IP_PUBBLICO_WAF>/ | head -3          # atteso: 301 e Location: https://...
curl -sk -o /dev/null -w "%{http_code}\n" https://<IP_PUBBLICO_WAF>/   # atteso: 200

# Sulla VM WAF
sudo ss -lntp | grep -E ':(80|443)\b'                 # nginx in ascolto su entrambe
sudo nginx -t
sudo openssl x509 -in /etc/nginx/ssl/waf.crt -noout -subject -enddate
```
