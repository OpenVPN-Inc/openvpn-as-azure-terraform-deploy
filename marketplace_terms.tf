# Accepts the Azure Marketplace terms of the image plan. The acceptance is for the whole subscription.
#
# Terms that were already accepted when we first saw the plan are never managed here, so destroy cannot
# cancel them. Terms that this stack accepts are managed here, and destroy cancels them.

locals {
  accept_terms = var.accept_marketplace_terms && local.image.plan != null

  # Key: "publisher/product/plan". Empty when there is nothing to accept
  terms_plans = local.accept_terms ? {
    "${local.image.plan.publisher}/${local.image.plan.product}/${local.image.plan.name}" = local.image.plan
  } : {}
}

data "azurerm_marketplace_agreement" "access_server" {
  for_each = local.terms_plans

  publisher = each.value.publisher
  offer     = each.value.product
  plan      = each.value.name
}

# Remembers if the terms were already accepted when we first saw the plan. It is never updated.
# Without it, the agreement we create would read as accepted on the next plan, drop out of
# for_each and be destroyed, which cancels the terms
resource "terraform_data" "accepted_before" {
  for_each = local.terms_plans

  input = data.azurerm_marketplace_agreement.access_server[each.key].accepted

  lifecycle {
    ignore_changes = [input]
  }
}

resource "azurerm_marketplace_agreement" "access_server" {
  for_each = { for k, p in local.terms_plans : k => p if !terraform_data.accepted_before[k].input }

  publisher = each.value.publisher
  offer     = each.value.product
  plan      = each.value.name
}
