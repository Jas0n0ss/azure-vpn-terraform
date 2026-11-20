locals {
  vms = toset(var.vm_names)
  # Assign zones round-robin; null when no zones are given
  zone = {
    for i, n in var.vm_names :
    n => length(var.availability_zones) > 0 ? var.availability_zones[i % length(var.availability_zones)] : null
  }
  is_spot        = var.vm_priority == "Spot"
  trusted_launch = var.security_type == "TrustedLaunch"
  tags = {
    purpose = "vpn"
    managed = "terraform"
  }
}

# ============================================================
# Resource group and network (one region, shared by all VMs)
# ============================================================
resource "azurerm_resource_group" "rg" {
  name     = var.resource_group_name
  location = var.location
  tags     = local.tags
}

resource "azurerm_virtual_network" "vnet" {
  name                = "vpn-vnet"
  address_space       = var.vnet_address_space
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  tags                = local.tags
}

resource "azurerm_subnet" "snet" {
  name                 = "vpn-subnet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = var.subnet_address_prefixes
}

resource "azurerm_network_security_group" "nsg" {
  name                = "vpn-nsg"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  tags                = local.tags

  security_rule {
    name                       = "Allow-SSH-22"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.ssh_allowed_cidr
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "Allow-Xray-${var.xray_port}"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = tostring(var.xray_port)
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "snet_nsg" {
  subnet_id                 = azurerm_subnet.snet.id
  network_security_group_id = azurerm_network_security_group.nsg.id
}

# ============================================================
# Per VM: public IP, NIC and Xray credentials
# ============================================================
resource "azurerm_public_ip" "pip" {
  for_each            = local.vms
  name                = "pip-${each.key}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = local.zone[each.key] == null ? null : [local.zone[each.key]]
  tags                = local.tags
}

resource "azurerm_network_interface" "nic" {
  for_each            = local.vms
  name                = "nic-${each.key}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  tags                = local.tags

  accelerated_networking_enabled = var.accelerated_networking_enabled

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.snet.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.pip[each.key].id
  }
}

resource "random_uuid" "xray" {
  for_each = local.vms
}

resource "random_id" "short_id" {
  for_each    = local.vms
  byte_length = 8
}

# ============================================================
# Linux VMs (cloud-init installs and configures Xray-core on first boot)
# ============================================================
resource "azurerm_linux_virtual_machine" "vm" {
  for_each                        = local.vms
  name                            = each.key
  computer_name                   = lower(each.key)
  location                        = azurerm_resource_group.rg.location
  resource_group_name             = azurerm_resource_group.rg.name
  size                            = var.vm_size
  admin_username                  = var.admin_username
  network_interface_ids           = [azurerm_network_interface.nic[each.key].id]
  disable_password_authentication = true
  zone                            = local.zone[each.key]

  # Billing
  priority        = var.vm_priority
  eviction_policy = local.is_spot ? "Deallocate" : null
  max_bid_price   = local.is_spot ? -1 : null

  # Security type
  secure_boot_enabled = local.trusted_launch
  vtpm_enabled        = local.trusted_launch

  # Patching
  patch_mode = var.patch_mode

  dynamic "boot_diagnostics" {
    for_each = var.boot_diagnostics_enabled ? [1] : []
    content {
      storage_account_uri = null # managed storage account
    }
  }

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(pathexpand(var.ssh_public_key_path))
  }

  os_disk {
    caching              = var.os_disk_caching
    storage_account_type = var.os_disk_type
    disk_size_gb         = var.os_disk_size_gb
  }

  source_image_reference {
    publisher = var.os_image.publisher
    offer     = var.os_image.offer
    sku       = var.os_image.sku
    version   = var.os_image.version
  }

  custom_data = base64encode(templatefile("${path.module}/templates/xray-bootstrap.sh.tftpl", {
    name        = each.key
    public_ip   = azurerm_public_ip.pip[each.key].ip_address
    port        = var.xray_port
    uuid        = random_uuid.xray[each.key].result
    short_id    = random_id.short_id[each.key].hex
    sni         = var.reality_sni
    fingerprint = var.reality_fingerprint
    log_level   = var.xray_log_level
    prerelease  = var.xray_prerelease
    enable_bbr  = var.enable_bbr
  }))

  tags = merge(local.tags, { role = each.key })

  depends_on = [azurerm_subnet_network_security_group_association.snet_nsg]
}

# ============================================================
# Wait for cloud-init, then copy each VLESS link to output/<VM>.txt
# ============================================================
resource "terraform_data" "fetch_link" {
  for_each = var.fetch_vless_link ? local.vms : toset([])

  triggers_replace = [azurerm_linux_virtual_machine.vm[each.key].id]

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      mkdir -p "${path.module}/output"
      OUT="${path.module}/output/${each.key}.txt"
      SSH="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10 -o LogLevel=ERROR -i ${pathexpand(var.ssh_private_key_path)} ${var.admin_username}@${azurerm_public_ip.pip[each.key].ip_address}"
      for i in $(seq 1 60); do
        if $SSH "sudo cloud-init status --wait >/dev/null 2>&1; sudo cat /etc/xray-share/link.txt" > "$OUT.tmp" 2>/dev/null && [ -s "$OUT.tmp" ]; then
          mv "$OUT.tmp" "$OUT"; chmod 600 "$OUT"
          echo "[${each.key}] VLESS link saved to $OUT"
          exit 0
        fi
        echo "[${each.key}] waiting for VM / Xray install ($i/60)..."
        sleep 10
      done
      rm -f "$OUT.tmp"
      echo "[${each.key}] ERROR: could not fetch link; check /var/log/xray-bootstrap.log on the VM" >&2
      exit 1
    EOT
  }
}
