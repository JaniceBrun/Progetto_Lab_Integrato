### Prezzi DEV

  ## EC2 - stima 48 ore utilizzo 
    https://calculator.aws/#/estimate?id=1341c2757cc45556d526e5105c2598ee95c0cc8b

    Bastion - t3.micro - 0.0114/ora - 0.5472/48ore
    WAF - t3.medium - 0.0456/ora - 2.18888/48ore
    SIEM (wazuh) - m6i.2xlarge - 0.428/ora - /48ore
    SIEM alternativa da valutare più economica: m6i.large/xlarge
    Juice Shop - t3.small - 0.0228/ora - 1.0944/48ore

  # Backed AMI:
    AMI Waf:
    AMI SIEM:

  ## Networking
    Elastic IP NAT:
    VPC:
    NAT Gateway:


  ## Storage
    EBS:
      Snapshot EBS
    S3:
      S3 tfstate: 0,03 eur mese
      S3 log SIEM: 0,14 eur mese

  ## Secrets

  ## Loggin - Monitoring- Visibility


### Prezzi PROD