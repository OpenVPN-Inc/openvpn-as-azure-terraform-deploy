locals {
  # Marketplace image version. Equal to as_version unless marketplace_image_version is set
  marketplace_version = coalesce(var.marketplace_image_version, var.as_version)

  default_vm_sizes = {
    gen1  = "Standard_D2s_v3" # v6 sizes support only Generation 2 images
    gen2  = "Standard_D2als_v6"
    arm64 = "Standard_D2pls_v6"
  }
  vm_size = coalesce(var.vm_size, local.default_vm_sizes[var.deployment_type == "ubuntu" ? "gen2" : var.image_variant])

  byol_skus  = { gen1 = "openvpnas", gen2 = "openvpnas-gen2", arm64 = "openvpnas-arm64" }
  tiered_sku = "${var.tiered_connections}-connections${var.image_variant == "arm64" ? "-arm64" : ""}"

  images = {
    # Plain Ubuntu, no plan. Access Server is installed by the user data script
    ubuntu = {
      publisher = "Canonical"
      offer     = "ubuntu-26_04-lts"
      sku       = "server"
      version   = "latest"
      plan      = null
    }

    byol = {
      publisher = "openvpn"
      offer     = "openvpnas"
      sku       = local.byol_skus[var.image_variant]
      version   = local.marketplace_version
      plan = {
        name      = local.byol_skus[var.image_variant]
        product   = "openvpnas"
        publisher = "openvpn"
      }
    }

    tiered = {
      publisher = "openvpn"
      offer     = "openvpn-as-tiered"
      sku       = local.tiered_sku
      version   = local.marketplace_version
      plan = {
        name      = local.tiered_sku
        product   = "openvpn-as-tiered"
        publisher = "openvpn"
      }
    }
  }

  image = local.images[var.deployment_type]
}

# Only a warning on purpose: a running VM keeps working after Azure removes an old image version,
# so plan and destroy must not fail. VM size availability cannot be checked here
check "image_available" {
  data "azurerm_platform_image" "access_server" {
    location  = var.location
    publisher = local.image.publisher
    offer     = local.image.offer
    sku       = local.image.sku
    version   = local.image.version == "latest" ? null : local.image.version
  }

  assert {
    condition     = data.azurerm_platform_image.access_server.id != ""
    error_message = "The image ${local.image.publisher}/${local.image.offer}/${local.image.sku}/${local.image.version} is not published in ${var.location}. Creating a new VM will fail. A running VM is not affected."
  }
}
