data "aws_caller_identity" "current" {}

locals {
  name_prefix = "${var.project}-${var.environment}"
  tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "Terraform"
  }

  # Chiavi pubbliche del team: un file .pub per persona in ansible-waf-bruteforce/ssh_keys/.
  team_keys = [
    for f in fileset("${path.module}/ssh_keys", "*.pub") :
    trimspace(file("${path.module}/ssh_keys/${f}"))
  ]

  # Con core.autocrlf=true su Windows i template vengono letti con CRLF:
  # si normalizza a LF, altrimenti lo shebang e le chiavi si rompono sulla VM.
  waf_userdata = replace(templatefile("${path.module}/user_data/bootstrap.sh.tftpl", {
    team_keys        = local.team_keys
    repo_url         = "https://github.com/JaniceBrun/Progetto_Lab_Integrato.git"
    repo_branch      = "ansible-waf-bruteforce"
    playbook         = "waf.yml"
    wazuh_manager_ip = module.wazuh.private_ip
    juiceshop_ip     = module.juice.private_ip
  }), "\r\n", "\n")

  wazuh_userdata = replace(templatefile("${path.module}/user_data/bootstrap.sh.tftpl", {
    team_keys        = local.team_keys
    repo_url         = "https://github.com/JaniceBrun/Progetto_Lab_Integrato.git"
    repo_branch      = "ansible-waf-bruteforce"
    playbook         = "wazuh.yml"
    wazuh_manager_ip = ""
    juiceshop_ip     = ""
  }), "\r\n", "\n")

  bastion_userdata = replace(templatefile("${path.module}/user_data/bastion.sh.tftpl", {
    team_keys = local.team_keys
  }), "\r\n", "\n")

  juice_userdata = replace(templatefile("${path.module}/user_data/bootstrap.sh.tftpl", {
    team_keys        = local.team_keys
    repo_url         = "https://github.com/JaniceBrun/Progetto_Lab_Integrato.git"
    repo_branch      = "ansible-waf-bruteforce"
    playbook         = "juiceshop.yml"
    wazuh_manager_ip = module.wazuh.private_ip
    juiceshop_ip     = ""
  }), "\r\n", "\n")
}

module "network" {
  source = "./modules/network"

  name_prefix         = local.name_prefix
  aws_region          = var.aws_region
  vpc_cidr            = var.vpc_cidr
  public_subnet_cidr  = var.public_subnet_cidr
  private_subnet_cidr = var.private_subnet_cidr
  tags                = local.tags
}

module "security_groups" {
  source = "./modules/security_groups"

  name_prefix = local.name_prefix
  vpc_id      = module.network.vpc_id
  tags        = local.tags

  bastion_allowed_cidrs = var.bastion_allowed_cidrs
}

module "juice" {
  source = "./modules/compute"

  name                = "${local.name_prefix}-juice"
  role                = "juice"
  instance_type       = var.juice_instance_type
  volume_gb           = var.juice_volume_gb
  subnet_id           = module.network.private_subnet_id
  security_group_ids  = [module.security_groups.juice_sg_id]
  key_name            = var.key_name
  lab_role_name       = var.lab_role_name
  associate_public_ip = false
  user_data           = local.juice_userdata
  tags                = local.tags

  depends_on = [module.network, module.security_groups]
}

module "waf" {
  source = "./modules/compute"

  name                = "${local.name_prefix}-waf"
  role                = "waf"
  instance_type       = var.waf_instance_type
  volume_gb           = var.waf_volume_gb
  subnet_id           = module.network.public_subnet_id
  security_group_ids  = [module.security_groups.waf_sg_id]
  key_name            = var.key_name
  lab_role_name       = var.lab_role_name
  associate_public_ip = true
  user_data           = local.waf_userdata
  tags                = local.tags

  depends_on = [module.network, module.security_groups]
}

module "wazuh" {
  source = "./modules/compute"

  name                = "${local.name_prefix}-wazuh"
  role                = "wazuh"
  instance_type       = var.wazuh_instance_type
  volume_gb           = var.wazuh_volume_gb
  subnet_id           = module.network.private_subnet_id
  security_group_ids  = [module.security_groups.wazuh_sg_id]
  key_name            = var.key_name
  lab_role_name       = var.lab_role_name
  associate_public_ip = false
  private_ip          = null
  user_data           = local.wazuh_userdata
  tags                = local.tags

  depends_on = [module.network, module.security_groups]
}

module "bastion" {
  source = "./modules/compute"

  name                = "${local.name_prefix}-bastion"
  role                = "bastion"
  instance_type       = var.bastion_instance_type
  volume_gb           = var.bastion_volume_gb
  subnet_id           = module.network.public_subnet_id
  security_group_ids  = [module.security_groups.bastion_sg_id]
  key_name            = var.key_name
  lab_role_name       = var.lab_role_name
  associate_public_ip = true
  user_data           = local.bastion_userdata
  tags                = local.tags

  depends_on = [module.network, module.security_groups]
}

resource "aws_eip" "waf" {
  instance   = module.waf.instance_id
  domain     = "vpc"
  depends_on = [module.network]
  tags       = merge(local.tags, { Name = "${local.name_prefix}-waf-eip" })
}

resource "aws_eip" "bastion" {
  instance   = module.bastion.instance_id
  domain     = "vpc"
  depends_on = [module.network]
  tags       = merge(local.tags, { Name = "${local.name_prefix}-bastion-eip" })
}
