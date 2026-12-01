# Pack 3: Containerize the shop

You are the DevOps engineer. Management said: *"We are moving the shop to containers,
and later to Kubernetes."* The app is the same shop + orders-api + MariaDB you
debugged on VMs. The code is ready. **Everything around the code is your job.**

**Rules**
1. You write every Dockerfile, compose file, config and pipeline yourself.
   AI may explain a concept or an error message. It may not write the file for you.
2. Official docs first: docs.docker.com, docs.github.com/actions, kubernetes.io.
3. Each phase ends with `bash check N`. It says *what* is wrong, never *how* to fix it.
4. After each phase, answer that phase's interview questions in `NOTES.md` in your own words.
5. Commit after every working step, not once at the end. Your Git history is part of the portfolio.


> **Network notes for mainland China** (learned the hard way, see the chat):
> - Docker Hub pulls go through mirrors set in `/etc/docker/daemon.json`. They break sometimes (`502 Bad Gateway`).
>   Amazon's copy of the official images works well: `public.ecr.aws/docker/library/<name>:<tag>`
>   (e.g. `public.ecr.aws/docker/library/mariadb:11.4`). Same images, different registry.
> - Big pulls are slow. Pull first (`docker compose pull`), then start. Interrupted pulls resume.
> - `hadolint` is already installed. GitHub Actions runs on GitHub's servers, so CI is not affected.

---

## Phase 0: Set up and understand what you ship (1 evening)

```bash
vagrant up                # 10-15 min the first time
vagrant ssh               # you land in /vagrant (this folder)
docker run --rm hello-world
```

Before you containerize an app, understand it. Run it the old way first:

```bash
python3 -m venv ~/venv && source ~/venv/bin/activate   # venv in HOME, not /vagrant
pip install -r app/requirements-dev.txt
cd app && pytest -v && cd ..
```
#
Read `app/orders_api/main.py` and answer in `NOTES.md`:
- [ ] Which environment variables does the app read? Which ones are secrets?
- [ ] What is the difference between `/healthz` and `/readyz`? Why does `/healthz` not touch the database?
- [ ] Where do logs go? Why is that good for containers?
- [ ] Fill in `MIGRATION.md` (the assessment a senior engineer writes *before* any Dockerfile).

---

## Phase 1: A production-grade Dockerfile (2-3 evenings)

Create `app/Dockerfile` and `app/.dockerignore`. Build it as **`orders-api:dev`**:

```bash
docker build -t orders-api:dev app/
```

**Requirements**
- [ ] Runs with **gunicorn** on port **8000** (the app object is `orders_api.main:app`). Not `flask run`. Find out why.
- [ ] **Multi-stage**: install dependencies in a builder stage, copy only what is needed into the final stage.
- [ ] Base image **pinned** to a specific tag (no `latest`).
- [ ] Runs as a **non-root** user.
- [ ] Has a **HEALTHCHECK** on `/healthz`. Careful: does your base image even contain `curl`?
- [ ] Image **≤ 200 MB** (≤ 100 MB is excellent).
- [ ] **Layer caching**: changing `main.py` must NOT reinstall all pip packages. Prove it: rebuild after a one-line change and time it.
- [ ] No tests, no `.git`, no `__pycache__` in the final image (that's what `.dockerignore` is for).
- [ ] No secrets in the image. DB password comes at **run** time.
- [ ] `hadolint app/Dockerfile` shows no warnings.

**Explore (write the results in NOTES.md)**
- `docker history orders-api:dev`: which layer is the biggest and why?
- `trivy image orders-api:dev`: how many HIGH/CRITICAL CVEs? Try a different base image (`-slim` vs `-alpine` vs distroless). Compare size and CVE count in a small table.
- Run it: `docker run --rm -p 8000:8000 -e DB_HOST=nowhere orders-api:dev`, then `curl localhost:8000/readyz` from a 2nd terminal. Explain the 503.

`bash check 1`

**Interview questions**
1. Why multi-stage builds? What problem do they solve?
2. Why should a container not run as root, if it's "isolated" anyway?
3. `CMD` vs `ENTRYPOINT`, and shell form vs exec form: what happens to `SIGTERM` in each case?
4. Your image is 1.2 GB. Walk me through how you'd make it smaller.

---

## Phase 2: The whole stack with Docker Compose (2-3 evenings)

Create `compose.yaml` in the repo root with exactly these services:

| Service | What | Published to host |
| --- | --- | --- |
| `web` | `nginx` serving `shop/index.html` and forwarding `/api/` to `api` | **80** only |
| `api` | your `orders-api` image, built from `app/` | nothing |
| `db` | `mariadb` with `app/db/init.sql` loaded on first start | nothing |

**Requirements**
- [ ] You write the Nginx config (`web/nginx.conf` or similar). `/api/orders` must reach the API as `/orders`. Read about `proxy_pass` with and without a trailing slash; this is a classic bug.
- [ ] Every service has a **healthcheck**; `api` waits for `db` to be *healthy*, not just started.
- [ ] Passwords live in **`.env`** (git-ignored). Commit a `.env.example` with fake values instead.
- [ ] MariaDB data in a **named volume**. `docker compose down` + `up` keeps orders; `down -v` deletes them.
- [ ] Only `web` is reachable from outside. `api` and `db` are internal.
- [ ] Containers have `restart:` policies and memory limits.
- [ ] From your laptop: **http://localhost:8090** shows the shop, and adding an order works.

**Break it on purpose (and write what you saw in NOTES.md)**
- `docker compose stop db`: what does the shop page show? What do `/api/healthz` and `/api/readyz` return? Why is that the *correct* behaviour?
- Put a typo in `DB_HOST`. How do you find it fast? (`docker compose logs`, `docker compose exec api env`)
- From inside `api`: `getent hosts db`. Who answers that DNS query?

`bash check 2`

**Interview questions**
1. How do containers in the same Compose network find each other?
2. Volume vs bind mount: when do you use which?
3. `depends_on` alone does not wait for the DB to be ready. Why, and what do you do instead?
4. How would you give the app its DB password in production? (Not a `.env` file.)

---

## Phase 3: CI/CD with GitHub Actions (3-4 evenings)

Push this repo to GitHub (public). Create `.github/workflows/ci.yml`:

```
pull request ─► lint ─► test ─► build ─► scan ─┐
                                               │  (stop here on PRs)
push to main ─► lint ─► test ─► build ─► scan ─┴► push to ghcr.io/<you>/orders-api:<sha>
```

**Requirements**
- [ ] **Lint**: hadolint on the Dockerfile.
- [ ] **Test**: pytest.
- [ ] **Build** with Buildx and a **cache** (`type=gha`), so a second run is much faster.
- [ ] **Scan** with Trivy: **fail the pipeline** on CRITICAL vulnerabilities (with a fix available).
- [ ] **Push** to GHCR only from `main`, tagged with the **commit SHA** (plus `latest` if you like, but deploys use the SHA).
- [ ] Use the built-in `GITHUB_TOKEN` with an explicit `permissions:` block (least privilege). No personal tokens in the repo.
- [ ] Pin third-party actions to a version (`@v4`), and read what each action does before you use it.
- [ ] Add a **status badge** to README.md.

**3.4 Prove the gate works**: on a branch, switch the base image to an old one with known
CVEs (for example an old Python 3.8 image), open a PR, and screenshot the red pipeline
→ `docs/ci-gate-proof.png`. Then close the PR. A security gate you have never seen fail is a gate you can't trust.

`gh auth login` inside the devbox, then `bash check 3`

**Interview questions**
1. Why tag images with the commit SHA instead of `latest`?
2. Your pipeline takes 12 minutes. How do you make it faster?
3. A CVE is reported in your base image, but there is no fix yet. Pipeline is red. What do you do?
4. Continuous Delivery vs Continuous Deployment?

---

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
