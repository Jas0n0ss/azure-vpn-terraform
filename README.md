# Azure Xray VPN (Terraform)

One-click Terraform deployment of [Xray-core](https://github.com/XTLS/Xray-core) proxy servers on Azure, using **VLESS + REALITY + XTLS Vision**. No domain or TLS certificate is required.

By default it deploys two 2 vCPU / 4 GiB Ubuntu 24.04 VMs in Hong Kong (`eastasia`), installs Xray-core with the official [XTLS/Xray-install](https://github.com/XTLS/Xray-install) script, and writes a ready-to-import `vless://` share link for each server to your machine.

## Features

- **One command** to deploy (`./deploy.sh`) and one to tear down (`./deploy.sh destroy`)
- **VLESS + REALITY + Vision**, the transport recommended by the Xray project
- **Unique credentials per server**: UUID and short ID from Terraform, x25519 key pair generated on the VM
- **SSH key login only** (password authentication disabled)
- **Accelerated networking** and **BBR** enabled by default
- **Every VM parameter is configurable** in one `terraform.tfvars` file
- **Local emulator test** with floci before spending money on Azure

## Architecture

```text
                    Azure region (eastasia)
  ┌──────────────────────────────────────────────────────────┐
  │  Resource group: HOME-VPN                                │
  │                                                          │
  │  VNet 10.0.0.0/16 ── Subnet 10.0.1.0/24 ── NSG           │
  │                         │                 (22, 443/tcp)  │
  │            ┌────────────┴────────────┐                   │
  │       VPN-HK-1                   VPN-HK-2                │
  │   Static public IP          Static public IP             │
  │   Xray :443 (REALITY)       Xray :443 (REALITY)          │
  └──────────────────────────────────────────────────────────┘
          ▲                              ▲
          └──── VLESS + REALITY clients ─┘
```

On first boot, cloud-init runs [`templates/xray-bootstrap.sh.tftpl`](templates/xray-bootstrap.sh.tftpl), which:

1. Enables BBR (optional)
2. Installs Xray-core with the official install script
3. Generates the REALITY x25519 key pair
4. Writes `/usr/local/etc/xray/config.json`, checks it, and starts the `xray` service
5. Saves the share link to `/etc/xray-share/link.txt`

Terraform then connects over SSH, waits for cloud-init to finish, and copies each link to `output/<VM-NAME>.txt`.

## Prerequisites

| Tool | Notes |
|---|---|
| [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.5 | Tested with 1.15 |
| [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) | Logged in with `az login` |
| SSH key pair | Default `~/.ssh/id_ed25519` (`ssh-keygen -t ed25519`) |
| Azure subscription | Needs vCPU quota for the chosen VM size in the chosen region |

## Quick start

```bash
git clone https://github.com/Jas0n0ss/azure-vpn-terraform.git
cd azure-vpn-terraform

az login                      # choose the subscription to deploy into
./deploy.sh plan              # optional: preview the resources
./deploy.sh                   # deploy (about 5-10 minutes)
```

On the first run, `deploy.sh` copies `terraform.tfvars.example` to `terraform.tfvars`. Edit that file to change any setting.

When the run finishes, the script prints the public IPs, SSH commands and VLESS links:

```text
--- VPN-HK-1 ---
vless://<uuid>@<ip>:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=www.microsoft.com&fp=chrome&pbk=<key>&sid=<id>&type=tcp&headerType=none#VPN-HK-1
```

Import the link into any Xray-compatible client, such as v2rayN, v2rayNG, Shadowrocket, Streisand, NekoBox or sing-box.

To remove everything:

```bash
./deploy.sh destroy
```

## Configuration

All settings live in `terraform.tfvars`. See [`terraform.tfvars.example`](terraform.tfvars.example) for the documented defaults.

### Azure

| Variable | Default | Description |
|---|---|---|
| `subscription_id` | `""` | Empty = use the current `az` subscription |
| `resource_group_name` | `HOME-VPN` | Resource group |
| `location` | `eastasia` | Region (Hong Kong) |

### Virtual machines

| Variable | Default | Description |
|---|---|---|
| `vm_names` | `["VPN-HK-1", "VPN-HK-2"]` | One VM per name |
| `vm_size` | `Standard_B2ls_v2` | 2 vCPU / 4 GiB, supports accelerated networking |
| `admin_username` | `azureuser` | Admin user |
| `ssh_public_key_path` | `~/.ssh/id_ed25519.pub` | Installed on the VMs |
| `ssh_private_key_path` | `~/.ssh/id_ed25519` | Used to fetch the links; must match the public key |
| `vm_priority` | `Regular` | `Regular` or `Spot` |
| `availability_zones` | `[]` | e.g. `["1", "2"]`, assigned round-robin |
| `security_type` | `Standard` | `Standard` or `TrustedLaunch` |
| `boot_diagnostics_enabled` | `true` | Managed storage; enables the serial console |
| `patch_mode` | `ImageDefault` | `ImageDefault` or `AutomaticByPlatform` |

### OS image and disk

| Variable | Default | Description |
|---|---|---|
| `os_image` | Ubuntu 24.04 LTS | `publisher` / `offer` / `sku` / `version` |
| `os_disk_type` | `StandardSSD_LRS` | `Standard_LRS`, `StandardSSD_LRS` or `Premium_LRS` |
| `os_disk_size_gb` | `30` | OS disk size |
| `os_disk_caching` | `ReadWrite` | `ReadWrite`, `ReadOnly` or `None` |

### Network

| Variable | Default | Description |
|---|---|---|
| `vnet_address_space` | `["10.0.0.0/16"]` | VNet range |
| `subnet_address_prefixes` | `["10.0.1.0/24"]` | Subnet range |
| `ssh_allowed_cidr` | `*` | Restrict SSH, e.g. `203.0.113.10/32` |
| `accelerated_networking_enabled` | `true` | Requires a supported VM size |
| `enable_bbr` | `true` | BBR congestion control |

### Xray-core

| Variable | Default | Description |
|---|---|---|
| `xray_port` | `443` | Listen port, opened in the NSG |
| `reality_sni` | `www.microsoft.com` | REALITY target; must support TLS 1.3 and HTTP/2 |
| `reality_fingerprint` | `chrome` | Client uTLS fingerprint |
| `xray_log_level` | `warning` | `debug`, `info`, `warning`, `error` or `none` |
| `xray_prerelease` | `false` | `true` installs pre-releases (`--beta`) |
| `fetch_vless_link` | `true` | Fetch the links over SSH after deployment |

### VM size and accelerated networking

The first-generation `Standard_B2s` does **not** support accelerated networking. If you switch to it, set `accelerated_networking_enabled = false`. Other 2 vCPU / 4 GiB sizes that support it include `Standard_F2s_v2` and `Standard_D2ls_v5`.

## Testing locally with floci

[`floci-test.sh`](floci-test.sh) runs the configuration against a local floci-az Azure emulator, so you can check the Terraform without touching a real subscription.

```bash
floci az start
./floci-test.sh plan
./floci-test.sh apply
./floci-test.sh destroy
```

How it works:

- Terraform runs inside the `hashicorp/terraform` Docker image, sharing the `floci-az` container's network, so `localhost:4577` is the emulator.
- floci's self-signed certificate is trusted only inside that container. Your macOS keychain and `~/.azure` are not changed.
- State is kept in a separate `floci` workspace under `.floci/`, isolated from real deployments.
- `fetch_vless_link` is forced to `false`, because the emulator does not boot real VMs.

The emulator checks the Azure resources and their parameters. It cannot check the Xray install or the VLESS link, which only work on real VMs.

## Project structure

```text
.
├── main.tf                         # Network, NSG, public IPs, NICs, VMs, link fetch
├── variables.tf                    # All input variables with validation
├── outputs.tf                      # Public IPs, SSH commands, link file paths
├── versions.tf                     # Terraform and provider versions
├── terraform.tfvars.example        # Documented example settings
├── templates/
│   └── xray-bootstrap.sh.tftpl     # cloud-init script: Xray install and config
├── deploy.sh                       # One-click deploy / plan / destroy
└── floci-test.sh                   # Local emulator test
```

## Security notes

- `terraform.tfvars`, Terraform state and `output/` are git-ignored. State and `output/` contain the VLESS credentials, so never commit them.
- Password login is disabled, and SSH accepts key authentication only. Set `ssh_allowed_cidr` to your own IP to reduce exposure.
- Each server has its own UUID, short ID and REALITY key pair. Run `./deploy.sh destroy && ./deploy.sh` to rotate them.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `SkuNotAvailable` or quota error | Pick another `vm_size` or region, or request more quota |
| Accelerated networking error | The VM size does not support it; set `accelerated_networking_enabled = false` |
| Link fetch times out | `ssh` to the VM and read `/var/log/xray-bootstrap.log` |
| Client cannot connect | Check `systemctl status xray` on the VM, and that the client time is correct |
| Wrong subscription | `az account set --subscription <id>` before `./deploy.sh` |

## Disclaimer

This project is for learning and for personal use where it is legal. You are responsible for complying with Azure's terms of service and with the laws that apply to you. Azure resources cost money while they exist; run `./deploy.sh destroy` when you no longer need them.
