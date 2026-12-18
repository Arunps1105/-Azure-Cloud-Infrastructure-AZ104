resource "azurerm_public_ip" "web" {
  name                = "pip-${var.prefix}-web"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg["prod"].name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}
resource "azurerm_lb" "web" {
  name                = "lb-${var.prefix}-web"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg["prod"].name
  sku                 = "Standard"
  tags                = local.tags
  frontend_ip_configuration {
    name                 = "public"
    public_ip_address_id = azurerm_public_ip.web.id
  }
}
resource "azurerm_lb_backend_address_pool" "web" {
  name            = "bepool"
  loadbalancer_id = azurerm_lb.web.id
}
resource "azurerm_lb_probe" "web" {
  name            = "tcp80"
  loadbalancer_id = azurerm_lb.web.id
  protocol        = "Tcp"
  port            = 80
}
resource "azurerm_lb_rule" "http" {
  name                           = "HTTP"
  loadbalancer_id                = azurerm_lb.web.id
  protocol                       = "Tcp"
  frontend_port                  = 80
  backend_port                   = 80
  frontend_ip_configuration_name = "public"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.web.id]
  probe_id                       = azurerm_lb_probe.web.id
  disable_outbound_snat          = true
}
resource "azurerm_lb_outbound_rule" "egress" {
  name                    = "web-egress"
  loadbalancer_id         = azurerm_lb.web.id
  backend_address_pool_id = azurerm_lb_backend_address_pool.web.id
  protocol                = "All"
  frontend_ip_configuration { name = "public" }
  depends_on = [azurerm_lb_rule.http]
}
resource "azurerm_orchestrated_virtual_machine_scale_set" "web" {
  name                        = "vmss-${var.prefix}-web"
  resource_group_name         = azurerm_resource_group.rg["prod"].name
  location                    = var.location
  platform_fault_domain_count = 1
  sku_name                    = "Standard_B2ts_v2"
  instances                   = 1
  tags                        = local.tags
  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }
  os_profile {
    custom_data                 = base64encode("#cloud-config\npackages:\n  - nginx\nruncmd:\n  - [systemctl, enable, --now, nginx]\n")
    linux_configuration {
      computer_name_prefix            = "ipsrweb"
      admin_username                  = "azureuser"
      disable_password_authentication = true
      admin_ssh_key {
        username   = "azureuser"
        public_key = var.ssh_public_key
      }
    }
  }
  network_interface {
    name    = "web-nic"
    primary = true
    ip_configuration {
      name                                   = "web-ip"
      primary                                = true
      subnet_id                              = azurerm_subnet.net["snet-web"].id
      load_balancer_backend_address_pool_ids = [azurerm_lb_backend_address_pool.web.id]
    }
  }
  lifecycle { ignore_changes = [instances] }
  depends_on = [azurerm_lb_outbound_rule.egress, azurerm_subnet_network_security_group_association.link]
}
output "web_address" { value = azurerm_public_ip.web.ip_address }
