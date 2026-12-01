# Deployment and Operations Guide

Detailed reference for the project. For the overview, team and quick start see [README.md](README.md).

## How the Checkout Flow Works

1. A customer browses the product catalog and adds products to the cart.
2. The Cart Service stores product IDs and quantities. It is not the source of truth for product prices or available stock.
3. At checkout, the Order Service validates current product information and pricing with the Product Service.
4. The Order Service requests a temporary stock reservation from the Inventory Service.
5. The Order Service calls the Payment Service to simulate payment.
6. If payment succeeds, the reservation is committed and the order is completed.
7. If payment fails, the reservation is released.
8. Reservations expire after a configurable period so abandoned checkouts do not hold stock indefinitely.

The checkout flow uses an idempotency key to help prevent duplicate order creation when a checkout request is retried. Payment is simulated and must not be used to collect or process real payment-card information.

Demo limitations: the mock payment accepts **USD only** (an order in another currency fails with `PAYMENT_REJECTED` and its stock is released immediately), and under Docker Compose (`NODE_ENV=production`) payment simulation is disabled, so payments always use `PAYMENT_DEFAULT_RESULT`.

### How Product Search Works

The storefront search box, category buttons, price filter, and sort menu all call Search Service (`/api/search/search`).

- **Own data:** Search Service keeps a read-only copy of the active catalog in its own `search` schema. Product Service stays the source of truth and is never modified by Search.
- **Synchronisation:** every `SEARCH_SYNC_INTERVAL_SECONDS` (default 30 s) Search reads Product Service's public `GET /products` API, adds or updates changed products, and removes deactivated ones. A product added or edited in the admin dashboard therefore appears in search within about 30 seconds (eventual consistency).
- **Matching:** PostgreSQL full-text search with prefix matching (`lap` finds *Laptop*) and stemming (`headphone` finds *Headphones*), plus `pg_trgm` trigram similarity for typos (`labtop` finds *Laptop*). Results are ranked by relevance; name matches weigh more than category and description matches.
- **Filters:** `category`, `minPrice`, `maxPrice`, `sort` (`relevance`, `name-asc`, `name-desc`, `price-asc`, `price-desc`) and pagination. `GET /search/categories` returns the categories with product counts, used to build the category buttons.
- **Resilience:** if Product Service is down, Search keeps answering from its last snapshot. If Search Service is down, the storefront falls back to loading the catalog from Product Service and filtering it in the browser.
- **Scaling:** Search is stateless apart from its index, so it can run several replicas; a PostgreSQL advisory lock makes sure only one replica applies a sync at a time.

## Admin Dashboard

The frontend includes an admin area:

- Storefront: `http://localhost:3000`
- Admin dashboard: `http://localhost:3000/admin`

Admin operations use authenticated admin authorization. The dashboard and related service endpoints are intended for administrative tasks such as:

- Viewing products, including inactive products.
- Adding, editing, and deactivating products.
- Viewing inventory quantities and adjusting stock.
- Reviewing orders and order details.

Customers can create their own accounts from the storefront, but admin accounts cannot be created from the UI. The admin account is created at startup from `ADMIN_EMAIL` and `ADMIN_PASSWORD` in `.env` (see [Run locally](README.md#run-locally)); it is created only if that email does not exist yet, and an existing customer account is never promoted. Do not put admin credentials or JWT secrets in source control.

A newly added product has no stock until a quantity is added in the Inventory section; until then the storefront shows it as out of stock.

## Docker Hub Images

Every service image is named `<DOCKERHUB_USER>/ecommerce-<service>:<IMAGE_TAG>`, for example `mosab2004/ecommerce-search-service:6f286d9`. Set `DOCKERHUB_USER` and `IMAGE_TAG` in `.env`. Each release is pushed twice: with the short Git commit ID (an immutable version that rollbacks can return to) and as `latest`.

Run a published version without building anything (this is how servers deploy):

```bash
IMAGE_TAG=6f286d9 docker compose pull
IMAGE_TAG=6f286d9 docker compose up -d --no-build
```

Build and publish a new version (requires `docker login` with push access to the account):

```bash
IMAGE_TAG=$(git rev-parse --short HEAD) docker compose build
IMAGE_TAG=$(git rev-parse --short HEAD) docker compose push
```

The images contain no secrets: `.env` is excluded by each service's `.dockerignore`, and secrets are passed only as environment variables at runtime. Docker Hub repositories are public by default.

## API and Health Checks

All public APIs are reached through the Nginx reverse proxy on port 3000. Exact routes and request/response contracts are defined in each service's source code.

Every service has a `/health` endpoint:

```bash
curl http://localhost:3000/api/product/health
curl http://localhost:3000/api/search/health      # also shows the search index sync status
```

Search examples:

```bash
curl "http://localhost:3000/api/search/search?q=laptop"
curl "http://localhost:3000/api/search/search?category=electronics&maxPrice=700&sort=price-desc"
curl "http://localhost:3000/api/search/search/categories"
```

Backend ports are not published to the host. To call a service directly (for example Payment, which is not routed), run the request inside the Compose network:

```bash
docker compose exec order-service wget -qO- http://payment-service:3005/health
```

### Prometheus Metrics

Every Node.js service exposes `GET /metrics` in Prometheus format (library `prom-client`, shared file `<service>/metrics.js`). The endpoint is internal: Nginx returns `404` for `/api/<service>/metrics`, and Prometheus scrapes `<service>:<port>/metrics` inside the network.

| Metric | Meaning |
|---|---|
| `http_requests_total{method,route,status_code}` | Requests per route pattern (for example `/products/:id`) and status |
| `http_request_duration_seconds{method,route,status_code}` | Latency histogram (for p95/p99 and SLOs) |
| `process_*`, `nodejs_*` | CPU, memory, event loop lag, GC (default Node.js metrics) |
| `orders_checkout_requests_total{outcome}` | Checkouts by outcome: `CONFIRMED`, `PENDING`, `REPLAYED`, or an error code such as `INSUFFICIENT_STOCK` |
| `orders_confirmed_total{currency}`, `orders_confirmed_amount_total{currency}` | Confirmed orders and revenue |
| `search_queries_total{type,result}` | Searches (`text` or `browse`) and whether they matched anything |
| `search_index_products`, `search_index_last_success_timestamp_seconds`, `search_sync_runs_total{result}` | Search index size and sync health |

Every series has a `service` label. To look at the raw output locally:

```bash
docker compose exec search-service wget -qO- http://127.0.0.1:3007/metrics | head -40
```

### Monitoring with Prometheus and Grafana

Prometheus and Grafana are optional services in `docker-compose.yml` (Compose profile `monitoring`), so they use memory only when needed:

```bash
docker compose --profile monitoring up -d --wait
```

- **Prometheus:** [http://localhost:9090](http://localhost:9090) scrapes all seven services every 15 seconds (`monitoring/prometheus/prometheus.yml`) and keeps 7 days of data. Alerts: [http://localhost:9090/alerts](http://localhost:9090/alerts).
- **Grafana:** [http://localhost:3100](http://localhost:3100) opens the **E-Commerce Overview** dashboard directly. Viewing needs no login; editing uses `admin` / `GRAFANA_ADMIN_PASSWORD` from `.env` (default `admin`).

Everything is provisioned as code, so nothing is configured by hand:

```text
monitoring/prometheus/prometheus.yml        scrape targets
monitoring/prometheus/alerts.yml            alert rules
monitoring/grafana/provisioning/            Prometheus data source + dashboard loader
monitoring/grafana/dashboards/*.json        dashboards
```

The dashboard has four rows: **Health** (each service UP/DOWN), **Traffic** (requests per second, 5xx error rate, p95 latency, status codes; health checks excluded), **Business** (confirmed orders, revenue, checkouts by outcome, searches, search index size and age) and **Resources** (memory, CPU, event loop lag per service).

| Alert | Fires when |
|---|---|
| `ServiceDown` | A service cannot be scraped for 1 minute |
| `HighErrorRate` | More than 5% of a service's requests return 5xx for 5 minutes |
| `SlowResponses` | p95 latency of a service is above 1 s for 5 minutes |
| `CheckoutsFailing` | More than half of checkouts end with an error for 10 minutes |
| `SearchIndexStale` | The search index has not synced for more than 5 minutes |

Tested by stopping `search-service`: `ServiceDown` went to *pending* after about 30 s, to *firing* after 1 minute, and cleared when the service was started again. Alerts are shown in Prometheus and Grafana; sending them by e-mail or chat (Alertmanager) is a possible next step.

## Testing

Tests use Node.js's built-in test runner (`node --test`), so no extra test libraries are needed. Node.js 22.9 or newer is required on the machine that runs them.

**Unit tests** (one `test/server.test.js` per service) start each service's Express app on a random local port without a database. They cover input validation, authentication and authorization, idempotency hashing, money rounding, search query safety, the database-down path (`503`), and `/metrics`.

```bash
npm run test:unit                      # all services (runs "npm ci" first where node_modules is missing)
npm run test:unit -- search-service    # one service
cd search-service && npm test          # same, from inside a service
```

**End-to-end smoke test** (`tests/e2e/smoke.test.js`) runs against the running stack through Nginx. It needs `ADMIN_EMAIL` and `ADMIN_PASSWORD` (read from `.env`). It creates its own product and stock as the admin, registers a customer, waits for the product to appear in search, adds it to the cart, checks out, verifies the stock change and idempotent retry, checks that overselling is refused and internal endpoints are hidden, and finally deactivates the test product.

```bash
docker compose up -d --wait
npm run test:e2e
```

Both commands exit with a non-zero code on failure, which is what the CI pipeline uses to stop a bad build. Test files are excluded from the Docker images (`.dockerignore`).

## CI/CD with Jenkins

The pipeline is defined in the root [`Jenkinsfile`](Jenkinsfile) and runs on a Jenkins installed on Linux (WSL 2).

```text
every branch:  Prepare -> Unit tests -> Build images -> End-to-end test
main only:                                                 -> Push to Docker Hub -> Deploy to AWS
```

- **Prepare:** the image tag is the short commit ID; `tests/write-ci-env.js` generates random throwaway secrets for the test stack.
- **Unit tests:** `npm run test:unit` for all services.
- **Build images:** `docker compose build`, two images at a time.
- **End-to-end test:** starts the stack as a separate Compose project (`ecommerce-ci`, port 3080, its own database volume), runs `npm run test:e2e`, prints container logs if it fails, and always deletes the stack and its volume.
- **Push to Docker Hub:** only on `main`, and only if every earlier stage passed. Each image is pushed as `<commit>` (immutable, used for rollback) and `latest`.
- **Deploy to AWS:** only on `main`, and only while a server exists (Terraform writes `ansible/inventory/hosts.ini` on `apply` and removes it on `destroy`; a copy is written where Jenkins can read it). Jenkins runs `ansible/site.yml` (Docker Compose server) or `ansible/k3s.yml` (Kubernetes server) with the new tag. Both roll back automatically if the new version fails; Jenkins then checks the site from outside. Without a server the stage is skipped, not failed.

### Setting Up Jenkins

1. Install Jenkins with the [official Linux instructions](https://www.jenkins.io/doc/book/installing/linux/), plus Git, Node.js 22, Docker Engine with the Compose and Buildx plugins, and Ansible.
2. Let Jenkins use Docker: `sudo usermod -aG docker jenkins && sudo systemctl restart jenkins`.
3. Optional, if port 8080 is taken: put `[Service]` and `Environment="JENKINS_PORT=8090"` in `/etc/systemd/system/jenkins.service.d/override.conf`, then `sudo systemctl daemon-reload && sudo systemctl restart jenkins`.
4. Install the plugins: Pipeline, Pipeline: Multibranch, Pipeline: Stage View, Git, Credentials Binding, SSH Credentials, Timestamper, Workspace Cleanup.
5. Manage Jenkins → System → Global properties → Environment variables: `DOCKERHUB_USER` = your Docker Hub account.
6. Manage Jenkins → Credentials → add:
   - `dockerhub`: *Username with password*, the password being a Docker Hub personal access token with **Read & Write** scope.
   - `deploy-ssh`: *SSH Username with private key*, username `ubuntu`, key `~/.ssh/depi-ecommerce` (only needed to deploy to AWS).
7. New Item → **Multibranch Pipeline** → source **Git** with this repository's URL, scan periodically every 2 minutes (GitHub cannot send webhooks to a laptop). A *Filter by name* behaviour with `main` avoids building old branches.
8. To let Jenkins deploy, create a directory that you write and Jenkins reads, and set the matching variable in `terraform/terraform.tfvars`:

   ```bash
   sudo install -d -o "$USER" -g jenkins -m 2750 /var/lib/depi-ecommerce
   # terraform.tfvars:  jenkins_inventory_path = "/var/lib/depi-ecommerce/hosts.ini"
   ```

Jenkins must run on the machine whose public IP may SSH to the server (Terraform allows only that IP). Stop the application stack first if memory is limited.

### Deploying to AWS (Terraform + Ansible)

The simplest cloud deployment runs the whole stack with Docker Compose on one EC2 server. Terraform creates the infrastructure, Ansible configures the server and deploys a tested image version from Docker Hub.

```text
terraform/  ->  VPC, public subnet, internet gateway, security group (HTTP for everyone,
                SSH only from your IP), key pair, Ubuntu 24.04 EC2 (t3.small), Elastic IP,
                and ansible/inventory/hosts.ini with the server's IP
ansible/    ->  site.yml     install Docker (+ log rotation, swap) and deploy
                deploy.yml   deploy another version; automatic rollback if it fails
                rollback.yml go back to the previous version
```

Install Terraform 1.10 or newer, AWS CLI v2 and Ansible on Linux or WSL. Every command below is run from the repository root.

**One-time preparation**

1. In the AWS console: create an IAM user for deployments with the `AmazonEC2FullAccess` (EC2 and load balancers), `AmazonS3FullAccess` (Terraform state) and `AmazonRDSFullAccess` (optional database) policies and an access key (do not use the root account). Also create a monthly cost budget with an e-mail alert (Billing → Budgets).
2. Store the access key in your local AWS profile (`~/.aws`, never in the repository):

   ```bash
   aws configure --profile depi
   export AWS_PROFILE=depi       # add to ~/.bashrc
   aws sts get-caller-identity
   ```

3. Create the SSH key pair that Terraform installs on the server and Ansible uses:

   ```bash
   ssh-keygen -t ed25519 -N "" -C depi-ecommerce -f ~/.ssh/depi-ecommerce
   ```

4. Create the S3 bucket for the Terraform state (once per AWS account; see [Terraform state in S3](#terraform-state-in-s3)):

   ```bash
   terraform -chdir=terraform/bootstrap init
   terraform -chdir=terraform/bootstrap apply
   ```

5. Create your settings file (ignored by Git) and set the region your AWS account may use (AWS Free plan accounts are limited to their sign-up region, for example `eu-north-1`):

   ```bash
   cp terraform/terraform.tfvars.example terraform/terraform.tfvars
   # then edit it:  aws_region = "eu-north-1"
   ```

**Create the server and deploy**

```bash
terraform -chdir=terraform init -backend-config=backend.hcl
terraform -chdir=terraform plan -out=tfplan
terraform -chdir=terraform apply tfplan
(cd ansible && ansible-playbook site.yml -e image_tag=<commit>)
```

Use a commit tag that Jenkins published (for example `80cb67d`). The playbook prints the storefront URL. Secrets (database password, JWT secret, admin password) are generated on the server on the first deploy and never leave it. To keep the same admin password on every new server, set `admin_password` in `terraform.tfvars` (it applies only when a server is created); read the admin password with `sudo grep ADMIN_PASSWORD /opt/ecommerce/secrets.env` on the server.

**Deploy a new version and roll back**

```bash
cd ansible
ansible-playbook deploy.yml -e image_tag=<new-commit>
ansible-playbook rollback.yml
```

`deploy.yml` waits for every container health check and then calls every public API through Nginx. If the new version fails, it automatically redeploys the version that was running before and reports the failure. The history is kept on the server in `/opt/ecommerce/releases.log`.

**Cost control**

The server costs money while it exists (t3.small, 20 GB disk and public IP: roughly 2 US cents per hour). CPU credits are set to `standard`, so there are no burst charges. Delete everything after a session and recreate it from code next time:

```bash
terraform -chdir=terraform destroy
```

#### Terraform state in S3

Terraform remembers what it created in a *state* file. Kept only on one laptop, that file is lost with the laptop and cannot be shared, so the state lives in S3:

- [`terraform/bootstrap/`](terraform/bootstrap/) creates the bucket `depi-ecommerce-tfstate-<account-id>` with versioning (every state change keeps the previous version for 90 days), AES-256 encryption and all public access blocked. It also writes `terraform/backend.hcl` (ignored by Git).
- The main configuration declares `backend "s3" {}` and reads the bucket name from `backend.hcl` at `terraform init`. `use_lockfile = true` makes Terraform hold a lock object in the bucket during `plan`/`apply`, so two runs cannot change the infrastructure at the same time (no DynamoDB table needed since Terraform 1.10).
- The bootstrap keeps its own small state locally (the bucket cannot store the state of its own creation). `terraform destroy` of the application never deletes the bucket; it costs well under one cent per month.

#### Load balancer (ELB) and managed database (RDS)

Both are optional and switched on with a variable, so the default deployment stays one small server. Each lives in its own file, and every resource in it uses `count = 0 or 1`:

| Switch | File | What Terraform creates |
| --- | --- | --- |
| `enable_load_balancer = true` | [`terraform/load_balancer.tf`](terraform/load_balancer.tf) | Application Load Balancer with an HTTP listener, a target group that health-checks `/` every 15 s, a second public subnet (AWS requires two availability zones) and a security group. Output: `load_balancer_url`. |
| `enable_database = true` | [`terraform/database.tf`](terraform/database.tf) | RDS PostgreSQL 16 (`db.t4g.micro`, 20 GB encrypted, daily backup) in two private subnets without internet access, a security group that accepts port 5432 only from the application server, and a random password. Output: `database_endpoint`. |

```bash
terraform -chdir=terraform apply -var deploy_mode=compose -var enable_load_balancer=true -var enable_database=true
```

With the database switched on, Terraform writes its address and password into the (Git-ignored) Ansible inventory. Ansible puts them into `release.env` on the server, and Docker Compose builds each service's `DATABASE_URL` from `POSTGRES_HOST` (default: the `postgres` container), so the services use RDS over TLS. Every service creates its own schema on start-up, so a fresh RDS database needs no manual setup. The RDS database is used by the Docker Compose deployment; the k3s deployment keeps its PostgreSQL StatefulSet.

Each switch adds roughly 2 US cents per hour; creating RDS takes about 5–10 minutes. `terraform destroy` removes them together with the server.

Tested on AWS (eu-north-1): `terraform apply` with both switches created 29 resources (load balancer about 3 minutes, RDS about 8 minutes) and `ansible-playbook site.yml` deployed the stack. Through the load balancer URL the storefront and every API answered `200`, and the target was `healthy`. On the server, every service's `DATABASE_URL` pointed at the RDS endpoint; the eight schemas (`auth`, `carts`, `inventory`, `orders`, `payments`, `products`, `search`, `public`) existed in RDS while the local PostgreSQL container stayed empty, and a customer registered through the load balancer appeared in RDS.

### Kubernetes

The same images run on Kubernetes. The manifests are in [`kubernetes/`](kubernetes/) and use Kustomize (built into `kubectl`):

```text
kubernetes/base/                 the application (namespace "ecommerce")
  kustomization.yaml             list of the files below
  config.yaml                    ConfigMap with the non-secret settings
  postgres.yaml                  StatefulSet + 1 GiB persistent volume
  <service>.yaml                 Deployment + Service for each Node.js service
  frontend.yaml                  Nginx (2 replicas) + LoadBalancer Service
  hpa.yaml                       autoscalers for search, product and frontend
kubernetes/loadtest/             k6 Job that generates load to show the autoscaling
```

What each workload gets:

- **Probes:** a startup probe gives migrations (and PostgreSQL's first initialisation) several minutes; the readiness probe decides when a pod receives traffic; the liveness probe restarts a pod that hangs. Probe timeouts are generous so a slow machine does not cause restart loops.
- **Zero-downtime rolling updates:** `maxSurge: 1`, `maxUnavailable: 0`, so a new pod must be ready before an old one stops; the last five versions are kept for rollback.
- **Autoscaling (HPA):** `search-service` and `product-service` scale from 1 to 4 pods and `frontend` from 2 to 4 when average CPU passes 60% of the requested CPU.
- **Resources and security:** CPU/memory requests and limits on every container; Node.js services run as a non-root user without extra Linux capabilities; an init container waits for PostgreSQL.
- **Secrets:** Ansible generates random values on the server, and a Kustomize `secretGenerator` builds the `ecommerce-secrets` Secret from them; the services read them as environment variables, never from the repository.
- **Nginx in Kubernetes:** the frontend image renders its config from `frontend/nginx.conf.template`; in Kubernetes it uses the cluster DNS (`kube-dns`) and fully qualified service names, in Docker Compose the Docker DNS.

The cluster runs on AWS with k3s (see "Kubernetes on AWS with k3s" below). The commands in this section need [`kubectl`](https://kubernetes.io/docs/tasks/tools/) on your machine and run against that cluster with `export KUBECONFIG=kubernetes/kubeconfig-aws.yaml`.

Rolling update, history and rollback:

```bash
kubectl -n ecommerce set image deployment/search-service search-service=mosab2004/ecommerce-search-service:<new-commit>
kubectl -n ecommerce rollout status deployment/search-service
kubectl -n ecommerce rollout history deployment/search-service
kubectl -n ecommerce rollout undo deployment/search-service
```

Remove the application: `kubectl delete namespace ecommerce`.

#### Kubernetes on AWS with k3s

k3s is a lightweight, certified Kubernetes distribution (metrics-server included). Terraform and Ansible create and configure it on one EC2 server:

```bash
# terraform/terraform.tfvars:  deploy_mode = "k3s"   instance_type = "c7i-flex.large"  (4 GiB)
terraform -chdir=terraform apply
(cd ansible && ansible-playbook k3s.yml -e image_tag=<commit>)
kubectl --kubeconfig kubernetes/kubeconfig-aws.yaml -n ecommerce get pods,hpa
```

- `deploy_mode = "k3s"` opens the Kubernetes API (port 6443) to the admin IP only and writes the inventory group `[k3s]`.
- `ansible/k3s.yml` installs k3s (Traefik disabled; the frontend LoadBalancer Service listens on port 80), saves `kubernetes/kubeconfig-aws.yaml` (ignored by Git) for `kubectl` on the admin machine, copies `kubernetes/base`, generates the secrets on the server, applies an overlay with the requested image tag, waits for every rollout and checks every API through Nginx. If the new version fails, it re-applies the previous version automatically.
- Jenkins deploys to whichever server exists: inventory group `[app]` → `site.yml` (Docker Compose), `[k3s]` → `k3s.yml` (Kubernetes).

**Autoscaling under load** ([`kubernetes/loadtest/k6-load.yaml`](kubernetes/loadtest/k6-load.yaml), a k6 Job inside the cluster: 40 virtual users searching and listing products for 3 minutes):

```bash
kubectl --kubeconfig kubernetes/kubeconfig-aws.yaml -n ecommerce apply -f kubernetes/loadtest/k6-load.yaml
kubectl --kubeconfig kubernetes/kubeconfig-aws.yaml -n ecommerce get hpa -w
```

Measured on a `c7i-flex.large` (2 vCPU, 4 GiB): 144,542 requests (628 per second), 0% failed, average latency 6.4 ms, p95 18.7 ms. The autoscalers raised `search-service` and `product-service` from 1 to 4 pods and `frontend` from 2 to 4 (CPU up to 215% of the request), and scaled back to 1/1/2 within minutes after the test.

**Rolling update and rollback without downtime:** `search-service` was updated from `894a6de` to `cf32e8d` with `kubectl set image` and returned with `kubectl rollout undo` while a client called the search API every 250 ms: 172 of 172 requests succeeded. `rollout undo` is the emergency path; the normal path is redeploying a tag with Ansible/Jenkins so the cluster always matches the manifests.

### Possible Next Steps

The pipeline above covers the course requirements. Ideas that are **not** implemented:

- HTTPS with a domain name and certificate.
- Sending alerts by e-mail or chat (Alertmanager).
- Running Prometheus and Grafana on the AWS server (they currently run locally).
- Hosting Jenkins on a server, so GitHub webhooks can trigger builds instead of polling.
- A second server behind the load balancer and a Multi-AZ database.
