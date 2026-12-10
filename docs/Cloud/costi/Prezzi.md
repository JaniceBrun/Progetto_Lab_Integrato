### Analisi costi – stima 14 ore di utilizzo

Regione: Europe (Ireland) – eu-west-1 · Prezzi On-Demand in USD, IVA esclusa · Stima AWS Pricing Calculator del 01/12/2026
Stima completa (mese pieno, 730 h): https://calculator.aws/#/estimate?id=d0554d300951c711227cec404f2e0c6651e17b1f 

Metodo: le voci **a tempo** (istanze, volumi EBS, NAT, IPv4) sono calcolate sulle 14 ore di utilizzo mensile. Le voci **fisse** (snapshot, AMI, S3) e **a consumo** (GB di traffico) si pagano per intero nel mese, perché esistono anche dopo il `terraform destroy` o non dipendono dalle ore.

  ## EC2 – stima 14 ore utilizzo

| VM | Istanza | $/ora | $/14 ore |
|---|---|---|---|
| Bastion | t3.micro | 0,0114 | 0,16 |
| WAF | t3.medium | 0,0456 | 0,64 |
| Juice Shop | t3.small | 0,0228 | 0,32 |
| SIEM (Wazuh) | m6i.xlarge | 0,214 | 3,00 |
| **Totale EC2** | | **0,2938** | **4,11** |

  # Backed AMI

| AMI | Spazio stimato | $/mese |
|---|---|---|
| AMI WAF | circa 5 GB | 0,25 |
| AMI SIEM | circa 12 GB | 0,60 |
| **Totale AMI** | | **0,85** |

Voce fissa: l'AMI resta anche dopo il destroy. Il costo è quello dello snapshot sottostante (circa 0,05 $/GB-mese), calcolato solo sullo spazio usato; è conteggiata una versione per AMI.

  ## Networking

| Voce | Dettaglio | $/ora | $/14 ore |
|---|---|---|---|
| VPC, subnet, Internet Gateway, Security Group | – | gratis | 0,00 |
| NAT Gateway – quota oraria | 1 NAT | 0,048 | 0,67 |
| IPv4 pubblici (WAF, Bastion, NAT) | 3 × 0,005 $/h | 0,015 | 0,21 |
| NAT Gateway – dati elaborati | 10 GB × 0,048 $/GB | a consumo | 0,48 |
| Data transfer in uscita | 10 GB verso Internet | a consumo | 0,90 |
| **Totale networking** | | | **2,26** |

Il data transfer in uscita rientra nei 100 GB gratuiti al mese per account, quindi in fattura sarà probabilmente nullo.

  ## Storage

| Voce | Dettaglio | Tipo | $/14 ore |
|---|---|---|---|
| EBS Bastion | gp3 8 GB | a tempo | 0,01 |
| EBS WAF | gp3 30 GB | a tempo | 0,05 |
| EBS Juice Shop | gp3 20 GB | a tempo | 0,03 |
| EBS SIEM root | gp3 50 GB | a tempo | 0,08 |
| EBS SIEM volume dati | gp3 100 GB | a tempo | 0,17 |
| Snapshot EBS SIEM root | settimanale, circa 1 GB di modifiche | fisso | 2,58 |
| Snapshot EBS SIEM volume dati | settimanale, circa 4 GB di modifiche | fisso | 5,30 |
| S3 tfstate | 1 GB | fisso | 0,03 |
| S3 log SIEM | 5 GB | fisso | 0,14 |
| **Totale storage** | | | **8,40** |

Tutti i volumi sono gp3 (0,088 $/GB-mese) con 3000 IOPS e 125 MB/s inclusi. Il costo degli snapshot è una stima prudente: AWS fattura solo i blocchi effettivamente scritti.

  ## Secrets

Nessun costo: le chiavi SSH pubbliche sono nel repository e le private restano sui PC del team. Non viene usato AWS Secrets Manager.

  ## Logging – Monitoring – Visibility

Nessun costo aggiuntivo: log e monitoraggio sono gestiti da Wazuh, già incluso nella EC2 SIEM. Il monitoraggio dettagliato di CloudWatch è disattivato.


### Totale 14 ore

| Categoria | Calcolo | $/14 ore | €/14 ore |
|---|---|---|---|
| EC2 | 0,2938 $/h × 14 h | 4,11 | 3,77 |
| Backed AMI | voce fissa mensile | 0,85 | 0,78 |
| Networking | (0,048 + 0,015) $/h × 14 h + 0,48 + 0,90 | 2,26 | 2,07 |
| Storage | EBS 0,35 (a tempo) + snapshot 7,88 + S3 0,17 | 8,40 | 7,69 |
| **Totale** | 4,11 + 0,85 + 2,26 + 8,40 | **15,63 $** | **14,31 €** |

| Indicatore | USD | EUR |
|---|---|---|
| Costo orario dell'infrastruttura accesa | 0,38 $/h | 0,35 €/h |
| Costi fissi e a consumo | 10,28 $/mese | 9,41 €/mese |
| Ambiente acceso 24/7 (730 h) | ≈ 289,04 $/mese | ≈ 264,71 €/mese |

- Formula: `costo mensile ≈ 0,38 $ × ore + 10,28 $` (`≈ 0,35 € × ore + 9,41 €`)
- Cambio usato: **1 € = 1,0919 $** (cambio di riferimento BCE del 01/12/2026). AWS fattura in USD, quindi l'importo in euro varia con il cambio del giorno di addebito.