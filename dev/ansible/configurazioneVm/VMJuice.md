# VM Juice Shop

## Stato documentato

Data di configurazione: 19 novembre 2026.

## Cosa installa il user data Terraform

Il bootstrap comune di `testtf2/user_data/bootstrap.sh.tpl` installa, su tutte le VM applicative:

- Git.
- Ansible.
- File `ansible-pull-lab` in `/usr/local/bin`.
- Servizio systemd `ansible-pull-lab.service`.
- Timer systemd `ansible-pull-lab.timer`, con primo avvio dopo 3 minuti e successivi ogni 15 minuti.
- Connessione al repository Git e selezione di `testtf2/ansible/juiceshop.yml`.
- Versione Wazuh 4.14.10-1 passata agli agenti.
- Chiavi SSH pubbliche dei membri Sara e Marco in `/home/ubuntu/.ssh/authorized_keys`.

La VM Juice Shop è creata in subnet pubblica, con indirizzo pubblico e Elastic IP associata. Le porte esterne configurate sono SSH 22, HTTP 80, HTTPS 443 e Juice Shop 3000.

## Installazioni gestite da Ansible

Il playbook attivo è `testtf2/ansible/juiceshop.yml`.

Roles attivi:

1. `juice`.
2. `wazuh_agent`.

Il ruolo `juice` installa:

- `docker.io`.
- `nginx`.
- Container Docker `bkimminich/juice-shop`.
- Restart policy `unless-stopped`.
- Mapping porta `3000:3000`.
- Vhost nginx sulla porta 80 che effettua proxy verso `http://localhost:3000`.

## Versioni e configurazioni

- Ubuntu 24.04.5 LTS come immagine AWS.
- Wazuh agent fissato a 4.14.10-1.
- Juice Shop usa l'immagine Docker configurata nel repository; il tag non è fissato.
- Docker è abilitato e avviato.
- nginx è abilitato e avviato.
- Il container è raggiungibile localmente sulla porta 3000 e dalla rete pubblica sulla porta 3000 grazie al security group.
- nginx espone anche il servizio sulla porta 80.

## Configurazione Wazuh Agent

L'agente ha:

- Ruolo `juiceshop`.
- Server configurato con `wazuh_manager_ip`.
- Porte 1514 e 1515 attese verso il Manager.
- Monitoraggio dei log Docker JSON in:
  `/var/lib/docker/containers/*/*-json.log`.
- Configurazione in `/var/ossec/etc/ossec.conf` con permessi `0640`, proprietà root:wazuh.

## Storico decisioni e cambiamenti

### 19 novembre 2026

- Individuata causa iniziale dell'endpoint non raggiungibile: il ruolo `juice` era commentato nel playbook.
- Attivato il ruolo `juice`.
- Attivato contemporaneamente `wazuh_agent` per la raccolta log Docker.
- La porta 3000 era già autorizzata nel security group, ma nessun servizio la ascoltava.
- Mantenuto nginx sulla porta 80 come endpoint applicativo locale.
- La user-data passa ora `juiceshop_ip`, ma su questa VM il valore è vuoto perché il container viene raggiunto localmente tramite localhost.

### 30 novembre 2026 — modifica bootstrap Wazuh documentata

Il ruolo Wazuh applicato alla VM dedicata è stato riordinato: lo swap da 2 GB viene configurato prima dei servizi Wazuh e il blocco persistente `cluster.blocks.create_index` viene verificato e rimosso subito dopo la health API dell'Indexer, prima dell'avvio della Dashboard. La configurazione Juice Shop, Docker e Wazuh Agent non è stata modificata.

### Nessuna modifica ai software Wazuh

Questa documentazione non introduce modifiche al ruolo Wazuh. Le correzioni Indexer/Manager/Dashboard sono documentate in `VMWazuh.md`.

## Comandi di verifica

```bash
sudo systemctl status ansible-pull-lab.timer
sudo systemctl start ansible-pull-lab.service
sudo systemctl status ansible-pull-lab.service
sudo tail -n 200 /var/log/ansible-pull.log
sudo systemctl status docker --no-pager
sudo docker ps
sudo docker logs juice-shop --tail 100
sudo ss -lntp | grep -E ':(80|3000)\b'
sudo nginx -t
sudo systemctl status nginx --no-pager
curl -I http://127.0.0.1:3000/
curl -I http://127.0.0.1/
sudo systemctl status wazuh-agent --no-pager
sudo tail -n 100 /var/ossec/logs/ossec.log
sudo ls -l /var/lib/docker/containers
```

Dall'esterno:

```bash
curl -I http://<IP_PUBBLICO_JUICE>:3000/
curl -I http://<IP_PUBBLICO_JUICE>/
```

## 9 dicembre 2026 — modifiche dal 30 novembre

Riepilogo delle modifiche introdotte dopo l'ultima sessione documentata (commit dal 30/11 al 10/12).

### Rete e Terraform

- La VM Juice Shop è stata spostata nella **subnet privata** (`associate_public_ip = false`).
- Rimossa l'Elastic IP dedicata (`aws_eip.juice`) e l'output `juice_public_ip`, sostituito da `juice_private_ip`.
- L'accesso a Internet (apt, immagine Docker) avviene ora tramite **NAT Gateway**.
- Security group riscritto (`modules/security_groups/sg-rules.tf`): in ingresso sono ammessi solo la porta 3000 dal security group del WAF e la porta 22 dal security group del bastion. Le porte 80, 443 e 3000 non sono più esposte su Internet.
- In uscita: 1514/1515 verso Wazuh, 80/443 verso Internet.
- L'inventario dinamico (`inventory/aws_ec2.yml`) raggiunge ora anche Juice Shop tramite IP privato e ProxyJump dal bastion.

### Bootstrap (user data)

- Template rinominato in `user_data/bootstrap.sh.tftpl`; i finali di riga CRLF vengono normalizzati in LF da Terraform.
- Le chiavi SSH del team sono lette da `dev/ssh_keys/*.pub` (alessandro, janice, marco, sara, yousef) e installate come prima operazione; non viene più usata una key pair AWS (`key_name = null`).
- Aggiunto logrotate per `/var/log/ansible-pull.log` (giornaliero, 7 rotazioni, compressione).
- Il runner `ansible-pull-lab` usa un lock (`flock`) su `/var/lock/ansible-pull-lab.lock`: se un giro è già in corso, il nuovo viene saltato e registrato nel log.
- Il primo giro parte tramite `systemctl start ansible-pull-lab.service`; il timer viene avviato solo dopo, per evitare esecuzioni sovrapposte.
- Branch di ansible-pull: `dev` (dopo un test temporaneo sul branch `fix-chiavi`).

### Ruolo `common`

- Pulizia della cache APT e dei download parziali prima e dopo l'upgrade, per evitare l'esaurimento del disco.
- Il riavvio di SSH è stato spostato in un handler, eseguito solo se `sshd_config` cambia.

### Nessuna modifica

Ruoli `juice` e `wazuh_agent` invariati: container, nginx e raccolta dei log Docker restano come documentato.

### Verifica

```bash
# dal PC, tramite bastion
ssh -J ubuntu@<IP_BASTION> ubuntu@<IP_PRIVATO_JUICE>
# sulla VM
sudo docker ps
curl -I http://127.0.0.1:3000/
sudo systemctl status wazuh-agent --no-pager
sudo cat /etc/logrotate.d/ansible-pull-lab
```

Dall'esterno l'applicazione si raggiunge solo attraverso il WAF: `http://<IP_PUBBLICO_WAF>/`.

## 10 dicembre 2026 — rimozione del timer ansible-pull

Nessuna modifica al software di Juice Shop. Questa sezione registra un cambiamento comune a tutte le VM gestite da ansible-pull, nato dalla sessione di test sulle regole del WAF.

### Timer di ansible-pull rimosso

Il timer `ansible-pull-lab.timer`, che riapplicava i playbook ogni 15 minuti, è stato eliminato. Dettagli completi e motivazioni in `VMWAF.md`, sezione del 10 dicembre 2026. In breve:

- **Perché:** il timer sovrascriveva le modifiche fatte a mano durante le sessioni di test via SSH, e lo stop manuale non sopravviveva al riavvio. Inoltre applicava l'ultima versione del branch `dev` senza passare dai controlli CI (Checkov, ansible-lint).
- **Ora:** `ansible-pull-lab.service` gira una volta al primo avvio. Se fallisce riprova ogni 10 minuti, al massimo 6 volte in 3 ore. Dopo si lancia solo a mano con `sudo systemctl start ansible-pull-lab.service`.
- **File di pausa:** con `/etc/ansible-pull-lab.paused` presente ansible-pull non fa nulla, anche dopo un riavvio. Si crea a inizio sessione di test e si rimuove a fine sessione.
- **VM già create:** il ruolo `common` rimuove il vecchio timer al prossimo giro di ansible-pull.
- **Prossimo passo (opzione B):** ansible-pull leggerà un branch `ansible-approved`, aggiornato solo dalla CI dopo Checkov e ansible-lint.

```bash
systemctl list-timers --all | grep ansible-pull || echo "nessun timer"
sudo systemctl start ansible-pull-lab.service && sudo tail -n 30 /var/log/ansible-pull.log
```

Nota: le regole anti-brute-force del WAF proteggono `POST /rest/user/login` di Juice Shop. Il blocco (HTTP 429) avviene sul WAF, quindi Juice Shop non riceve le richieste bloccate.
