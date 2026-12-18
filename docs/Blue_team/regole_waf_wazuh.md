# Regole di sicurezza: ModSecurity (WAF) e Wazuh

Questo documento descrive le regole di sicurezza attive nel laboratorio: cosa blocca il WAF, quali regole del Core Rule Set (CRS) sono state modificate e perché, e come gli eventi del WAF diventano alert in Wazuh.

Per la cronologia delle prove fatte sulla VM vedi [VMWAF.md](../../dev/ansible/configurazioneVm/VMWAF.md).

## 1. Dove sono le regole

| File nel repository | Sulla VM | Contenuto |
|---|---|---|
| `dev/ansible/roles/waf/templates/modsecurity.conf.j2` | WAF: `/etc/modsecurity/modsecurity.conf` | Motore, audit log, regole 200000–200002, ordine degli `Include` |
| `dev/ansible/roles/waf/templates/modsecurity-before-crs.conf.j2` | WAF: `/etc/modsecurity/custom-before-crs.conf` | Esclusioni a runtime (regola 10001) |
| `dev/ansible/roles/waf/templates/modsecurity-after-crs.conf.j2` | WAF: `/etc/modsecurity/custom-after-crs.conf` | Rimozione della 920350, anti-brute-force (10002–10004) |
| `dev/ansible/roles/waf/defaults/main.yml` | — | Variabili che attivano e configurano le regole |
| `dev/ansible/roles/waf/templates/nginx.conf.j2` | WAF: `/etc/nginx/sites-available/default` | Porta 80 (solo redirect) e porta 443 (ModSecurity attivo) |
| `dev/ansible/roles/wazuh/files/modsecurity_rules.xml` | Wazuh: `/var/ossec/etc/rules/modsecurity_rules.xml` | Regole Wazuh 100200–100240 |

Tutti i file sono installati da Ansible: le modifiche si fanno nel repository, non a mano sulle VM.

## 2. ModSecurity

### 2.1 Impostazioni generali

- **Motore:** `SecRuleEngine On` (variabile `modsec_engine`). Con `DetectionOnly` gli attacchi vengono solo registrati e non bloccati (fase Red Team).
- **CRS:** OWASP Core Rule Set `v4.0.0` (variabile `crs_version`), paranoia level 1, soglia di blocco 5 (valori predefiniti del CRS).
- **Audit log:** `/var/log/modsec_audit.log`, formato JSON, una transazione per riga. Vengono registrate le transazioni con status 5xx e 4xx tranne il 404 (`SecAuditLogRelevantStatus "^(?:5|4(?!04))"`).
- **ModSecurity è attivo solo sulla porta 443.** La porta 80 risponde solo con un redirect 301 a HTTPS e non inoltra nulla a Juice Shop.

### 2.2 Ordine di caricamento

L'ordine conta: un'esclusione a runtime deve essere caricata prima delle regole CRS, una rimozione definitiva dopo.

```text
Include /etc/nginx/modsecurity-crs/crs-setup.conf   # 1. impostazioni CRS
Include /etc/modsecurity/custom-before-crs.conf      # 2. esclusioni runtime (ctl:ruleRemoveById)
Include /etc/nginx/modsecurity-crs/rules/*.conf      # 3. regole OWASP CRS
Include /etc/modsecurity/custom-after-crs.conf       # 4. SecRuleRemoveById + regole del progetto
```

### 2.3 Regole del progetto

Le regole scritte per il progetto usano l'intervallo di ID **10000–10999**. Le 200000–200002 sono quelle standard di `modsecurity.conf-recommended`.

| ID | Fase | Azione | Cosa fa |
|---|---|---|---|
| 200000 | 1 | `pass` | Content-Type XML: il corpo viene analizzato come XML |
| 200001 | 1 | `pass` | Content-Type JSON: il corpo viene analizzato come JSON |
| 200002 | 2 | `deny`, **400** | Corpo della richiesta non leggibile |
| 10001 | 1 | `pass`, `nolog` | Esclude la 920420 per gli URI che iniziano con `/socket.io/` |
| 10002 | 1 | `pass`, `nolog` | Crea un contatore per ogni IP client |
| 10004 | 1 | `deny`, **429** | POST su `/rest/user/login` con almeno 5 tentativi nella finestra: blocco. Tag `lab/bruteforce` |
| 10003 | 1 | `pass`, `nolog` | Conta i POST su `/rest/user/login`, con scadenza di 60 s |

La 10004 è valutata **prima** della 10003: le richieste già bloccate non aumentano il contatore e non allungano la finestra. Il blocco riguarda solo il login, il resto del sito resta raggiungibile.

Variabili in `roles/waf/defaults/main.yml`:

| Variabile | Default | Significato |
|---|---|---|
| `modsec_socketio_exclusion_enabled` | `true` | Attiva la regola 10001 |
| `modsec_socketio_path` | `/socket.io/` | Prefisso URI di Socket.IO |
| `modsec_removed_rule_ids` | `[920350]` | Regole CRS disattivate su tutto il sito |
| `modsec_bruteforce_enabled` | `true` | Attiva le regole 10002–10004 |
| `modsec_bruteforce_login_path` | `/rest/user/login` | Endpoint di login protetto |
| `modsec_bruteforce_max_attempts` | `5` | Tentativi ammessi nella finestra; il successivo riceve 429 |
| `modsec_bruteforce_window` | `60` | Finestra in secondi |

### 2.4 Regole CRS modificate

Sono le **uniche** due modifiche al CRS. Nessuna regola contro XSS (941xxx), SQLi (942xxx), LFI/path traversal (930xxx), RFI (931xxx), RCE (932xxx) né la valutazione finale 949110 è stata disattivata.

**920350: disattivata su tutto il sito (decisione di progetto).**
- La regola segnala un header `Host` uguale a un indirizzo IP (WARNING, 3 punti).
- Il WAF non ha un nome DNS e si raggiunge solo tramite IP pubblico, quindi la regola produce solo falsi positivi.
- Durante i test il traffico Socket.IO di Juice Shop veniva bloccato con 403: 920350 (3 punti) + 920420 (5 punti) superavano la soglia di 5 e la 949110 bloccava la richiesta.
- Implementazione: `SecRuleRemoveById 920350` in `custom-after-crs.conf`, generata dalla lista `modsec_removed_rule_ids`.
- Effetto: dai log, e quindi da Wazuh, sparisce solo il segnale "Host numerico".
- **Da riattivare solo se al WAF verrà associato un nome di dominio**: togliere `920350` dalla lista e rifare i test di Socket.IO.

**920420: esclusa solo per `/socket.io/`.**
- La regola blocca i Content-Type non ammessi dal CRS (CRITICAL, 5 punti). Il client Socket.IO di Juice Shop invia POST con `text/plain;charset=UTF-8`.
- Implementazione: regola 10001 con `ctl:ruleRemoveById=920420`, caricata prima del CRS.
- Sul resto del sito la 920420 resta attiva.

## 3. Wazuh

L'agent Wazuh sulla VM WAF legge `/var/log/modsec_audit.log` in formato JSON (`roles/wazuh_agent/tasks/main.yml`). Il manager applica le regole di `modsecurity_rules.xml`, che usano il decoder `json` incluso in Wazuh (non ci sono decoder personalizzati).

### 3.1 Regole

| ID | Livello | Dipende da | Condizione | Gruppi |
|---|---|---|---|---|
| 100200 | 3 | — | Evento JSON prodotto da ModSecurity (`transaction.producer.modsecurity`) | — |
| 100210 | 8 | 100200 | Tag `attack-sqli` | `attack`, `sql_injection` |
| 100211 | 8 | 100200 | Tag `attack-xss` | `attack`, `xss` |
| 100212 | 7 | 100200 | Tag `attack-lfi`, `attack-rce`, `attack-rfi` o `attack-protocol` | `attack` |
| 100220 | 10 | 100210, 100211, 100212 | Uno degli attacchi sopra **e** HTTP 403 | `waf_block` |
| 100221 | 10 | 100200 | HTTP 403 **e** regola `949110` nell'evento (qualunque altro blocco del CRS) | `attack`, `waf_block` |
| 100230 | 12 | eventi del gruppo `attack` | 5 eventi in 120 s dallo stesso `client_ip` | `attack`, `brute_force` |
| 100240 | 10 | 100200 | HTTP 429 **e** tag `lab/bruteforce` (regola 10004) | `authentication_failures`, `brute_force`, `waf_block` |

Tutte le regole stanno nel gruppo `modsecurity,waf,web`. Riferimenti MITRE: `T1190` per gli attacchi web, `T1110` per il brute-force.

Note sulle condizioni:
- **I tag vengono cercati nel testo dell'evento** (`<match>`), non come campo. Nel JSON di ModSecurity i tag stanno dentro una lista di oggetti (`transaction.messages[].details.tags`) che Wazuh non tratta come campo singolo.
- **La 100221** copre i 403 con tag che le regole 100210–100212 non riconoscono, per esempio scanner (913xxx), PHP injection (933xxx) e session fixation (943xxx). Richiede la `949110` perché anche Juice Shop può rispondere 403 da solo, e quello non è un blocco del WAF. È scritta dopo le 100210–100212: un evento con tag noto resta classificato lì e poi passa alla 100220.
- **La 100240** richiede sia il 429 sia il tag: anche Juice Shop ha un proprio limite alle richieste che risponde 429. Non è nel gruppo `attack`, quindi i blocchi del login non vengono contati due volte dalla 100230.

### 3.2 Copertura: dal WAF agli alert

| Evento | Regola ModSecurity | Status | Regola Wazuh | Livello |
|---|---|---|---|---|
| SQLi | 942xxx + 949110 | 403 | 100210 → 100220 | 10 |
| XSS | 941xxx + 949110 | 403 | 100211 → 100220 | 10 |
| LFI / path traversal | 930xxx + 949110 | 403 | 100212 → 100220 | 10 |
| RCE / RFI | 932xxx / 931xxx + 949110 | 403 | 100212 → 100220 | 10 |
| Anomalie di protocollo | 920xxx / 921xxx + 949110 | 403 | 100212 → 100220 | 10 |
| Altri blocchi CRS (scanner, PHP, fixation…) | 9xxxxx + 949110 | 403 | 100221 | 10 |
| Attacco rilevato ma non bloccato (`DetectionOnly`) | 94xxxx, 93xxxx… | 200 | 100210 / 100211 / 100212 | 7–8 |
| Attacchi ripetuti dalla stessa sorgente | — | — | 100230 | 12 |
| Brute-force sul login | 10004 | 429 | 100240 | 10 |
| Corpo della richiesta non leggibile | 200002 | 400 | 100200 | 3 |
| Login fallito sotto la soglia | — (401 di Juice Shop) | 401 | 100200 | 3 |
| Host numerico | 920350 rimossa | — | — | — |
| Socket.IO con `text/plain` | 920420 esclusa da 10001 | — | — | — |

## 4. Come verificare

### 4.1 Sul WAF

Dal PC o dalla VM WAF. Il certificato è autofirmato, quindi serve `-k`.

```bash
WAF=https://<IP_PUBBLICO_WAF>   # sulla VM WAF: https://127.0.0.1

# Attacchi: atteso 403
curl -sk -o /dev/null -w '%{http_code}\n' -G --data-urlencode "q=<script>alert(1)</script>" "$WAF/"
curl -sk -o /dev/null -w '%{http_code}\n' -G --data-urlencode "q=' OR 1=1--" "$WAF/"
curl -sk -o /dev/null -w '%{http_code}\n' "$WAF/?f=../../etc/passwd"

# Socket.IO: atteso NON 403 (400 da Juice Shop senza sessione)
curl -sk -o /dev/null -w '%{http_code}\n' -X POST -H 'Content-Type: text/plain;charset=UTF-8' \
  -d '40' "$WAF/socket.io/?EIO=4&transport=polling"

# Brute-force: atteso 429 dal 6° tentativo
for i in $(seq 1 7); do
  curl -sk -o /dev/null -w "$i: %{http_code}\n" -X POST -H 'Content-Type: application/json' \
    -d '{"email":"test@test.it","password":"x"}' "$WAF/rest/user/login"
done
# Dopo 60 secondi senza tentativi il login deve tornare raggiungibile (non 429).

# Porta 80: atteso 301 verso https://
curl -sI "http://<IP_PUBBLICO_WAF>/" | head -3
```

Sulla VM WAF, per vedere quali regole sono scattate:

```bash
sudo tail -n 5 /var/log/modsec_audit.log | jq -c '{uri: .transaction.request.uri, code: .transaction.response.http_code, rules: [.transaction.messages[].details.ruleId]}'
```

### 4.2 Su Wazuh

Dopo un `git pull` del repository, oppure copiando il file a mano:

```bash
sudo install -o root -g wazuh -m 0660 modsecurity_rules.xml /var/ossec/etc/rules/modsecurity_rules.xml
sudo /var/ossec/bin/wazuh-analysisd -t && sudo systemctl restart wazuh-manager
```

Prova di una regola con `wazuh-logtest`: si incolla una riga dell'audit log presa dalla VM WAF, oppure un evento di esempio come questo (atteso `100240`, livello 10):

```bash
echo '{"transaction":{"client_ip":"203.0.113.50","request":{"method":"POST","uri":"/rest/user/login"},"response":{"http_code":429},"producer":{"modsecurity":"ModSecurity v3.0.12 (Linux)"},"messages":[{"message":"Brute force attempt blocked on login endpoint","details":{"ruleId":"10004","tags":["lab/bruteforce"]}}]}}' \
  | sudo /var/ossec/bin/wazuh-logtest
```

Alert ricevuti dopo i test del paragrafo 4.1:

```bash
sudo jq -c 'select(.rule.groups | index("modsecurity")) | {id: .rule.id, level: .rule.level, desc: .rule.description}' \
  /var/ossec/logs/alerts/alerts.json | tail -20
```

## 5. Punti aperti

- **Correlazione 100230 con il WAF attivo.** Gli attacchi bloccati finiscono sulla 100220, che non ha il gruppo `attack`. Va verificato con 5 attacchi in 2 minuti che la 100230 scatti anche in modalità blocco; se non scatta, aggiungere `attack` ai gruppi della 100220.
- **Password nell'audit log.** `SecAuditLogParts` include la parte `I` (corpo della richiesta) e vengono registrati anche i 401 dei login falliti. Verificare sulla VM WAF che il corpo dei login non compaia nel log:
  `sudo grep '/rest/user/login' /var/log/modsec_audit.log | tail -1 | jq '.transaction.request.body'`
- **Scadenza del blocco anti-brute-force.** Il 429 è stato provato; non è ancora stato provato che dopo 60 secondi il login torni accessibile, né se il contatore è condiviso tra i processi nginx (vedi VMWAF.md, punto d).
