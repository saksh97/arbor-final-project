# GitOps on AWS: Terraform + GitHub Actions + ArgoCD + Prometheus

A complete DevOps project: infrastructure as code, CI, GitOps CD and monitoring.

```
Developer ──push──▶ GitHub ──▶ GitHub Actions: lint, test, build image, smoke test
                       ▲                       │ push image :<sha>
                       │                       ▼
                       │                   DockerHub
                       │                       
                       └── CI commits new tag into helm/webapp/values.yaml
                       │
                       ▼ (Argo CD polls Git every ~3 min)
┌───────────────────────────── AWS VPC 10.0.0.0/16 ─────────────────────────────┐
│  Public subnet 10.0.1.0/24                  Private subnet 10.0.2.0/24        │
│  ┌──────────────────────┐                  ┌───────────────────────────────┐  │
│  │ Jump server (EC2)    │  SSH / TCP fwd   │ Backend VM (EC2)              │  │
│  │ nginx forwards ports ├─────────────────▶│ kubeadm Kubernetes (1 node)   │  │
│  │ node_exporter :9100  │                  │  ├─ Argo CD   (NodePort 30080)│  │
│  └─────────┬────────────┘                  │  ├─ Prometheus(NodePort 30090)│  │
│        IGW │   NAT GW ◀────────────────────│  ├─ Grafana   (NodePort 30030)│  │
│            ▼ (internet)  (outbound only)   │  └─ Web app   (NodePort 30088)│  │
└───────────────────────────────────────────────────────────────────────────────┘
```

## Repository layout

| Path | Purpose |
|---|---|
| `terraform/` | VPC, public + private subnet, IGW, NAT, route tables, security groups, jump server, kubeadm backend VM |
| `app/` | Flask demo app + `Dockerfile` + unit tests. **UI settings live in `app/ui_config.py`** |
| `.github/workflows/ci.yml` | CI: flake8, pytest, build image, smoke test, push to DockerHub, update Helm image tag |
| `.github/workflows/infra-ci.yml` | `terraform fmt/validate` and `helm lint` on PRs |
| `helm/argocd/` | Wrapper chart for Argo CD (UI on NodePort **30080**) |
| `helm/prometheus/` | Wrapper chart for kube-prometheus-stack (Prometheus **30090**, Grafana **30030**) |
| `helm/webapp/` | Chart for the demo app (NodePort **30088**) |
| `gitops/` | Argo CD `Application` manifests (app-of-apps) |
| `scripts/` | `configure.sh` (set your usernames), `bootstrap.sh` (install Argo CD + root app) |

## Ports

| Service | NodePort on backend | URL (via jump server) |
|---|---|---|
| Argo CD | 30080 | `http://<jump-ip>:30080` |
| Prometheus | 30090 | `http://<jump-ip>:30090` |
| Grafana | 30030 | `http://<jump-ip>:30030` |
| Demo app | 30088 | `http://<jump-ip>:30088` |

The backend VM has no public IP. The jump server's nginx forwards these ports to it, and the
security group only lets **your IP** (`admin_cidr`) reach them.

## Prerequisites

- AWS account + credentials configured (`aws configure`), Terraform >= 1.5
- GitHub account, DockerHub account (create an **access token**: Account settings > Security)
- Git

## Step-by-step

### 1. Create the GitHub repo and configure it

```bash
# create an empty PUBLIC repo named devops-gitops-project on GitHub, then:
cd devops-gitops-project
./scripts/configure.sh <github-username> <dockerhub-username>
git init -b main && git add -A && git commit -m "initial commit"
git remote add origin https://github.com/<github-username>/devops-gitops-project.git
git push -u origin main
```

Add two repository secrets (GitHub > Settings > Secrets and variables > Actions):

- `DOCKERHUB_USERNAME`
- `DOCKERHUB_TOKEN`

The first push triggers CI only if `app/**` changed. To produce the first image, run
**Actions > CI > Run workflow** (or edit anything under `app/`). CI pushes
`<dockerhub-user>/gitops-demo-app:<sha>` and commits that tag into `helm/webapp/values.yaml`.

> Make the DockerHub repository **public** (default) so the cluster can pull without credentials.
> If branch protection blocks the CI bot from pushing to `main`, allow GitHub Actions to bypass it.

### 2. Provision the infrastructure

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars    # set admin_cidr and git_repo_url
terraform init
terraform apply
```

`terraform apply` creates everything and writes the SSH key `terraform/gitops-demo-key.pem`.
The backend VM then installs Kubernetes (about 5-10 minutes), installs Argo CD with Helm and
applies the root Application, so Argo CD deploys Prometheus/Grafana and the web app automatically.

Watch progress:

```bash
$(terraform output -raw ssh_backend)
sudo tail -f /var/log/k8s-bootstrap.log
kubectl get pods -A
```

### 3. Open the tools

```bash
terraform output urls
# Argo CD password (run on the backend VM):
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d; echo
```

- Argo CD: user `admin` + the password above
- Grafana: user `admin`, password `prom-operator` (change it for anything real)

### 4. Demo: a change on the app UI via GitOps

1. Edit `app/ui_config.py`, e.g. headline `"GitOps Demo: Version 2"` and `theme_color` `"#16a34a"`.
2. `git commit -am "ui: v2" && git push`
3. **GitHub Actions** runs lint, tests, builds and smoke-tests the image, pushes it to DockerHub,
   then commits the new tag to `helm/webapp/values.yaml`.
4. **Argo CD** detects the Git change (about 3 min, or click *Refresh*) and does a rolling update.
5. Open `http://<jump-ip>:30088`: the new headline and colour appear, and the page shows the new image
   tag and which pod served you.

## Monitoring (cluster + instance health)

| What | How |
|---|---|
| Cluster health | kube-state-metrics (pods, deployments, nodes), kubelet/cAdvisor, API server; Grafana *Kubernetes / ...* dashboards |
| Backend VM health | node-exporter DaemonSet (CPU, memory, disk, network); Grafana *Node Exporter / Nodes* |
| Jump server health | `node_exporter` on the jump VM (Terraform user_data), scraped as job `jump-server-node` |
| App metrics | `/metrics` scraped through a `ServiceMonitor` |
| Alerts | `InstanceDown`, `HighCpuUsage`, `HighMemoryUsage`, `DiskAlmostFull`, `PodCrashLooping`, `DeploymentReplicasMismatch` (see Prometheus > Alerts) |

Useful queries in Prometheus: `up`, `node_load1`, `kube_pod_status_phase`, `webapp_http_requests_total`.

## Notes and limitations

- **Cost**: NAT gateway (about $0.045/h) and a `t3.large` add up. Run `terraform destroy` when done.
- **Single-node cluster**: the backend VM is both control plane and worker (taint removed). Fine for a project, not for production.
- **Terraform state** is local and the generated private key is stored in it. Use an S3 backend for team use.
- If you change `public_subnet_cidr`, update the jump server IP (`10.0.1.10`) in `helm/prometheus/values.yaml`.
- kubeadm binds the scheduler, controller-manager, etcd and kube-proxy metrics to localhost, so their scrape jobs are disabled to avoid false "down" alerts.
- Chart versions (`argo-cd 7.6.12`, `kube-prometheus-stack 65.5.0`) are pinned in `helm/*/Chart.yaml`; bump them deliberately.
- Alternative to the CI commit-back approach: Argo CD Image Updater.




Video Demo + report
https://drive.google.com/drive/folders/1Af-7_Ui_3IIBiejaBg5XKHdl1FCndWW7?usp=drive_link

## Teardown

```bash
cd terraform && terraform destroy
```
