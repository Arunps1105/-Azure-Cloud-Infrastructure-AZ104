terraform {
  required_version = ">= 1.5.0"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

variable "subscription_id" { type = string }
variable "prefix" {
  type    = string
  default = "ipsrlab"
  validation {
    condition     = can(regex("^[a-z][a-z0-9]{3,11}$", var.prefix))
    error_message = "Choose 4 to 12 lowercase letters or digits starting with a letter."
  }
}
variable "storage_name" {
  type = string
  validation {
    condition     = can(regex("^[a-z0-9]{3,24}$", var.storage_name))
    error_message = "Choose a globally unique storage account name."
  }
}
variable "location" {
  type    = string
  default = "centralindia"
}
variable "ssh_public_key" { type = string }
variable "notification_email" {
  type      = string
  sensitive = true
}
locals {
  tags = { Project = "IPSR-AZ104", Owner = "IT-Team", Environment = "Lab", CostCenter = "IT-Lab" }
  subnets = {
    snet-web           = "10.0.1.0/24"
    snet-data          = "10.0.2.0/24"
    snet-management    = "10.0.3.0/24"
    AzureBastionSubnet = "10.0.4.0/26"
  }
}
resource "azurerm_resource_group" "rg" {
  for_each = toset(["prod", "network", "dev", "monitoring"])
  name     = "rg-${var.prefix}-${each.key}"
  location = var.location
  tags     = merge(local.tags, { Environment = lookup({ prod = "Production", dev = "Development" }, each.key, "Shared") })
}
resource "azurerm_virtual_network" "main" {
  name                = "vnet-${var.prefix}"
  resource_group_name = azurerm_resource_group.rg["network"].name
  location            = var.location
  address_space       = ["10.0.0.0/16"]
  tags                = local.tags
}
resource "azurerm_subnet" "net" {
  for_each                          = local.subnets
  name                              = each.key
  virtual_network_name              = azurerm_virtual_network.main.name
  resource_group_name               = azurerm_resource_group.rg["network"].name
  address_prefixes                  = [each.value]
  private_endpoint_network_policies = each.key == "snet-data" ? "Enabled" : "Disabled"
}
resource "azurerm_network_security_group" "nsg" {
  for_each            = toset(["snet-web", "snet-data", "snet-management"])
  name                = "nsg-${var.prefix}-${each.key}"
  resource_group_name = azurerm_resource_group.rg["network"].name
  location            = var.location
  tags                = local.tags
}
resource "azurerm_network_security_rule" "inbound" {
  for_each = {
    HTTP        = ["snet-web", "100", "Allow", "*", "80"]
    FileWeb     = ["snet-data", "100", "Allow", "10.0.1.0/24", "445"]
    FileMgmt    = ["snet-data", "110", "Allow", "10.0.3.0/24", "445"]
    BlockOther  = ["snet-data", "200", "Deny", "*", "*"]
    MgmtSSH     = ["snet-management", "100", "Allow", "10.0.4.0/26", "22"]
    MgmtDeny    = ["snet-management", "200", "Deny", "*", "*"]
  }
  name                        = each.key
  priority                    = tonumber(each.value[1])
  direction                   = "Inbound"
  access                      = each.value[2]
  protocol                    = each.value[4] == "*" ? "*" : "Tcp"
  source_port_range           = "*"
  destination_port_range      = each.value[4]
  source_address_prefix       = each.value[3]
  destination_address_prefix  = "*"
  resource_group_name         = azurerm_resource_group.rg["network"].name
  network_security_group_name = azurerm_network_security_group.nsg[each.value[0]].name
}
resource "azurerm_subnet_network_security_group_association" "link" {
  for_each                  = azurerm_network_security_group.nsg
  subnet_id                 = azurerm_subnet.net[each.key].id
  network_security_group_id = each.value.id
  depends_on                = [azurerm_network_security_rule.inbound]
}
resource "azurerm_storage_account" "data" {
  name                            = var.storage_name
  resource_group_name             = azurerm_resource_group.rg["prod"].name
  location                        = var.location
  account_tier                    = "Standard"
  account_replication_type        = "GRS"
  shared_access_key_enabled       = false
  public_network_access_enabled   = false
  allow_nested_items_to_be_public = false
  min_tls_version                 = "TLS1_2"
  tags                            = local.tags
  blob_properties {
    versioning_enabled = true
    delete_retention_policy { days = 7 }
    container_delete_retention_policy { days = 7 }
  }
}
resource "azurerm_private_dns_zone" "files" {
  name                = "privatelink.file.core.windows.net"
  resource_group_name = azurerm_resource_group.rg["network"].name
  tags                = local.tags
}
resource "azurerm_private_dns_zone_virtual_network_link" "files" {
  name                  = "files-link"
  resource_group_name   = azurerm_resource_group.rg["network"].name
  private_dns_zone_name = azurerm_private_dns_zone.files.name
  virtual_network_id    = azurerm_virtual_network.main.id
}
resource "azurerm_private_endpoint" "files" {
  name                = "pe-${var.prefix}-files"
  resource_group_name = azurerm_resource_group.rg["network"].name
  location            = var.location
  subnet_id           = azurerm_subnet.net["snet-data"].id
  tags                = local.tags
  private_service_connection {
    name                           = "files"
    private_connection_resource_id = azurerm_storage_account.data.id
    subresource_names              = ["file"]
    is_manual_connection           = false
  }
  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [azurerm_private_dns_zone.files.id]
  }
}
