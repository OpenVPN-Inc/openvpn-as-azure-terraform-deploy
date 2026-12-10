resource "azurerm_network_interface" "access_server" {
  name                  = "${var.name_prefix}-nic"
  location              = var.location
  resource_group_name   = local.resource_group_name
  ip_forwarding_enabled = var.enable_ip_forwarding
  tags                  = local.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = local.subnet_id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = var.assign_public_ip ? azurerm_public_ip.access_server[0].id : null
  }
}

resource "azurerm_linux_virtual_machine" "access_server" {
  name                            = "${var.name_prefix}-vm"
  location                        = var.location
  resource_group_name             = local.resource_group_name
  size                            = local.vm_size
  admin_username                  = var.vm_admin_username
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.access_server.id]
  user_data                       = base64encode(local.user_data)
  tags                            = local.tags

  admin_ssh_key {
    username   = var.vm_admin_username
    public_key = local.ssh_public_key
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = var.os_disk_type
  }

  source_image_reference {
    publisher = local.image.publisher
    offer     = local.image.offer
    sku       = local.image.sku
    version   = local.image.version
  }

  dynamic "plan" {
    for_each = local.image.plan == null ? [] : [local.image.plan]
    content {
      name      = plan.value.name
      product   = plan.value.product
      publisher = plan.value.publisher
    }
  }

  # Managed boot diagnostics (no storage account needed)
  boot_diagnostics {}

  # The NSG must be attached before the first boot, or Let's Encrypt cannot be reached
  depends_on = [
    azurerm_network_interface_security_group_association.access_server,
    azurerm_marketplace_agreement.access_server,
  ]

  lifecycle {
    # Azure can change these only by replacing the VM, and a new VM loses all Access Server settings,
    # users and certificates. user_data is read at first boot only, so a change would do nothing anyway.
    # The check below warns instead. To roll out a change on purpose:
    #   terraform apply -replace='azurerm_linux_virtual_machine.access_server'
    ignore_changes = [
      source_image_reference,
      plan,
      admin_ssh_key,
      admin_username,
      user_data,
    ]

    precondition {
      condition     = !(var.deployment_type == "tiered" && (var.activation_key != null && var.activation_key != ""))
      error_message = "The tiered images are billed hourly and do not use an activation key. Remove activation_key."
    }

    precondition {
      condition     = !(var.deployment_type == "tiered" && var.image_variant == "gen1")
      error_message = "The tiered images are available only for image_variant gen2 or arm64."
    }

    precondition {
      condition     = !var.enable_lets_encrypt || var.assign_public_ip
      error_message = "enable_lets_encrypt requires assign_public_ip = true."
    }

    precondition {
      condition     = length([for v in [var.generate_ssh_key ? true : null, var.ssh_public_key, var.existing_ssh_key_name] : v if v != null]) == 1
      error_message = "Set exactly one of generate_ssh_key = true, ssh_public_key, or existing_ssh_key_name."
    }
  }
}

locals {
  # Inputs that only take effect when the VM is created. Only input values are used, so they are
  # known at plan time. Secrets are stored as hashes
  first_boot_settings = {
    deployment_type   = var.deployment_type
    image             = "${local.image.publisher}/${local.image.offer}/${local.image.sku}/${local.image.version}"
    as_version        = var.deployment_type == "ubuntu" ? var.as_version : ""
    vm_admin_username = var.vm_admin_username
    ssh_key = (
      var.generate_ssh_key ? "generated" :
      var.ssh_public_key != null ? sha256(trimspace(var.ssh_public_key)) :
      "existing:${coalesce(var.existing_ssh_key_resource_group_name, "-")}/${coalesce(var.existing_ssh_key_name, "-")}"
    )
    admin_username      = var.admin_username
    admin_password      = var.admin_password == null ? "generated" : sha256(var.admin_password)
    activation_key      = local.license == "" ? "none" : sha256(local.license)
    enable_lets_encrypt = tostring(var.enable_lets_encrypt)
  }
}

# Remembers what the VM was created with. It changes only when the VM is replaced,
# so it always matches the running server
resource "terraform_data" "deployed" {
  input = local.first_boot_settings

  triggers_replace = [azurerm_linux_virtual_machine.access_server.id]

  lifecycle {
    ignore_changes = [input]
  }
}

check "running_server_drift" {
  assert {
    condition = nonsensitive(alltrue([
      for k, v in local.first_boot_settings : try(terraform_data.deployed.input[k], v) == v
    ]))
    error_message = <<-EOT
      These inputs changed after the Access Server VM was created and are NOT applied to the running server: ${join(", ", nonsensitive([for k, v in local.first_boot_settings : k if try(terraform_data.deployed.input[k], v) != v]))}.
      deployment_type, image, as_version, vm_admin_username and ssh_key can be changed only by creating a new VM. The new VM gets a new Access Server: the settings, users and certificates of the old one are lost (the public IP stays). Back up the configuration first, then run:
        terraform apply -replace='azurerm_linux_virtual_machine.access_server'
      admin_username, admin_password, activation_key and enable_lets_encrypt are read at first boot only. Change them in the Admin Web UI instead, or change the input back to remove this warning.%{if var.accept_marketplace_terms}
      accept_marketplace_terms is true: a change of the image is applied to the Marketplace terms at once. Terraform accepts the terms of the new image and cancels the old terms it owns, although this VM still uses the old image. To keep the old terms, run terraform state rm 'terraform_data.accepted_before' 'azurerm_marketplace_agreement.access_server' before you apply.%{endif}
    EOT
  }
}
