# Azure Cloud Infrastructure | AZ-104

I deployed an Ubuntu web tier in Central India using the Azure portal and CLI. I tested whether the service could scale under CPU load, serve requests after scale-in and deliver an email alert.

## Architecture

```mermaid
flowchart TD
  Client[Web client] -->|HTTP| LB[Standard Load Balancer]
  LB -->|TCP 80| Web[Ubuntu scale set with Nginx]
  Web -->|CPU metrics| Monitor[Azure Monitor]
  Monitor -->|Scale between 1 and 2| Web
  Monitor -->|Metric alert| Group[Email action group]
  Web -->|Name lookup| DNS[Private DNS]
  DNS -->|Private address| PE[Private endpoint]
  Web -->|TCP 445| PE
  PE --> Files[Azure Files]
```

## Observed results

| Test | Result |
|---|---|
| CPU load | A one-minute sample reached 99.64%. The scale-out rule used a five-minute average above 70%. |
| Autoscale | Running instance count changed from one to two, then returned to one after load dropped. |
| Availability | Nginx returned HTTP 200 through the load balancer after scale-in. |
| Private connectivity | The Files hostname resolved privately and the TCP 445 connection succeeded. File authentication was outside this test. |
| Monitoring | Syslog reached Log Analytics and an email arrived for a temporary metric alert. |
| Backup | The first VM backup completed with a file-system-consistent recovery point. |

## Troubleshooting

A regional capacity shortage prevented the first scale-out. The replacement size was blocked by Azure Policy. I updated the allowed sizes, verified the active VM and removed a stale scale set reference before retesting.

## Reusable Terraform lab

This is a separate lab design reconstructed after the deployment. The Azure evidence came from the original CLI and portal deployment. The Terraform files have not been validated with Terraform or applied. Use an empty sandbox subscription with sufficient permissions, registered providers, allowed SKUs and quota. Applying a plan can incur costs.

- main.tf defines four groups, the VNet and subnets, NSGs, GRS storage and the Files private endpoint and DNS.
- web.tf sets up a Standard load balancer, outbound connectivity and a Flexible Ubuntu VMSS with Nginx cloud-init.
- monitoring.tf adds CPU autoscale, an action group, two metric alerts and a Log Analytics workspace.
- Differences include one B2ts_v2 SKU, five-minute cooldown, subnet-level web NSG, stricter data rules, no per-VM public IP and no SSH NAT rule. The HTTP listener is for lab testing only.
- Separate work includes identity and policy, budgets, Bastion, share and container provisioning, lifecycle, agent and DCR rollout, diagnostic settings, SSH alert, dashboard and backup. This lab does not import or reproduce the full live environment.

## Plan in a sandbox

Use Terraform 1.5+ and Azure CLI. Copy the example and supply a globally unique storage name, the sandbox subscription ID, an RSA public key and a notification address you control. Keep state, plans and real variable files private.

```bash
az login
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars before continuing
terraform fmt
terraform init
terraform validate
terraform plan -out=lab.tfplan
```

Review changes and prices before applying any plan. Verify the deployed HTTP endpoint with curl, compare instance counts with CPU and inspect the private DNS link. Remove sandbox resources after the exercise using only the corresponding sandbox state. Never run destruction against the original deployment.
