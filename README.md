# Project 03: AWS Terraform and GitHub Actions

This repository deploys a small Nginx web server in `ap-south-1`. Terraform uses reusable network and compute modules, an S3 remote state backend with native S3 lock files, and a GitHub Actions plan/approval/apply pipeline. No AWS credentials are stored in this repository.


## Architecture

The following diagram illustrates the end-to-end infrastructure deployment and CI/CD workflow.

```mermaid
flowchart TB
    DEV["Developer"] --> REPO["GitHub Repository"]

    subgraph CI["GitHub Actions CI/CD"]
        PLAN["Format / Init / Validate / Plan"]
        ARTIFACT["Upload Plan Artifact"]
        APPROVAL["Production Approval"]
        APPLY["Terraform Apply"]
        OUTPUT["Outputs and Validation"]

        PLAN --> ARTIFACT --> APPROVAL --> APPLY --> OUTPUT
    end

    REPO --> PLAN

    subgraph AWS["AWS Cloud - ap-south-1"]
        STATE[("S3 Remote State Bucket")]
        subgraph VPC["VPC - 10.0.0.0/16"]
            IGW["Internet Gateway"]
            RT["Public Route Table"]
            SG["Security Group - HTTP 80"]
            EC2["EC2 - t3.micro"]
            NGINX["Nginx Web Server"]
            SUBNET2["Second Public Subnet"]

            RT --> IGW
            RT --> SG
            SG --> EC2
            EC2 --> NGINX
        end

        EIP["Elastic IP - 3.7.142.242"]
        APP[("S3 Application Bucket")]
        IAM["EC2 IAM Role / Instance Profile"]

        EIP --> EC2
        IAM -.-> EC2
        IAM -.-> APP
    end

    APPLY --> STATE
    OUTPUT --> WEBSITE["Live Website"]
    USER["Internet User"] --> EIP
    NGINX --> WEBSITE
```


## Repository layout

```text
.
├── .github/workflows/terraform.yml  # CI plan and gated deployment
├── terraform/
│   ├── main.tf                      # Root resources and module wiring
│   ├── outputs.tf                   # Values shown after deployment
│   ├── variables.tf                 # User configurable inputs
│   ├── versions.tf                  # Terraform/provider/backend settings
│   └── modules/
│       ├── network/                 # VPC, subnets, routes, security group
│       └── compute/                 # IAM role/profile, EC2, Elastic IP
└── .gitignore
```

## What the infrastructure does

The network module creates a VPC, two public subnets in separate available Availability Zones, an Internet Gateway, a default route and subnet associations. The web security group permits HTTP from the internet. SSH is disabled by default; set `allowed_ssh_cidr` to a trusted single IP CIDR only if SSH is needed.

The compute module chooses the current Amazon Linux 2023 x86_64 AMI through the public SSM parameter, launches a `t3.micro` by default, installs and starts Nginx using user data, and associates an Elastic IP. IMDSv2 is required and the encrypted 8 GiB gp3 root disk is deleted with the instance. Its instance profile has only read access to the application bucket; no SSH key is created.

The root module also creates a private S3 application bucket with versioning, AES-256 server-side encryption, and all public access blocks enabled. The bucket name must be globally unique. `force_destroy = false` means cleanup will stop if this bucket still contains objects or historical versions.

## How modules communicate

The root module passes the network module's first subnet ID and security group ID into the compute module. Terraform references create dependency edges automatically. The network module returns the VPC, subnet, and security group IDs. The compute module returns the instance ID, Elastic IP, and IAM role name. The root outputs expose these values, the bucket name, and website URL. The root module owns the S3 bucket and passes its ARN to compute to scope the instance role's access.

## Remote state and locking

Terraform state records resource IDs and dependencies and can contain sensitive infrastructure metadata. It is not committed to Git. The S3 backend is configured at `terraform init` time with a pre-created bucket, a stable state key, and region. `use_lockfile = true` uses native S3 lock files to prevent concurrent state writes. Keep versioning and encryption enabled on the backend bucket and restrict its IAM access. The backend bucket is separate from the application bucket managed by this stack; it must exist before Terraform can initialize.

## AWS prerequisites

1. Create a dedicated backend S3 bucket in `ap-south-1` before init. Enable bucket versioning, default encryption and public access blocking. Do not use the application bucket as the state backend.
2. Create an IAM OIDC provider for `token.actions.githubusercontent.com` in the AWS account.
3. Create a GitHub Actions IAM role whose trust policy allows `sts:AssumeRoleWithWebIdentity` only for this repository and the intended GitHub ref/environment. Restrict `aud` to `sts.amazonaws.com`. For the protected apply job, trust `repo:OWNER/REPO:environment:production`; plan-job trust can use the main branch subject. Do not use a wildcard repository subject.
4. Grant that role state bucket `ListBucket`, state object `GetObject`/`PutObject`, and lock object `GetObject`/`PutObject`/`DeleteObject` as needed. Grant the Terraform plan/apply permissions for the resources in this project (EC2/VPC/Elastic IP/IAM/S3/SSM and related describe/list calls). Scope resource ARNs where AWS supports it. Applying IAM roles/policies requires IAM permissions and may require a permissions boundary in your organization. A production-grade role policy is account-specific; audit it before enabling apply.
5. In GitHub repository **Settings → Environments**, create `production`, enable required reviewers, and optionally prevent self-review and limit deployment branches to `main`.
6. Add repository variables: `AWS_ROLE_ARN` (role ARN), `TF_STATE_BUCKET` (backend bucket name), and `APP_BUCKET_NAME` (globally unique application bucket name). The workflow intentionally uses variables, not long-lived secrets. No AWS access key is required.
7. Make sure the GitHub repository's default branch is `main`. Review the workflow's OIDC trust and plan permissions before merging.

GitHub OIDC issues a short-lived identity token to the job. `configure-aws-credentials` exchanges it with AWS STS for temporary role credentials. The plan job can inspect and plan; it should not have permission to mutate resources. The apply job waits at the protected `production` Environment gate, then downloads the plan artifact made by the plan job and applies that exact saved plan. A saved plan can contain sensitive values, so the artifact is retained for only one day and must be treated as confidential. The apply job reinitializes the same backend; if state changed after planning, Terraform rejects a stale plan.

## Local use

Prerequisites: Terraform 1.17.3, AWS CLI 2.x, an AWS account, and the `sitharth-devops` profile configured locally. The AWS profile is for local CLI use only; credentials are not written to files in this repo. Set `environment` to choose the resource environment tag and `ami_id` to pin an AMI; by default the module reads the latest Amazon Linux 2023 x86_64 AMI from SSM.

```sh
cd terraform
export TF_VAR_state_bucket_name='replace-with-globally-unique-app-bucket'
terraform init \
  -backend-config='bucket=replace-with-precreated-state-bucket' \
  -backend-config='key=project03/terraform.tfstate' \
  -backend-config='region=ap-south-1' \
  -backend-config='profile=sitharth-devops'
terraform fmt -check -recursive
terraform validate
terraform plan -out=tfplan
```

Review the plan carefully. To deploy locally, run `terraform apply tfplan` only after you have decided to create these resources. This repository's maintainer should use the GitHub protected Environment for the intended CI/CD flow. This README does not execute apply.

For GitHub Actions, push changes to `main` or use **Actions → Terraform deployment → Run workflow**. The plan is produced first. A deployment run pauses at the `production` environment until a configured reviewer approves it. Pull requests run formatting, initialization, validation and planning; they do not have an apply job. Ensure the IAM trust and permissions constrain PR-originated jobs appropriately before enabling this workflow.

## Cleanup

To remove infrastructure locally, initialize the same backend and variable values, inspect the destroy plan, then run `terraform destroy` only when you intentionally approve removal. This project does not automate destroy. Empty the application bucket, including all object versions and delete markers, before destroy because its bucket has `force_destroy = false`. Preserve or back up the backend state bucket and state until teardown is confirmed. Elastic IPs incur charges while allocated, including after an instance is stopped; release them by destroying the stack when no longer needed.

## Cost notes

For a continuously running month, a rough list-price estimate is around **US$15/month** before data transfer, S3 usage, taxes, and backend-bucket charges: about $8.18 for a Linux `t3.micro` in Mumbai, about $5.84 for its public IPv4 address at $0.008/hour, plus the 8 GiB EBS root volume. The actual bill depends on current regional prices, usage, credits/free-tier eligibility, and account terms. AWS bills public IPv4 addresses hourly; see [Amazon VPC pricing](https://aws.amazon.com/vpc/pricing/). `t3.micro` is billed by EC2 at its regional rate; check the [EC2 pricing page](https://aws.amazon.com/ec2/pricing/on-demand/) for the current Mumbai rate. The VPC, subnets, route table, security group and Internet Gateway have no hourly charge on their own. NAT gateways are deliberately not created. Check the AWS Pricing Calculator before deployment and delete resources promptly when learning exercises are complete.
