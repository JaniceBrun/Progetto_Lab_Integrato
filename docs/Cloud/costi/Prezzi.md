### Analisi costi – stima 48 ore di utilizzo

Regione: Europe (Ireland) – eu-west-1 · Prezzi On-Demand in USD, IVA esclusa · Stima AWS Pricing Calculator del 01/12/2026
Stima completa (mese pieno, 730 h): https://calculator.aws/#/estimate?id=d0554d300951c711227cec404f2e0c6651e17b1f 

Metodo: le voci **a tempo** (istanze, volumi EBS, NAT, IPv4) sono calcolate sulle 48 ore. Le voci **fisse** (snapshot, AMI, S3) e **a consumo** (GB di traffico) si pagano per intero, perché esistono anche dopo il `terraform destroy` o non dipendono dalle ore.

  ## EC2 – stima 48 ore utilizzo

| VM | Istanza | $/ora | $/48 ore |
|---|---|---|---|
| Bastion | t3.micro | 0,0114 | 0,55 |
| WAF | t3.medium | 0,0456 | 2,19 |
| Juice Shop | t3.small | 0,0228 | 1,09 |
| SIEM (Wazuh) | m6i.xlarge | 0,214 | 10,27 |
| **Totale EC2** | | **0,2938** | **14,10** |

  # Backed AMI

| AMI | Spazio stimato | $/mese |
|---|---|---|
| AMI WAF | circa 5 GB | 0,25 |
| AMI SIEM | circa 12 GB | 0,60 |
| **Totale AMI** | | **0,85** |

Voce fissa: l'AMI resta anche dopo il destroy. Il costo è quello dello snapshot sottostante (circa 0,05 $/GB-mese), calcolato solo sullo spazio usato; è conteggiata una versione per AMI.

  ## Networking

| Voce | Dettaglio | $/ora | $/48 ore |
|---|---|---|---|
| VPC, subnet, Internet Gateway, Security Group | – | gratis | 0,00 |
| NAT Gateway – quota oraria | 1 NAT | 0,048 | 2,30 |
| IPv4 pubblici (WAF, Bastion, NAT) | 3 × 0,005 $/h | 0,015 | 0,72 |
| NAT Gateway – dati elaborati | 10 GB × 0,048 $/GB | a consumo | 0,48 |
| Data transfer in uscita | 10 GB verso Internet | a consumo | 0,90 |
| **Totale networking** | | | **4,40** |

Il data transfer in uscita rientra nei 100 GB gratuiti al mese per account, quindi in fattura sarà probabilmente nullo.

  ## Storage

| Voce | Dettaglio | Tipo | $/48 ore |
|---|---|---|---|
| EBS Bastion | gp3 8 GB | a tempo | 0,05 |
| EBS WAF | gp3 30 GB | a tempo | 0,17 |
| EBS Juice Shop | gp3 20 GB | a tempo | 0,12 |
| EBS SIEM root | gp3 50 GB | a tempo | 0,29 |
| EBS SIEM volume dati | gp3 100 GB | a tempo | 0,58 |
| Snapshot EBS SIEM root | settimanale, circa 1 GB di modifiche | fisso | 2,58 |
| Snapshot EBS SIEM volume dati | settimanale, circa 4 GB di modifiche | fisso | 5,30 |
| S3 tfstate | 1 GB | fisso | 0,03 |
| S3 log SIEM | 5 GB | fisso | 0,14 |
| **Totale storage** | | | **9,26** |

Tutti i volumi sono gp3 (0,088 $/GB-mese) con 3000 IOPS e 125 MB/s inclusi. Il costo degli snapshot è una stima prudente: AWS fattura solo i blocchi effettivamente scritti.

  ## Secrets

Nessun costo: le chiavi SSH pubbliche sono nel repository e le private restano sui PC del team. Non viene usato AWS Secrets Manager.

  ## Logging – Monitoring – Visibility

Nessun costo aggiuntivo: log e monitoraggio sono gestiti da Wazuh, già incluso nella EC2 SIEM. Il monitoraggio dettagliato di CloudWatch è disattivato.


### Totale 48 ore

| Categoria | Calcolo | $/48 ore | €/48 ore |
|---|---|---|---|
| EC2 | 0,2938 $/h × 48 h | 14,10 | 12,91 |
| Backed AMI | voce fissa mensile | 0,85 | 0,78 |
| Networking | (0,048 + 0,015) $/h × 48 h + 0,48 + 0,90 | 4,40 | 4,03 |
| Storage | EBS 1,21 (a tempo) + snapshot 7,88 + S3 0,17 | 9,26 | 8,48 |
| **Totale** | 14,10 + 0,85 + 4,40 + 9,26 | **28,61 $** | **26,20 €** |

| Indicatore | USD | EUR |
|---|---|---|
| Costo orario dell'infrastruttura accesa | 0,38 $/h | 0,35 €/h |
| Costi fissi e a consumo | 10,28 $/mese | 9,41 €/mese |
| Ambiente acceso 24/7 (730 h) | ≈ 289,04 $/mese | ≈ 264,71 €/mese |

- Formula: `costo mensile ≈ 0,38 $ × ore + 10,28 $` (`≈ 0,35 € × ore + 9,41 €`)
- Cambio usato: **1 € = 1,0919 $** (cambio di riferimento BCE del 01/12/2026). AWS fattura in USD, quindi l'importo in euro varia con il cambio del giorno di addebito.

### Totale 24 ore

| Categoria | Calcolo | $/24 ore | €/24 ore |
|---|---|---|---|
| EC2 | 0,2938 $/h × 24 h | 7,05 | 6,46 |
| Backed AMI | voce fissa | 0,85 | 0,78 |
| Networking | (0,048 + 0,015) $/h × 24 h + 0,48 + 0,90 | 2,89 | 2,65 |
| Storage | EBS 0,61 (a tempo) + snapshot 7,88 + S3 0,17 | 8,66 | 7,93 |
| **Totale** | 7,05 + 0,85 + 2,89 + 8,66 | **19,45 $** | **17,81 €** |