# Regole dei security group (vedi docs/cloud/security_group.md).
# Il traffico tra VM è ammesso solo per riferimento al security group di
# origine/destinazione; verso internet solo 80/443 in uscita.

locals {
  internet_cidr = "0.0.0.0/0"
}

# =============================================================================
# sg-waf (VM WAF) - reverse proxy + ModSecurity, unico ingresso pubblico
# =============================================================================

locals {
  waf_ingress = {
    http_internet  = { port = 80, cidr = local.internet_cidr, sg = null, desc = "HTTP pubblico - solo redirect 301 a HTTPS" }
    https_internet = { port = 443, cidr = local.internet_cidr, sg = null, desc = "HTTPS pubblico - Juice Shop via WAF" }
    ssh_bastion    = { port = 22, cidr = null, sg = aws_security_group.bastion.id, desc = "Amministrazione via bastion" }
    ssh_internet   = { port = 22, cidr = local.internet_cidr, sg = null, desc = "SSH diretto del team" }
  }
  waf_egress = {
    juice_3000     = { port = 3000, cidr = null, sg = aws_security_group.juice.id, desc = "Inoltro richieste a Juice Shop" }
    wazuh_1514     = { port = 1514, cidr = null, sg = aws_security_group.wazuh.id, desc = "Eventi agent Wazuh" }
    wazuh_1515     = { port = 1515, cidr = null, sg = aws_security_group.wazuh.id, desc = "Registrazione agent Wazuh" }
    http_internet  = { port = 80, cidr = local.internet_cidr, sg = null, desc = "apt e repository (via IGW)" }
    https_internet = { port = 443, cidr = local.internet_cidr, sg = null, desc = "apt e repository (via IGW)" }
  }
}

resource "aws_vpc_security_group_ingress_rule" "waf" {
  for_each                     = local.waf_ingress
  security_group_id            = aws_security_group.waf.id
  cidr_ipv4                    = each.value.cidr
  referenced_security_group_id = each.value.sg
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
  description                  = each.value.desc
}

resource "aws_vpc_security_group_egress_rule" "waf" {
  for_each                     = local.waf_egress
  security_group_id            = aws_security_group.waf.id
  cidr_ipv4                    = each.value.cidr
  referenced_security_group_id = each.value.sg
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
  description                  = each.value.desc
}

# =============================================================================
# sg-bastion (VM bastion host) - unico accesso amministrativo
# =============================================================================

locals {
  bastion_egress = {
    ssh_waf        = { port = 22, cidr = null, sg = aws_security_group.waf.id, desc = "SSH / ProxyJump verso WAF" }
    ssh_juice      = { port = 22, cidr = null, sg = aws_security_group.juice.id, desc = "SSH / ProxyJump verso Juice Shop" }
    ssh_wazuh      = { port = 22, cidr = null, sg = aws_security_group.wazuh.id, desc = "SSH / ProxyJump verso Wazuh" }
    https_wazuh    = { port = 443, cidr = null, sg = aws_security_group.wazuh.id, desc = "Dashboard Wazuh (forward dal bastion)" }
    http_internet  = { port = 80, cidr = local.internet_cidr, sg = null, desc = "Aggiornamenti e pacchetti (via IGW)" }
    https_internet = { port = 443, cidr = local.internet_cidr, sg = null, desc = "Aggiornamenti e pacchetti (via IGW)" }
  }
}

resource "aws_vpc_security_group_ingress_rule" "bastion_ssh" {
  for_each          = toset(var.bastion_allowed_cidrs)
  security_group_id = aws_security_group.bastion.id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  description       = "SSH dal team"
}

resource "aws_vpc_security_group_egress_rule" "bastion" {
  for_each                     = local.bastion_egress
  security_group_id            = aws_security_group.bastion.id
  cidr_ipv4                    = each.value.cidr
  referenced_security_group_id = each.value.sg
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
  description                  = each.value.desc
}

# =============================================================================
# sg-app (VM Juice Shop) - raggiungibile solo dal WAF
# =============================================================================

locals {
  juice_ingress = {
    app_waf     = { port = 3000, sg = aws_security_group.waf.id, desc = "Richieste dal reverse proxy" }
    ssh_bastion = { port = 22, sg = aws_security_group.bastion.id, desc = "Amministrazione via bastion" }
  }
  juice_egress = {
    wazuh_1514     = { port = 1514, cidr = null, sg = aws_security_group.wazuh.id, desc = "Eventi agent Wazuh" }
    wazuh_1515     = { port = 1515, cidr = null, sg = aws_security_group.wazuh.id, desc = "Registrazione agent Wazuh" }
    http_internet  = { port = 80, cidr = local.internet_cidr, sg = null, desc = "apt e immagine Docker (via NAT)" }
    https_internet = { port = 443, cidr = local.internet_cidr, sg = null, desc = "apt e immagine Docker (via NAT)" }
  }
}

resource "aws_vpc_security_group_ingress_rule" "juice" {
  for_each                     = local.juice_ingress
  security_group_id            = aws_security_group.juice.id
  referenced_security_group_id = each.value.sg
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
  description                  = each.value.desc
}

resource "aws_vpc_security_group_egress_rule" "juice" {
  for_each                     = local.juice_egress
  security_group_id            = aws_security_group.juice.id
  cidr_ipv4                    = each.value.cidr
  referenced_security_group_id = each.value.sg
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
  description                  = each.value.desc
}

# =============================================================================
# sg-wazuh (VM SIEM) - manager, indexer e dashboard
# =============================================================================

locals {
  wazuh_ingress = {
    agent_1514_waf   = { port = 1514, sg = aws_security_group.waf.id, desc = "Log agent dal WAF" }
    agent_1514_juice = { port = 1514, sg = aws_security_group.juice.id, desc = "Log agent da Juice Shop" }
    agent_1515_waf   = { port = 1515, sg = aws_security_group.waf.id, desc = "Registrazione agent dal WAF" }
    agent_1515_juice = { port = 1515, sg = aws_security_group.juice.id, desc = "Registrazione agent da Juice Shop" }
    ssh_bastion      = { port = 22, sg = aws_security_group.bastion.id, desc = "Amministrazione via bastion" }
    https_bastion    = { port = 443, sg = aws_security_group.bastion.id, desc = "Dashboard via bastion" }
  }
  wazuh_egress = {
    http_internet  = { port = 80, desc = "apt e feed vulnerabilita (via NAT)" }
    https_internet = { port = 443, desc = "apt e feed vulnerabilita (via NAT)" }
  }
}

resource "aws_vpc_security_group_ingress_rule" "wazuh" {
  for_each                     = local.wazuh_ingress
  security_group_id            = aws_security_group.wazuh.id
  referenced_security_group_id = each.value.sg
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
  description                  = each.value.desc
}

resource "aws_vpc_security_group_egress_rule" "wazuh" {
  for_each          = local.wazuh_egress
  security_group_id = aws_security_group.wazuh.id
  cidr_ipv4         = local.internet_cidr
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
  description       = each.value.desc
}
