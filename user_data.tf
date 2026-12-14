resource "random_password" "admin" {
  count   = var.admin_password == null ? 1 : 0
  length  = 16
  special = false
}

locals {
  admin_password = var.admin_password != null ? var.admin_password : random_password.admin[0].result

  # The public IP is created before the VM, so its address is known here
  public_ip = var.assign_public_ip ? azurerm_public_ip.access_server[0].ip_address : ""

  lets_encrypt = var.enable_lets_encrypt ? templatefile("${path.module}/templates/lets_encrypt.sh.tftpl", {
    public_ip = local.public_ip
  }) : ""

  wait_for_network = templatefile("${path.module}/templates/wait_for_network.sh.tftpl", {
    public_ip = local.public_ip
  })

  default_license = "ewogICJub25jZSI6ICI2OEUzQUE3NjY0RTI1M0Y4RTdBNzU1ODI3MDZFMDg0NDlBRjUxQTVBQTE4QjY4QTUyQjg1RDdGOEExQzE3NUJFIiwKICAic3Via2V5IjogIkRPTk9UUkVNT1ZFcE9UZEdNRmRLR09pX0FaVVJFWkVST0NPTk5ub2pIXzVhODAxMjA4ZDU0MTRjYzkyYzNkZThjZGU1OWE0MThjYmQ0MGVhZmQiLAogICJpYXQiOiAxNzkyMDY3OTk3Cn0="

  # Tiered images are billed hourly and take no license
  license = var.deployment_type == "tiered" ? "" : (
    var.activation_key != null && var.activation_key != "" ? var.activation_key : local.default_license
  )

  user_data = templatefile(
    "${path.module}/templates/${var.deployment_type == "ubuntu" ? "user_data_ubuntu" : "user_data_marketplace"}.sh.tftpl",
    {
      as_version       = var.as_version
      wait_for_network = local.wait_for_network
      lets_encrypt     = local.lets_encrypt
      license          = local.license
      admin_username   = var.admin_username
      admin_password   = local.admin_password
    }
  )
}
