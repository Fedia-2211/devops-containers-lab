## Phase 4: Kubernetes (2-3 weeks, December)

Same shop, now in Kubernetes. You write every manifest in `k8s/`. This is also CKA practice:
use `kubectl create ... --dry-run=client -o yaml` to generate a starting point, then edit it.

### 4.0 A cluster in the devbox

Try **option A** first. If an image pull fails (China network), use **option B**.

**A. kind** (Kubernetes in Docker, like the CKA exam's multi-node feel)
```bash
kind version                      # installed by provisioning? If not, see TASKS network notes
kind create cluster --name shop   # pulls kindest/node from Docker Hub (via the mirrors)
# if the pull fails, try the mirror explicitly:
#   kind create cluster --name shop --image docker.m.daocloud.io/kindest/node:v1.33.1
kubectl get nodes
kind load docker-image orders-api:dev --name shop   # copy YOUR image into the cluster
```

**B. k3s** (single binary; the official China mirror)
```bash
curl -sfL https://rancher-mirror.rancher.cn/k3s/k3s-install.sh | \
  INSTALL_K3S_MIRROR=cn INSTALL_K3S_EXEC="--system-default-registry=registry.cn-hangzhou.aliyuncs.com" sh -
mkdir -p ~/.kube && sudo cat /etc/rancher/k3s/k3s.yaml > ~/.kube/config
kubectl get nodes
docker save orders-api:dev | sudo k3s ctr images import -   # copy YOUR image into k3s
```

Write in `NOTES.md` which option you used and **why** the image must be "loaded" into the cluster.
(The cluster has its own container runtime; it can't see Docker's images.)

**Getting other images:** `mariadb` and `nginx` - use the `public.ecr.aws/docker/library/...` names that worked in Compose.

### 4.1 The contract (`bash check 4` and the Phase 5 incidents rely on these names)

| Kind | Name | Notes |
| --- | --- | --- |
| Namespace | `shop` | everything lives here |
| Secret | `db-credentials` | keys `DB_USER`, `DB_PASSWORD`, `DB_ROOT_PASSWORD`. **Created with a command from your `.env`, never committed.** |
| ConfigMap | `api-config` | keys `DB_HOST`, `DB_PORT`, `DB_NAME`, `LOG_LEVEL` |
| StatefulSet + Service | `db` | headless Service, `volumeClaimTemplates`, readiness probe |
| Deployment + Service | `api` | port 8000 |
| Deployment + Service | `web` | nginx, port 80. Its config and `index.html` come from ConfigMaps |

### 4.2 Requirements
- [ ] All manifests in `k8s/`; the whole shop comes up with `kubectl apply -f k8s/` (plus one command for the Secret).
- [ ] **api**: at least **2 replicas**; `livenessProbe` on `/healthz`, `readinessProbe` on `/readyz`; `resources.requests` **and** `limits`; `securityContext.runAsNonRoot: true`; config from `api-config`, password from `db-credentials`.
- [ ] **db**: StatefulSet with a PVC. Deleting `db-0` loses no orders.
- [ ] **web**: your nginx config from Phase 2, but `proxy_pass` now points at the Kubernetes Service. Find out what DNS name a Service gets (`<service>.<namespace>.svc.cluster.local`).
- [ ] **Zero downtime**: `kubectl rollout restart deploy/api` while traffic flows, with **0 failed requests**. You will probably need to research: `maxUnavailable`, readiness probes, and why some teams add a `preStop` sleep.
- [ ] From your laptop: `kubectl -n shop port-forward --address 0.0.0.0 svc/web 8080:80`, then http://localhost:8091 shows the shop.

**Break it on purpose (write what you saw in NOTES.md):**
- `kubectl -n shop delete pod <an api pod>`: how fast is it back? Who recreated it?
- Scale the api to 0, then load the shop page. What does the browser show?
- `kubectl -n shop exec -it db-0 -- mariadb -u... ` and look at the orders table directly.

`bash check 4`

**Interview questions**
1. Deployment vs StatefulSet: why does MariaDB use a StatefulSet?
2. Liveness vs readiness probe: what happens when each one fails?
3. requests vs limits: who uses each one?
4. A Secret is base64. Is that secure? How do real teams protect Secrets?
5. How does the `web` pod find the `api` pods? Walk through every step (DNS, Service, Endpoints, kube-proxy).

---

## Phase 5: Kubernetes incidents (1-2 weeks, December)

Same rules as the first incident lab: you only get a ticket.

```bash
bash k8slab/k8slab health        # the shop must be healthy first
bash k8slab/k8slab list
bash k8slab/k8slab break 1
```

- [ ] 30 minutes before `hint`, level 2 hint before `solution`.
- [ ] After each fix: would `kubectl apply -f k8s/` bring the bug back? If yes, the fix is not done.
- [ ] A postmortem for every incident: `postmortems/k8s-01.md` ... `k8s-07.md` (same template as before).
- [ ] Your **debug order**, written in NOTES.md after the 7 incidents: what do you run first, second, third when "something is wrong in Kubernetes"?

`bash check 5`

---

## Phase 6: Cloud + GitOps on AWS (March-April 2027, before your credits end)

The same app on real cloud infrastructure, deployed by Git commits. Your AWS free plan
ends about 6 months after you opened the account, so this phase has a deadline.

- [ ] **Terraform** in `infra/`: VPC, a public subnet, security group, an EC2 instance running k3s
      (or EKS if your plan allows it), an ECR repository. `terraform destroy` removes all of it.
- [ ] **CI** pushes the image to **ECR** as well as GHCR (GitHub OIDC to AWS, no access keys in GitHub).
- [ ] **Helm chart** in `charts/shop/` built from your Phase 4 manifests: values for image tag, replicas, resources.
- [ ] **Argo CD** in the cluster, with an `Application` in `argocd/` that points at your chart in Git.
      A commit that changes `replicas` in `values.yaml` changes the cluster. No `kubectl apply` by hand.
- [ ] Monitoring: at least Prometheus + Grafana with one dashboard and one alert (api not ready).
- [ ] Budget alert set; everything destroyed the same day you finish. Proof (screenshots, `terraform destroy` output) in `docs/phase6-proof.md`.

`bash check 6` (checks the code; the cloud part is proven by `docs/phase6-proof.md`)

I'll give detailed tasks for Phase 6 when you start it, because AWS free-plan rules may change by then.
