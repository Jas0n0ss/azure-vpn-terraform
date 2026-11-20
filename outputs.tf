output "vm_public_ips" {
  value = { for k in local.vms : k => azurerm_public_ip.pip[k].ip_address }
}

output "ssh_commands" {
  value = {
    for k in local.vms :
    k => "ssh -i ${var.ssh_private_key_path} ${var.admin_username}@${azurerm_public_ip.pip[k].ip_address}"
  }
}

output "vless_link_files" {
  description = "Local files containing each VLESS share link (import into v2rayN, Shadowrocket, sing-box, etc.)"
  value       = { for k in local.vms : k => "${path.module}/output/${k}.txt" }
}
