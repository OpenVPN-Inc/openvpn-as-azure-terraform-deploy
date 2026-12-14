
# OpenVPN Access Server Deployment on Azure Cloud Using Terraform

This Terraform project automates the deployment of an **OpenVPN Access Server**. The OpenVPN Access Server is installed on a generic Linux virtual machine (Ubuntu 26.04 LTS) using a custom script sent as Azure **user data** and executed via **cloud-init** during the provisioning process. You can also deploy the OpenVPN Access Server images from the Azure Marketplace (BYOL or Tiered). See "Deployment Types".

## Prerequisites

- Azure Cloud account with permissions to manage resource groups, virtual networks, and virtual machines.
- **Azure CLI** installed and logged in (`az login`), and **Terraform** 1.6 or later.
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
- `deployment_type`: `ubuntu`, `byol`, or `tiered`. See "Deployment Types" (`ubuntu`).
- `image_variant`: `gen1`, `gen2`, or `arm64`. Only for `byol` and `tiered` (`gen2`).
- `tiered_connections`: Connection limit of the Tiered plan. Only for `tiered` (`10`).
- `accept_marketplace_terms`: Let Terraform accept the Marketplace terms of the image (`false`).
- `vm_size`: Virtual machine size. If `null`, a default that fits the image is used (`null`).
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
- `activation_key`: The OpenVPN Access Server activation key.
- `as_version`: OpenVPN Access Server version to install on `ubuntu`. For `byol` and `tiered` it is the default image version (`3.2.4`).
- `marketplace_image_version`: Version of the Marketplace image, for `byol` and `tiered`. If `null`, `as_version` is used. Set it when the image version is not the same as the Access Server version. `latest` is also allowed (`null`).
- `assign_public_ip`: Create a static Standard public IP (`true`).
- `enable_lets_encrypt`: Automatically request a Let's Encrypt TLS certificate for the public IP address on boot (no domain name needed). Needs `assign_public_ip` (`true`).
- `enable_ip_forwarding`: Enable IP forwarding on the network interface for routing to private networks (`false`).
- `tags`: Extra tags for all resources (`{}`).

Set exactly one of `generate_ssh_key`, `ssh_public_key`, and `existing_ssh_key_name`. The `admin_password` needs at least 12 characters from letters, digits and `! @ # % ^ * _ + = . , : -`. The `admin_password` and `activation_key` values are sensitive.

## Deployment Types

Set `deployment_type` to choose the image:

- **ubuntu** (default): Ubuntu 26.04 LTS from Canonical. The user data script installs Access Server (`as_version`). Set `activation_key`. You can change the key later in the Admin Web UI.
- **byol**: The Access Server image from the Azure Marketplace, bring your own license. Set `activation_key`. You can change the key later in the Admin Web UI.
- **tiered**: The Access Server Tiered image from the Azure Marketplace. It is billed hourly by the number of connections (`tiered_connections`, from 5 to 750). No activation key is needed.

The Marketplace images already contain Access Server. The image version is `as_version`, unless you set `marketplace_image_version`. Use `image_variant` to pick `gen1` (`byol` only), `gen2`, or `arm64`.

If you leave `vm_size` empty, the default is `Standard_D2als_v6`. For `gen1` it is `Standard_D2s_v3` (the v6 sizes do not support Generation 1), and for `arm64` it is `Standard_D2pls_v6`. If you set your own size, it must fit the image variant.

The Marketplace images need accepted terms. Accept them once for your subscription:

```bash
az vm image terms accept --publisher openvpn --offer openvpnas --plan openvpnas-gen2          # byol, gen2
az vm image terms accept --publisher openvpn --offer openvpn-as-tiered --plan 10-connections  # tiered, 10 connections
```

You can also set `accept_marketplace_terms = true`. Be careful: the terms are for the whole subscription, and Terraform cancels the terms it accepted when you run `terraform destroy` or change `deployment_type`, `image_variant`, or `tiered_connections`. Other deployments of the same plan then need the terms again. To avoid this, accept the terms with `az` and keep `accept_marketplace_terms = false`.

`terraform plan` warns you if the image is not published in your region.

## Changing a Running Server

Azure can change some inputs only by replacing the VM, and a new VM loses the settings, users, and certificates of the old one. So Terraform does not replace a running VM. `terraform plan` shows the warning `running_server_drift` instead. This applies to:

- the image inputs: `deployment_type`, `image_variant`, `tiered_connections`, `as_version`, `marketplace_image_version`
- the SSH inputs: `ssh_public_key`, `generate_ssh_key`, `existing_ssh_key_name`, `vm_admin_username`
- the first boot inputs: `admin_username`, `admin_password`, `activation_key`, `enable_lets_encrypt`. Access Server reads these only at the first boot, so change them in the Admin Web UI.

To replace the VM on purpose, back up the Access Server configuration first, then run:

```bash
terraform apply -replace='azurerm_linux_virtual_machine.access_server'
```

The public IP stays the same.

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
├── image.tf                    # Base image configuration
├── marketplace_terms.tf        # Accepts the Marketplace terms (optional)
├── network.tf                  # Resource group, virtual network, and subnet
├── outputs.tf                  # Outputs from Admin credentials, Admin UI, and Client UI URLs
├── provider.tf                 # Provider info and versions
├── public_ip.tf                # Static public IP
├── security_groups.tf          # Network Security Group setup
├── ssh_key.tf                  # SSH key setup (generate, own key, or existing Azure key)
├── terraform.tfvars.example    # Example values
├── user_data.tf                # User Data (cloud-init) and admin password setup
├── variables.tf                # Input variables
├── vm.tf                       # Network interface and virtual machine
└── templates/                  # User data scripts
```

## Contact support

You can contact the support team for OpenVPN Access Server here:

https://support.openvpn.com/hc/en-us/categories/360006075631-Access-Server
