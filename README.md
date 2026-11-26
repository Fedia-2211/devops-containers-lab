# DevOps Containers Lab

Migrating a small shop (static page + Python API + MariaDB) from VMs to containers,
CI/CD, and Kubernetes, with every file written by hand.

> Starting point (app code, task list, checks) generated with AI assistance.
> All Dockerfiles, Compose files, Nginx config, pipelines, manifests and notes are my own work.

## Architecture (target for Phase 2)
```
browser ──► web (nginx :80) ──/api/──► api (gunicorn :8000) ──► db (mariadb :3306)
                │                                                   │
                └── shop/index.html                       named volume: db-data
```

## Quick start
```bash
vagrant up && vagrant ssh
cat TASKS.md
bash check 1
```

## Progress
| Phase | Topic | Status |
| --- | --- | --- |
| 0 | Understand the app, migration assessment | |
| 1 | Production Dockerfile | |
| 2 | Docker Compose stack | |
| 3 | CI/CD: GitHub Actions → GHCR | |
| 4 | Kubernetes (kind) | |
| 5 | Kubernetes incidents + postmortems | |
| 6 | Helm + Argo CD | |

## Results and lessons
(Fill in as you go: image size before/after, CVE counts, pipeline time, what broke and why.)
