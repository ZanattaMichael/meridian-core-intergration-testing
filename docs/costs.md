# Costs

The target is **under US$5 a month** across the three clouds. Free-tier allowances change; check
each cloud's page before relying on them.

## What is free

| Cloud | The suite uses | Free allowance | Source |
|---|---|---|---|
| AWS | VPC, subnet, security group, route table | always free | [AWS Free Tier](https://aws.amazon.com/free/) |
| AWS | S3 bucket, empty | free | |
| AWS | `t3.micro` VM, 8 GB gp3 root | free-tier eligible; accounts opened since July 2025 get credits (up to $200 for 6 months) instead of 12 months free | [Free Tier FAQ](https://aws.amazon.com/free/faqs/), [EC2 free tier](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-free-tier-usage.html) |
| Azure | virtual network, subnet, NSG | always free | [Azure free services](https://azure.microsoft.com/pricing/free-services) |
| Azure | storage account (LRS), empty | 5 GB LRS free for 12 months; pennies after | |
| Azure | `Standard_B1s` VM + P6 managed disk | 750 hours a month for 12 months | [Azure free VMs](https://azure.microsoft.com/free/virtual-machines/) |
| Google Cloud | VPC network, subnet, firewall rules | free | [Free features](https://cloud.google.com/free/docs/free-cloud-features) |
| Google Cloud | Cloud Storage bucket, empty | 5 GB-months in US regions, always free | |
| Google Cloud | `e2-micro` VM | one a month, always free, in `us-west1`, `us-central1` or `us-east1` only | [Compute free tier](https://cloud.google.com/free/docs/compute-getting-started) |
| AWS | EC2 Instance Connect Endpoint (SSH to a private VM) | free | [EIC Endpoint](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/connect-with-ec2-instance-connect-endpoint.html) |
| Google Cloud | IAP TCP forwarding (SSH to a private VM) | free | [IAP TCP forwarding](https://cloud.google.com/iap/docs/using-tcp-forwarding) |
| Azure | Functions (consumption), Logic Apps (consumption), Event Grid (Basic), Container Apps | monthly grants: 1M executions, 4,000 actions, 100,000 operations, 180,000 vCPU-seconds | [Azure free services](https://azure.microsoft.com/pricing/free-services) |
| Azure | Log Analytics, Application Insights | first 5 GB a month; each workspace capped at 0.1 GB a day | |
| Azure | Key Vault, Service Bus (Basic) | per operation: a run makes a few dozen, well under a cent | |
| AWS | Lambda, DynamoDB (on demand), SQS, SNS, SSM Standard parameters, CloudWatch Logs | always free allowances | [AWS Free Tier](https://aws.amazon.com/free/) |
| Google Cloud | Cloud Functions, Cloud Run, Pub/Sub, Secret Manager (6 versions), BigQuery (10 GB), Artifact Registry (0.5 GB), Cloud Build (2,500 minutes a month) | always free allowances | [Free features](https://cloud.google.com/free/docs/free-cloud-features) |
| GitHub | Actions minutes, including the Windows runner for DSC and QEMU for cloud-init | free for a public repository | |

## What can cost

| Item | Why | Held down by |
|---|---|---|
| Public IPv4 on AWS ($0.005/hour each) | any public address | none are made; the role is denied them |
| NAT gateways ($0.045/hour + data) | private egress | none are made; denied on AWS |
| A VM left up | a failed destroy | lab sweep, the run's tag sweep, `sweep.yml` every 6 hours, expiry 90 minutes |
| Larger VMs | a document change | AWS role allows only `t3.micro`/`t2.micro`; sizes are pinned in the documents |
| Google Cloud boot disk | `pd-balanced` for the VM's lifetime only | minutes per week |
| Cloud Asset API calls | the Google Cloud tag sweep | free quota |
| Azure Standard public IP (about $0.004/hour) | SSH to the Azure compute VM (owner's choice over Bastion Standard at about $0.29/hour) | made and destroyed per run: well under a cent a week |
| AWS `t3.micro` Windows (about $0.021/hour once credits or free hours run out) + 30 GB gp3 | DSC on a Windows VM, weekly | free-tier eligible; up for about 20 to 30 minutes a run (Windows boots slowly on 1 GB), so about $0.01 a week after the free tier |
| A Windows VM on Google Cloud (licence $0.046/vCPU-hour) | not used | AWS is free-tier eligible |
| AWS Fargate task (0.5 vCPU, 1 GB) + its public IPv4 | the services tier's probe containers pull from the internet | up for about 5 minutes a run: under a cent |
| EKS control plane ($0.10/hour) + one `t3.small` node | the clusters tier, on demand only | about 20 to 30 minutes a run (EKS takes 10 to 15 to create): about $0.10 a run |
| GKE zonal cluster (control plane covered by the $74.40 monthly free-tier credit) + one `e2-small` node | the clusters tier, on demand only | about 15 minutes a run: about a cent |
| Artifact Registry storage over 0.5 GB | the probe and PostgreSQL images, cached per run | about 100 MB, deleted with the repository |

A compute run keeps each VM up for about 5 to 10 minutes. Five VM cells weekly is under 4 VM-hours
a month: inside every free allowance, and cents after it.

## Guards

| Guard | Where |
|---|---|
| Budget with alerts at 50%, 80%, 100% forecast | AWS (`cloud/aws/bootstrap.yaml`), Google Cloud (console, see [cloud setup](cloud-setup.md#google-cloud)) |
| Budget with alerts at 50% actual, 100% forecast; at 100% actual, deny new resources and empty the group | Azure (`cloud/azure/guardrails.sh`, see [spending guardrails](cloud-setup.md#spending-guardrails)) |
| Only the suite's resource types and cheap SKUs | Azure policy on the group (`cloud/azure/guardrails.sh`) |
| One region; free-tier instance types; no Elastic IPs or NAT; roles only inside a boundary | AWS role policy |
| One resource group | Azure: Contributor on `meridian-e2e` only |
| One project, listed APIs, listed roles | Google Cloud |
| Cells one at a time | each lab's `concurrency: 1`, except Azure services (`3`: run one after another, its cells outlast the job's Azure sign-in) |
| Compute weekly, not nightly | `e2e.yml` schedule |
| Approvals | add required reviewers to the `cloud-e2e` environment to approve each run |
