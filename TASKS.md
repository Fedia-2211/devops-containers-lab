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

## Coming next (I'll build these when you pass Phase 3)

- **Phase 4: Kubernetes** with `kind`: Deployment, Service, ConfigMap, Secret, probes, resources, StatefulSet + PVC, Ingress. Your CI image runs in a cluster.
- **Phase 5: Kubernetes incidents**: CrashLoopBackOff, ImagePullBackOff, wrong selector, failing readiness probe, OOMKilled, Pending PVC, bad image from CI → rollback. Same rules: ticket, investigate, fix, postmortem.
- **Phase 6: Helm + Argo CD**: a Git commit deploys the app.
- **Optional: EKS demo** with your AWS credits: same manifests, then `terraform destroy` the same day.
