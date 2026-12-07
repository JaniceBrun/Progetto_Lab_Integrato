resource "aws_security_group" "juice" {
  name        = "${var.name_prefix}-sg-juice"
  description = "Juice Shop"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name_prefix}-sg-juice" })
}

resource "aws_security_group" "waf" {
  name        = "${var.name_prefix}-sg-waf"
  description = "WAF"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name_prefix}-sg-waf" })
}

resource "aws_security_group" "wazuh" {
  name        = "${var.name_prefix}-sg-wazuh"
  description = "Wazuh SIEM"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name_prefix}-sg-wazuh" })
}

resource "aws_security_group" "bastion" {
  name        = "${var.name_prefix}-sg-bastion"
  description = "Bastion host per accesso SSH a Wazuh"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name_prefix}-sg-bastion" })
}
