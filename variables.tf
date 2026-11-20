# ============================================================
# Azure
# ============================================================
variable "subscription_id" {
  description = "Azure subscription ID. Leave empty to use the ARM_SUBSCRIPTION_ID environment variable (deploy.sh sets it from the az CLI)."
  type        = string
  default     = ""
}

variable "resource_group_name" {
  description = "Resource group name."
  type        = string
  default     = "HOME-VPN"
}

variable "location" {
  description = "Azure region. eastasia = Hong Kong."
  type        = string
  default     = "eastasia"
}

# ============================================================
# Virtual machines
# ============================================================
variable "vm_names" {
  description = "One VM is created per name."
  type        = list(string)
  default     = ["VPN-HK-1", "VPN-HK-2"]

  validation {
    condition     = length(var.vm_names) > 0 && length(var.vm_names) == length(distinct(var.vm_names))
    error_message = "vm_names must be non-empty and unique."
  }
}

variable "vm_size" {
  description = "VM size. Standard_B2ls_v2 = 2 vCPU / 4 GiB and supports accelerated networking."
  type        = string
  default     = "Standard_B2ls_v2"
}

variable "admin_username" {
  description = "VM admin username."
  type        = string
  default     = "azureuser"
}

variable "ssh_public_key_path" {
  description = "Local SSH public key installed on the VMs."
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "ssh_private_key_path" {
  description = "Local SSH private key used to fetch the VLESS links after deployment. Must match the public key."
  type        = string
  default     = "~/.ssh/id_ed25519"
}

variable "vm_priority" {
  description = "Billing: Regular (pay-as-you-go) or Spot (cheaper, can be evicted)."
  type        = string
  default     = "Regular"

  validation {
    condition     = contains(["Regular", "Spot"], var.vm_priority)
    error_message = "vm_priority must be Regular or Spot."
  }
}

variable "availability_zones" {
  description = "Availability zones assigned to VMs round-robin. [] = no zone. Example: [\"1\", \"2\"]."
  type        = list(string)
  default     = []
}

variable "security_type" {
  description = "Standard or TrustedLaunch (Secure Boot + vTPM)."
  type        = string
  default     = "Standard"

  validation {
    condition     = contains(["Standard", "TrustedLaunch"], var.security_type)
    error_message = "security_type must be Standard or TrustedLaunch."
  }
}

variable "boot_diagnostics_enabled" {
  description = "Enable boot diagnostics with a managed storage account (enables the serial console)."
  type        = bool
  default     = true
}

variable "patch_mode" {
  description = "OS patching: ImageDefault or AutomaticByPlatform."
  type        = string
  default     = "ImageDefault"

  validation {
    condition     = contains(["ImageDefault", "AutomaticByPlatform"], var.patch_mode)
    error_message = "patch_mode must be ImageDefault or AutomaticByPlatform."
  }
}

# ============================================================
# OS image and disk
# ============================================================
variable "os_image" {
  description = "Marketplace image."
  type = object({
    publisher = string
    offer     = string
    sku       = string
    version   = string
  })
  default = {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}

variable "os_disk_type" {
  description = "OS disk type: Standard_LRS (HDD), StandardSSD_LRS or Premium_LRS."
  type        = string
  default     = "StandardSSD_LRS"
}

variable "os_disk_size_gb" {
  description = "OS disk size in GB."
  type        = number
  default     = 30
}

variable "os_disk_caching" {
  description = "OS disk caching: ReadWrite, ReadOnly or None."
  type        = string
  default     = "ReadWrite"

  validation {
    condition     = contains(["ReadWrite", "ReadOnly", "None"], var.os_disk_caching)
    error_message = "os_disk_caching must be ReadWrite, ReadOnly or None."
  }
}

# ============================================================
# Network
# ============================================================
variable "vnet_address_space" {
  description = "VNet address space."
  type        = list(string)
  default     = ["10.0.0.0/16"]
}

variable "subnet_address_prefixes" {
  description = "Subnet address prefixes."
  type        = list(string)
  default     = ["10.0.1.0/24"]
}

variable "ssh_allowed_cidr" {
  description = "Source allowed to reach SSH (22). * = anywhere (password login is disabled)."
  type        = string
  default     = "*"
}

variable "accelerated_networking_enabled" {
  description = "Enable Azure accelerated networking (SR-IOV). The VM size must support it."
  type        = bool
  default     = true
}

variable "enable_bbr" {
  description = "Enable BBR TCP congestion control on the VMs."
  type        = bool
  default     = true
}

# ============================================================
# Xray-core (VLESS + REALITY + XTLS Vision)
# ============================================================
variable "xray_port" {
  description = "Xray listen port."
  type        = number
  default     = 443
}

variable "reality_sni" {
  description = "REALITY target site. Must support TLS 1.3 and HTTP/2."
  type        = string
  default     = "www.microsoft.com"
}

variable "reality_fingerprint" {
  description = "Client uTLS fingerprint: chrome, safari, firefox, random, etc."
  type        = string
  default     = "chrome"
}

variable "xray_log_level" {
  description = "Xray log level: debug, info, warning, error or none."
  type        = string
  default     = "warning"

  validation {
    condition     = contains(["debug", "info", "warning", "error", "none"], var.xray_log_level)
    error_message = "xray_log_level must be debug, info, warning, error or none."
  }
}

variable "xray_prerelease" {
  description = "true = install the latest release including pre-releases (--beta); false = latest stable."
  type        = bool
  default     = false
}

variable "fetch_vless_link" {
  description = "SSH into each VM after deployment to fetch its VLESS link. Set to false for emulator tests."
  type        = bool
  default     = true
}
