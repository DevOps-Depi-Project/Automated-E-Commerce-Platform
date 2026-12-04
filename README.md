# Automated E-Commerce Deployment Platform

## Project Name

**Automated E-Commerce Deployment Platform**

DevOps graduation project, Digital Egypt Pioneers Initiative (DEPI), YAT Learning Centers.

## Project Idea

A DevOps platform around a containerized e-commerce application: every change is tested, built, published, deployed to AWS and monitored automatically.

> All course requirements are implemented and tested. AWS resources are created for a session and destroyed afterwards to control cost, so no public site is permanently online. Payment is simulated; no real card payments are processed.

## Instructor

**Ahmed Gamil**

## Team Members

| # | Name |
|---:|---|
| 1 | Mosab Mohamed Sayed Ahmed |
| 2 | Ahmed Hossam Mohamed Zaki |
| 3 | Fares Ahmed Fathy Ahmed |
| 4 | Mohamed Ahmed Mahdy Abdelaziz |
| 5 | Mohammed Omar Abdelwahab Hamdallah |
| 6 | Abdulrahman Mustafa Hamed Mustafa |

## Roles and Responsibilities

| Team member | Responsibilities | Main files |
|---|---|---|
| Mosab Mohamed Sayed Ahmed | Architecture, Git, Docker and Compose, Nginx | `docker-compose.yml`, `*/Dockerfile`, `frontend/` |
| Ahmed Hossam Mohamed Zaki | CI/CD with Jenkins, testing, Docker Hub | `Jenkinsfile`, `tests/` |
| Fares Ahmed Fathy Ahmed | Terraform and AWS infrastructure | `terraform/` |
| Mohamed Ahmed Mahdy Abdelaziz | Ansible, deployment and rollback | `ansible/` |
| Mohammed Omar Abdelwahab Hamdallah | Kubernetes and autoscaling | `kubernetes/`, `ansible/k3s.yml` |
| Abdulrahman Mustafa Hamed Mustafa | Prometheus, Grafana, results | `monitoring/` |

## Work Plan

| Phase | Work | Status |
|---|---|---|
| 1. Planning and design | Requirements, architecture, repository | Done |
| 2. Application and containerization | Services, Dockerfiles, Docker Compose | Done |
| 3. CI/CD pipeline | Jenkins, automated tests, Docker Hub | Done |
| 4. Kubernetes deployment | Manifests, probes, autoscaling, rolling updates | Done |
| 5. Infrastructure provisioning | Terraform on AWS, Ansible | Done |
| 6. Monitoring and reliability | Prometheus, Grafana, alerts, rollback | Done |
| 7. Testing and documentation | Load test, documentation, final demonstration | Demonstration pending |

## KPIs

Project targets and what was observed during testing.

| KPI | Target | Observed |
|---|---|---|
| Successful automated deployments | ≥ 95% | Not measured over enough runs |
| Availability during testing | ≥ 99% | Load test: 0% of 144,542 requests failed; update and rollback: 172 of 172 succeeded |
| CI/CD execution time | < 10 min | About 4 min to publish, 6 min including the AWS deploy |
| Recovery Time Objective | < 5 min | Not measured |
| Rollback time | < 2 min | Rollback tested; duration not recorded |
| Health monitoring | All critical services | All seven Node.js services (not PostgreSQL or Nginx) |
| Autoscaling | On threshold | Search and product 1 → 4 pods, frontend 2 → 4 |
| Infrastructure reproducibility | From Terraform | 29 resources created and destroyed from code |
| Deployment automation | No routine manual steps | Merging into `main` publishes, and deploys while a server exists |

## Project Files

```text
frontend/, *-service/   application (eight services)
docker-compose.yml      local stack; profile "monitoring" adds Prometheus and Grafana
Jenkinsfile             CI/CD pipeline
tests/                  unit test runner and end-to-end test
terraform/              AWS infrastructure
ansible/                server setup, deployment and rollback
kubernetes/             manifests, autoscaling and load test
monitoring/             Prometheus config, alerts and Grafana dashboard
DEPLOYMENT.md           detailed setup and operations guide
```

## How It Works

```mermaid
flowchart LR
    Dev[git push] --> GH[GitHub] --> J[Jenkins<br/>test and build] --> DH[Docker Hub]
    DH --> A[Ansible<br/>deploy and rollback] --> AWS[AWS EC2<br/>Compose or k3s]
    T[Terraform] --> AWS
    AWS -. same images run locally .-> M[Prometheus and Grafana]
```

Monitoring currently runs on the local Docker Compose stack, not on the AWS server.

### Application

```mermaid
flowchart LR
    B[Browser] --> N[Nginx<br/>frontend + reverse proxy]
    N --> Auth[Authentication]
    N --> Product
    N --> Cart
    N --> Order
    N --> Inventory
    N --> Search
    Cart --> Product
    Order --> Product
    Order --> Inventory
    Order --> Payment[Payment<br/>mock, internal]
    Search --> Product
```

| Service | Port | Gateway path | Responsibility |
|---|---:|---|---|
| Frontend (Nginx) | **3000** | `/` | Storefront, admin interface, reverse proxy |
| Product | 3001 | `/api/product/` | Catalog and prices |
| Order | 3002 | `/api/order/` | Checkout and order lifecycle |
| Authentication | 3003 | `/api/auth/` | Registration, login, JWT |
| Inventory | 3004 | `/api/inventory/` | Stock and reservations |
| Payment | 3005 | not routed | Simulated payments |
| Cart | 3006 | `/api/cart/` | Shopping cart |
| Search | 3007 | `/api/search/` | Product search and filters |

All services share one PostgreSQL server with a separate schema per service. Only the frontend port is published to the host.

## Tools

| Area | Tools |
|---|---|
| Application | Node.js, Express, PostgreSQL, HTML/CSS/JavaScript, Nginx |
| Containers | Docker, Docker Compose, Docker Hub |
| CI/CD | Git, GitHub, Jenkins |
| Infrastructure | Terraform, Ansible, AWS (EC2, S3, optional ELB and RDS) |
| Orchestration | Kubernetes (k3s) |
| Monitoring | Prometheus, Grafana |

## Run Locally

Needs Git and Docker Engine with the Compose plugin (Linux or WSL 2).

```bash
git clone https://github.com/DevOps-Depi-Project/Automated-E-Commerce-Platform.git
cd Automated-E-Commerce-Platform
cp .env.example .env
```

In `.env`, set `POSTGRES_PASSWORD`, `JWT_SECRET` and `INTERNAL_SERVICE_TOKEN` (the last two need 32+ characters). Set `ADMIN_EMAIL` and `ADMIN_PASSWORD` (8–72 characters) to get an admin account. Avoid `$` in values, and never commit `.env`.

```bash
docker compose up --build -d                    # the store
docker compose --profile monitoring up -d       # plus Prometheus and Grafana
docker compose ps                               # wait for (healthy)
docker compose down                             # stop (add -v only to delete the data)
```

| Page | Address |
|---|---|
| Storefront | http://localhost:3000 |
| Admin dashboard | http://localhost:3000/admin |
| Grafana | http://localhost:3100 |
| Prometheus | http://localhost:9090 |

## CI/CD Pipeline

```text
every branch:  Prepare -> Unit tests -> Build images -> End-to-end test
main only:     -> Push to Docker Hub -> Deploy to AWS (skipped when no server exists)
```

A failing stage stops the pipeline. Images are tagged with the commit ID, and a failed deployment is rolled back to the previous version automatically.

## Deploy to AWS

After the one-time preparation in the [deployment guide](DEPLOYMENT.md#deploying-to-aws-terraform--ansible):

```bash
terraform -chdir=terraform init -backend-config=backend.hcl
terraform -chdir=terraform apply
cd ansible
ansible-playbook site.yml -e image_tag=<commit>     # Docker Compose server
ansible-playbook k3s.yml  -e image_tag=<commit>     # or Kubernetes (deploy_mode = "k3s")
cd ..
terraform -chdir=terraform destroy                  # when finished: the server costs money
```

## Tests

Node.js 22.9 or newer:

```bash
npm run test:unit      # every service, no database needed
npm run test:e2e       # against the running stack
```

## Course Requirements

| Deliverable | How it is met |
|---|---|
| Web, database, payment and search | Frontend, PostgreSQL, Payment (mock), Search |
| 1. Dockerized microservices | Eight services plus PostgreSQL |
| 2. CI/CD pipelines | Jenkins: test, build, publish, deploy |
| 3. Kubernetes with auto-scaling | k3s on AWS, probes, rolling updates, HPA |
| 4. Ansible scripts | Server setup and deployment on EC2 |
| 5. Prometheus dashboards | Every Node.js service scraped; Grafana dashboard and alerts as code |
| 6. Nginx reverse proxy | Routes `/api/<service>/` |
| 7. Terraform for EC2, RDS, S3, ELB | VPC and EC2, S3 state, optional ELB and RDS, [tested on AWS](DEPLOYMENT.md#load-balancer-elb-and-managed-database-rds) |
| 8. Automated rollback | Ansible (Compose and k3s), `kubectl rollout undo` |
| 9. Git repository | This repository |

## Security and Limitations

- Secrets are never committed; servers generate their own, and only port 80 is public (SSH and the Kubernetes API accept the admin IP only).
- HTTPS is not implemented, and this is a learning project, not a production-hardened store.
- Payment is a mock (USD only). Do not enter real card details.

**Possible next steps:** HTTPS with a domain, alert delivery by e-mail or chat, monitoring on AWS, a hosted Jenkins with webhooks, and high availability.

## More Detail

[DEPLOYMENT.md](DEPLOYMENT.md): checkout and search behaviour, admin dashboard, metrics and alerts, testing, Jenkins setup, AWS preparation, load balancer and database, and Kubernetes.
