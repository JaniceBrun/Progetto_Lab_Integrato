output "vpc_id" {
  value = module.network.vpc_id
}

output "public_subnet_id" {
  value = module.network.public_subnet_id
}

output "private_subnet_id" {
  value = module.network.private_subnet_id
}

output "juice_private_ip" {
  description = "IP privato Juice Shop - raggiungibile solo dal WAF (3000) e dal bastion (22)"
  value       = module.juice.private_ip
}

output "waf_public_ip" {
  description = "Elastic IP fisso WAF"
  value       = aws_eip.waf.public_ip
}

output "bastion_public_ip" {
  description = "Elastic IP fisso bastion - ssh -i ~/.ssh/<tua_chiave> ubuntu@<ip>"
  value       = aws_eip.bastion.public_ip
}

output "wazuh_private_ip" {
  description = "IP privato Wazuh - raggiungibile via bastion"
  value       = module.wazuh.private_ip
}

output "ssh_wazuh" {
  description = "Comando SSH per raggiungere Wazuh tramite bastion"
  value       = "ssh -J ubuntu@${aws_eip.bastion.public_ip} ubuntu@${module.wazuh.private_ip}"
}

output "instance_ids" {
  description = "ID delle istanze EC2"
  value = {
    bastion   = module.bastion.instance_id
    waf       = module.waf.instance_id
    juiceshop = module.juice.instance_id
    wazuh     = module.wazuh.instance_id
  }
}

output "private_ips" {
  description = "IP privati delle istanze EC2"
  value = {
    bastion   = module.bastion.private_ip
    waf       = module.waf.private_ip
    juiceshop = module.juice.private_ip
    wazuh     = module.wazuh.private_ip
  }
}
