output "vpc_id" {
  description = "ID della VPC"
  value       = module.vpc.vpc_id
}

output "instance_ids" {
  description = "ID delle EC2 per ruolo"
  value       = { for k, m in module.compute : k => m.instance_id }
}

output "private_ips" {
  description = "IP privati per ruolo"
  value       = { for k, m in module.compute : k => m.private_ip }
}

output "bastion_public_ip" {
  description = "Elastic IP del bastion"
  value       = module.vm_eips["bastion"].public_ip
}

output "waf_public_ip" {
  description = "Elastic IP del WAF (unico ingresso pubblico)"
  value       = module.vm_eips["waf"].public_ip
}

output "ansible_inventory" {
  description = "Inventory YAML per Ansible (VM private via ProxyJump sul bastion)"
  value = yamlencode({
    all = {
      vars = {
        ansible_user = var.ansible_user
      }
      children = {
        bastion = {
          hosts = {
            bastion = { ansible_host = module.vm_eips["bastion"].public_ip }
          }
        }
        managed = {
          vars = {
            ansible_ssh_common_args = "-o ProxyJump=${var.ansible_user}@${module.vm_eips["bastion"].public_ip}"
          }
          children = {
            waf = {
              hosts = { waf = { ansible_host = module.compute["waf"].private_ip } }
            }
            juice = {
              hosts = { juice = { ansible_host = module.compute["juice"].private_ip } }
            }
            wazuh = {
              hosts = { wazuh = { ansible_host = module.compute["wazuh"].private_ip } }
            }
          }
        }
      }
    }
  })
}

output "ssh_commands" {
  description = "Comandi SSH verso le VM (le private tramite ProxyJump sul bastion)"
  value = merge(
    { bastion = "ssh ${var.ansible_user}@${module.vm_eips["bastion"].public_ip}" },
    {
      for k in ["waf", "juice", "wazuh"] :
      k => "ssh -J ${var.ansible_user}@${module.vm_eips["bastion"].public_ip} ${var.ansible_user}@${module.compute[k].private_ip}"
    }
  )
}

output "wazuh_dashboard_tunnel" {
  description = "Tunnel SSH per aprire la dashboard Wazuh su https://localhost:8443"
  value       = "ssh -N -L 8443:${module.compute["wazuh"].private_ip}:443 ${var.ansible_user}@${module.vm_eips["bastion"].public_ip}"
}
