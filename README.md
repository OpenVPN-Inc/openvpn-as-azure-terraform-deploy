
# OpenVPN Access Server Deployment on Azure Cloud Using Terraform

This Terraform project automates the deployment of an **OpenVPN Access Server**. You can choose one of three images:

- **ubuntu** (default): Access Server is installed on a generic Linux virtual machine (Ubuntu 26.04 LTS) by a custom script sent as Azure **user data** and executed via **cloud-init**.
- **byol** and **tiered**: the OpenVPN Access Server images from the Azure Marketplace. Access Server is already installed, and the user data script only sets it up.

## Prerequisites

- Azure Cloud account with permissions to manage resource groups, virtual networks, and virtual machines.
- **Azure CLI** installed and logged in (`az login`), and **Terraform** 1.6 or later (1.7 or later to run the module tests with `terraform test`).
- An SSH key. You can use your own public key, use a key that already exists in Azure, or let Terraform generate one.
- The Azure subscription ID, set in `subscription_id` or in the `ARM_SUBSCRIPTION_ID` environment variable.

## Authentication

The `azurerm` provider supports several ways to sign in to Azure. This project does not set any credentials in the code. Choose the method with environment variables. The provider checks them before it uses the Azure CLI login.

| Method | When to use | Settings |
|--------|-------------|----------|
| Azure CLI | Local work (default) | Run `az login`. No other setting is needed. |
| Managed identity | Terraform runs on an Azure resource that has an identity | `ARM_USE_MSI=true`. For a user-assigned identity, also set `ARM_CLIENT_ID`. |
| OIDC (workload identity federation) | CI/CD, for example GitHub Actions or Azure DevOps | `ARM_USE_OIDC=true`, `ARM_CLIENT_ID`, `ARM_TENANT_ID` |
| Service principal with client secret | No other method is possible | `ARM_CLIENT_ID`, `ARM_CLIENT_SECRET`, `ARM_TENANT_ID` |
| Service principal with client certificate | You do not want to use a secret | `ARM_CLIENT_ID`, `ARM_CLIENT_CERTIFICATE_PATH`, `ARM_CLIENT_CERTIFICATE_PASSWORD`, `ARM_TENANT_ID` |

For all methods, set the subscription with `subscription_id` or `ARM_SUBSCRIPTION_ID`.

Example with a service principal:

```bash
export ARM_SUBSCRIPTION_ID="<subscription-id>"
export ARM_TENANT_ID="<tenant-id>"
export ARM_CLIENT_ID="<client-id>"
export ARM_CLIENT_SECRET="<client-secret>"
terraform plan
```

Notes:

- If `ARM_CLIENT_ID` or other `ARM_*` variables are set, they take priority over the Azure CLI login.
- Use environment variables for secrets. Never put them in `.tf` or `terraform.tfvars` files, and never commit them to git.
- Prefer OIDC or managed identity to a client secret. They use short-lived tokens, so there is no secret to store.
- The identity needs enough rights (for example the `Contributor` role) on the subscription or resource group.

## Quick Start

```bash
cp terraform.tfvars.example terraform.tfvars   # edit the values
terraform init
terraform plan
terraform apply
terraform output -json openvpnas_credentials          # show the admin credentials
```

To remove all resources, run `terraform destroy`.

## Input Variables

The key variables include:

- `subscription_id`: Azure subscription ID (`null`, uses `ARM_SUBSCRIPTION_ID`).
- `location`: The region where resources will be deployed (`eastus`).
- `deployment_type`: How to deploy Access Server: `ubuntu`, `byol`, or `tiered`. See "Deployment Types" below (`ubuntu`).
- `image_variant`: Marketplace image variant: `gen1`, `gen2`, or `arm64`. Used only for `byol` and `tiered` (`gen2`).
- `tiered_connections`: Number of connections of the tiered plan. Used only for `tiered` (`10`).
- `accept_marketplace_terms`: Let Terraform accept the Azure Marketplace terms of the image (`false`).
- `vm_size`: Virtual machine size. It must match the image. If `null`, the default for the image is used (`null`). See "Deployment Types".
- `name_prefix`: Base name for all resources. The resource type is added as a suffix, for example `openvpn-as-vm` (`openvpn-as`).
- `resource_group_name`: Resource group name. If `null`, `<name_prefix>-rg` is used (`null`).
- `create_resource_group`: Create the resource group, or use an existing one (`true`).
- `subnet_id`: ID of your existing Subnet. If `null`, a new virtual network and subnet are created (`null`).
- `generate_ssh_key`: Generate an SSH key pair with Terraform (`false`).
- `ssh_public_key`: The content of your own SSH public key (`null`).
- `existing_ssh_key_name`: Name of an SSH public key that already exists in Azure (`null`). Use `existing_ssh_key_resource_group_name` if it is in another resource group.
- `vm_admin_username`: Operating system user for SSH (`azureuser`).
- `ssh_allowed_cidrs`: CIDR blocks allowed to use SSH, for example `["203.0.113.10/32"]` (required, no default).
- `admin_ui_allowed_cidrs`: CIDR blocks allowed to reach the Web UI on port 943 (`["0.0.0.0/0"]`).
- `https_allowed_cidrs`: CIDR blocks allowed to reach TCP port 443 (`["0.0.0.0/0"]`).
- `vpn_allowed_cidrs`: CIDR blocks allowed to connect to the VPN on UDP port 1194 (`["0.0.0.0/0"]`).
- `admin_username`: The OpenVPN Access Server admin username (`openvpn`).
- `admin_password`: The OpenVPN Access Server admin password. If `null`, a random password is generated (`null`).
- `activation_key`: The OpenVPN Access Server activation key, used for `ubuntu` and `byol`. If `null` or empty, no license line is added. Not used for `tiered` (`null`).
- `as_version`: OpenVPN Access Server version to install. Used only for `ubuntu` (`3.2.4`).
- `assign_public_ip`: Create a static Standard public IP (`true`).
- `enable_lets_encrypt`: Automatically request a Let's Encrypt TLS certificate for the public IP address on boot (no domain name needed). Needs `assign_public_ip` (`true`).
- `enable_ip_forwarding`: Enable IP forwarding on the network interface for routing to private networks (`false`).
- `tags`: Extra tags for all resources (`{}`).

Set exactly one of `generate_ssh_key`, `ssh_public_key`, and `existing_ssh_key_name`. The `admin_password` needs at least 12 characters from letters, digits and `! @ # % ^ * _ + = . , : -`. The `admin_password` and `activation_key` values are sensitive.

## Deployment Types

Set `deployment_type` to choose the image.

- **`ubuntu` (default):** Canonical Ubuntu 26.04 LTS. Access Server is installed by the user data script (`as_version`).
- **`byol`:** The OpenVPN Access Server image from the Azure Marketplace, bring your own license. Access Server is already installed. Set `activation_key`, or add the key later in the Admin Web UI.
- **`tiered`:** The OpenVPN Access Server Tiered image from the Azure Marketplace, billed hourly by the number of connections. Set `tiered_connections` to one of 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 60, 70, 80, 100, 125, 150, 200, 250, 300, 350, 400, 500, or 750. No activation key is needed.

Choose the image variant with `image_variant`:

- `gen1`: x64, Generation 1 (`byol` only).
- `gen2`: x64, Generation 2 (default).
- `arm64`: ARM64.

If you do not set `vm_size`, the module picks a default size that matches the image:

- `ubuntu` and `gen2`: `Standard_D2als_v6`
- `gen1`: `Standard_D2s_v3` (the v6 sizes do not support Generation 1 images)
- `arm64`: `Standard_D2pls_v6`

If you set your own `vm_size`, it must be x64 for `gen1` and `gen2` (and `gen1` needs a size that supports Generation 1), and an ARM size for `arm64`. Not every size is available in every region.

The marketplace images use a fixed Access Server version (3.2.4). `as_version` is used only for `ubuntu`. The `tiered` images do not use a license key, so `activation_key` must not be set for `tiered`.

Marketplace images need accepted terms. You can accept them once for your subscription:

```bash
az vm image terms accept --publisher openvpn --offer openvpnas --plan openvpnas-gen2          # byol, gen2
az vm image terms accept --publisher openvpn --offer openvpn-as-tiered --plan 10-connections  # tiered, 10 connections
```

Or set `accept_marketplace_terms = true` and Terraform accepts them for you, with the module in `modules/marketplace-terms`. The acceptance is for the whole subscription.

- If the terms are already accepted, Terraform leaves them alone. You do not need to import anything.
- If Terraform accepts the terms, Terraform owns them. The output `marketplace_terms_managed` shows these plans. Terraform cancels these terms for the whole subscription when you:
  - run `terraform destroy`,
  - change `accept_marketplace_terms` from `true` to `false`,
  - change `deployment_type`, `image_variant`, or `tiered_connections` (the plan changes).

  Other deployments of the same plan then need the terms again. To keep the terms, accept them with `az vm image terms accept` and keep `accept_marketplace_terms = false`. Or, before such a change, remove the terms from the state with `terraform state rm 'module.marketplace_terms[0]'`, and Azure keeps them.
- Terraform checks the terms only once per plan and saves the result. If someone cancels the terms later in Azure, run `terraform apply -replace='module.marketplace_terms[0].terraform_data.accepted_before["<publisher>/<offer>/<plan>"]'` to check them again.

Changing `deployment_type`, `image_variant`, or `tiered_connections` after the first apply re-creates the virtual machine. The Access Server settings and users on the old VM are lost. The public IP stays the same.

Example for a tiered deployment:

```hcl
deployment_type          = "tiered"
tiered_connections       = 50
image_variant            = "gen2"
accept_marketplace_terms = true
```

## SSH Key

- **Generate:** with `generate_ssh_key = true`, Terraform creates an RSA key pair and stores the public key in the resource group. The private key is a sensitive output. Save it with `terraform output -raw ssh_private_key > key.pem`.
- **Your own key:** set `ssh_public_key` to the content of your public key, for example `~/.ssh/id_rsa.pub`.
- **Existing Azure key:** set `existing_ssh_key_name` to the name of an SSH public key in Azure. You need the matching private key to log in.

## Network Access

| Port | Protocol | Purpose | Source |
|------|----------|---------|--------|
| 22 | TCP | SSH | `ssh_allowed_cidrs` |
| 943 | TCP | Admin and Client Web UI | `admin_ui_allowed_cidrs` (default: any) |
| 443 | TCP | HTTPS and OpenVPN over TCP | `https_allowed_cidrs` (default: any) |
| 1194 | UDP | OpenVPN tunnel | `vpn_allowed_cidrs` (default: any) |

We recommend you set `admin_ui_allowed_cidrs` to trusted IP addresses if your users do not need the Web UI from the internet. If you restrict `https_allowed_cidrs`, Let's Encrypt validation may fail.

## Project Structure

```bash
├── README.md                   # Project documentation
├── image.tf                    # Image configuration (Ubuntu, BYOL, and Tiered marketplace images)
├── network.tf                  # Resource group, virtual network, and subnet
├── outputs.tf                  # Outputs from Admin credentials, Admin UI, and Client UI URLs
├── provider.tf                 # Provider info and versions
├── public_ip.tf                # Static public IP
├── security_groups.tf          # Network Security Group setup
├── ssh_key.tf                  # SSH key setup (generate, own key, or existing Azure key)
├── terraform.tfvars.example    # Example values
├── user_data.tf                # User Data (cloud-init) and admin password setup
├── variables.tf                # Input variables
├── vm.tf                       # Network interface, Marketplace terms, and virtual machine
├── templates/
│   ├── lets_encrypt.sh.tftpl           # Let's Encrypt steps, used by both scripts below
│   ├── user_data_marketplace.sh.tftpl  # User data for byol and tiered
│   └── user_data_ubuntu.sh.tftpl       # User data for ubuntu (installs Access Server)
└── modules/
    └── marketplace-terms/      # Accepts the Azure Marketplace terms (byol and tiered), with mocked tests
```

## Contact support

You can contact the support team for OpenVPN Access Server here:

https://support.openvpn.com/hc/en-us/categories/360006075631-Access-Server
