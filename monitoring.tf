resource "azurerm_monitor_autoscale_setting" "web" {
  name                = "autoscale-${var.prefix}"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg["prod"].name
  target_resource_id  = azurerm_orchestrated_virtual_machine_scale_set.web.id
  enabled             = true
  tags                = local.tags
  profile {
    name = "CPU"
    capacity {
      default = 1
      minimum = 1
      maximum = 2
    }
    dynamic "rule" {
      for_each = { Increase = 70, Decrease = 30 }
      content {
        metric_trigger {
          metric_name        = "Percentage CPU"
          metric_resource_id = azurerm_orchestrated_virtual_machine_scale_set.web.id
          time_grain         = "PT1M"
          statistic          = "Average"
          time_window        = "PT5M"
          time_aggregation   = "Average"
          operator           = rule.key == "Increase" ? "GreaterThan" : "LessThan"
          threshold          = rule.value
        }
        scale_action {
          direction = rule.key
          type      = "ChangeCount"
          value     = "1"
          cooldown  = "PT5M"
        }
      }
    }
  }
}
resource "azurerm_log_analytics_workspace" "logs" {
  name                = "law-${var.prefix}-monitoring"
  resource_group_name = azurerm_resource_group.rg["monitoring"].name
  location            = var.location
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = local.tags
}
resource "azurerm_monitor_action_group" "admins" {
  name                = "ag-${var.prefix}-admins"
  resource_group_name = azurerm_resource_group.rg["monitoring"].name
  short_name          = "LabAlerts"
  tags                = local.tags
  email_receiver {
    name          = "Admin"
    email_address = var.notification_email
  }
}
resource "azurerm_monitor_metric_alert" "health" {
  for_each = {
    cpu = {
      id = azurerm_orchestrated_virtual_machine_scale_set.web.id
      ns = "Microsoft.Compute/virtualMachineScaleSets"
      metric = "Percentage CPU", op = "GreaterThan", limit = 70, severity = 2
    }
    probe = {
      id = azurerm_lb.web.id
      ns = "Microsoft.Network/loadBalancers"
      metric = "DipAvailability", op = "LessThanOrEqual", limit = 0, severity = 1
    }
  }
  name                = "alert-${var.prefix}-${each.key}"
  resource_group_name = azurerm_resource_group.rg["monitoring"].name
  scopes              = [each.value.id]
  severity            = each.value.severity
  frequency           = "PT1M"
  window_size         = "PT5M"
  tags                = local.tags
  criteria {
    metric_namespace = each.value.ns
    metric_name      = each.value.metric
    aggregation      = "Average"
    operator         = each.value.op
    threshold        = each.value.limit
  }
  action { action_group_id = azurerm_monitor_action_group.admins.id }
}
