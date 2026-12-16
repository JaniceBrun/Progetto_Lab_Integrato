locals {
  name_prefix = "${var.project}-${var.environment}"

  # IP privati fissi: WAF e Juice Shop devono conoscere l'IP di Wazuh/Juice
  # già nello user_data, e un riferimento all'output del modulo compute
  # (che usa for_each) creerebbe un ciclo.
  private_ips = {
    waf     = cidrhost(var.public_subnet_cidr, 10)
    bastion = cidrhost(var.public_subnet_cidr, 20)
    juice   = cidrhost(var.private_subnet_cidr, 10)
    wazuh   = cidrhost(var.private_subnet_cidr, 20)
  }

  # playbook = "" -> nessun ansible-pull (solo chiavi SSH e tool)
  vms = {
    waf     = { subnet = "public", public_ip = true, sizing = var.instance_sizing.waf, playbook = "waf.yml" }
    bastion = { subnet = "public", public_ip = true, sizing = var.instance_sizing.bastion, playbook = "" }
    juice   = { subnet = "private", public_ip = false, sizing = var.instance_sizing.juice, playbook = "juiceshop.yml" }
    wazuh   = { subnet = "private", public_ip = false, sizing = var.instance_sizing.wazuh, playbook = "wazuh.yml" }
  }

  subnet_ids = {
    public  = module.subnet_public.subnet_id
    private = module.subnet_private.subnet_id
  }

  public_vms = { for k, v in local.vms : k => v if v.public_ip }

  # Con core.autocrlf=true (Windows) il template può essere letto con CRLF:
  # si normalizza a LF, altrimenti lo shebang "#!/bin/bash\r" rompe il bootstrap.
  user_data = {
    for k, v in local.vms : k => replace(templatefile("${path.module}/../templates/bootstrap.sh.tftpl", {
      vm_role          = k
      playbook         = v.playbook
      repo_url         = var.ansible_repo_url
      repo_branch      = var.ansible_repo_branch
      playbook_dir     = var.ansible_playbook_dir
      wazuh_manager_ip = local.private_ips.wazuh
      juiceshop_ip     = local.private_ips.juice
      wazuh_version    = var.wazuh_version
      ssh_public_keys  = distinct(concat([var.bootstrap_public_key], var.team_ssh_public_keys))
    }), "\r\n", "\n")
  }
}

# ------------------------- Cifratura -------------------------
module "kms" {
  source = "./modules/kms"

  name                    = "${local.name_prefix}-lab"
  description             = "CMK per EBS e CloudWatch Logs di ${local.name_prefix}"
  allow_cloudwatch_logs   = true
  deletion_window_in_days = 30
}

# ------------------------- Networking -------------------------
module "vpc" {
  source = "./modules/vpc"

  name_prefix = local.name_prefix
  cidr_block  = var.vpc_cidr
}

module "internet_gateway" {
  source = "./modules/internet_gateway"

  name_prefix = local.name_prefix
  vpc_id      = module.vpc.vpc_id
}

module "subnet_public" {
  source = "./modules/subnet"

  name              = "${local.name_prefix}-public"
  tier              = "public"
  vpc_id            = module.vpc.vpc_id
  cidr_block        = var.public_subnet_cidr
  availability_zone = var.availability_zone
}

module "subnet_private" {
  source = "./modules/subnet"

  name              = "${local.name_prefix}-private"
  tier              = "private"
  vpc_id            = module.vpc.vpc_id
  cidr_block        = var.private_subnet_cidr
  availability_zone = var.availability_zone
}

module "nat_eip" {
  source = "./modules/elastic_ip"

  name = "${local.name_prefix}-nat-eip"

  depends_on = [module.internet_gateway]
}

module "nat_gateway" {
  source = "./modules/nat_gateway"

  name          = "${local.name_prefix}-nat"
  subnet_id     = module.subnet_public.subnet_id
  allocation_id = module.nat_eip.allocation_id

  depends_on = [module.internet_gateway]
}

module "route_table_public" {
  source = "./modules/route_table"

  name       = "${local.name_prefix}-rt-public"
  vpc_id     = module.vpc.vpc_id
  subnet_id  = module.subnet_public.subnet_id
  gateway_id = module.internet_gateway.internet_gateway_id
}

module "route_table_private" {
  source = "./modules/route_table"

  name           = "${local.name_prefix}-rt-private"
  vpc_id         = module.vpc.vpc_id
  subnet_id      = module.subnet_private.subnet_id
  nat_gateway_id = module.nat_gateway.nat_gateway_id
}

# ------------------------- VPC Flow Logs -------------------------
module "flow_log_group" {
  source = "./modules/cloudwatch_log_group"

  name              = "/aws/vpc/${local.name_prefix}-flow-logs"
  retention_in_days = var.flow_logs_retention_days
  kms_key_arn       = module.kms.key_arn
}

module "flow_log_role" {
  source = "./modules/iam_flow_logs_role"

  name          = "${local.name_prefix}-flow-logs"
  log_group_arn = module.flow_log_group.log_group_arn
}

module "vpc_flow_log" {
  source = "./modules/vpc_flow_log"

  name          = "${local.name_prefix}-flow-log"
  vpc_id        = module.vpc.vpc_id
  iam_role_arn  = module.flow_log_role.role_arn
  log_group_arn = module.flow_log_group.log_group_arn
}

# ------------------------- Security group -------------------------
module "security_groups" {
  source = "./modules/security_groups"

  name_prefix    = local.name_prefix
  vpc_id         = module.vpc.vpc_id
  team_ssh_cidrs = var.team_ssh_cidrs
}

# ------------------------- Compute -------------------------
module "ubuntu_ami" {
  source = "./modules/ubuntu_ami"
}

module "key_pair" {
  source = "./modules/key_pair"

  key_name   = "${local.name_prefix}-bootstrap"
  public_key = var.bootstrap_public_key
}

module "compute" {
  source   = "./modules/compute"
  for_each = local.vms

  name                  = "${local.name_prefix}-${each.key}"
  role                  = each.key
  ami_id                = module.ubuntu_ami.ami_id
  instance_type         = each.value.sizing.instance_type
  volume_gb             = each.value.sizing.volume_gb
  subnet_id             = local.subnet_ids[each.value.subnet]
  private_ip            = local.private_ips[each.key]
  security_group_ids    = [module.security_groups.security_group_ids[each.key]]
  key_name              = module.key_pair.key_name
  kms_key_arn           = module.kms.key_arn
  instance_profile_name = var.instance_profile_name
  user_data             = local.user_data[each.key]

  # Le VM private escono tramite NAT: la route deve esistere prima del bootstrap
  depends_on = [module.route_table_private, module.route_table_public]
}

module "vm_eips" {
  source   = "./modules/elastic_ip"
  for_each = local.public_vms

  name        = "${local.name_prefix}-${each.key}-eip"
  instance_id = module.compute[each.key].instance_id

  depends_on = [module.internet_gateway]
}
