# Containerization assessment: orders-api

Write this BEFORE the Dockerfile. In real companies, this page (or a design doc like it)
is how you get a migration approved. Answer every question in your own words.

## 1. What are we migrating?
| Component | Today (VMs) | Stateless or stateful? | Container-ready? Why / why not? |
| --- | --- | --- | --- |
| shop (static page) | Nginx on `web` VM | Stateless|  |
| orders-api | systemd service on `web` VM | | |
| MariaDB | `db` VM | | |

## 2. Twelve-factor check for orders-api
| Question | Answer | Evidence (file + line) |
| --- | --- | --- |
| Is ALL config from environment variables? | | |
| Does it write anything to local disk? | | |
| Where do logs go? | | |
| Does it have health endpoints? Which kind? | | |
| Does it start fast and stop cleanly on SIGTERM? | | |
| Can I run 3 copies at the same time safely? | | |

## 3. Decisions
- Database: containerize it, or use a managed DB (RDS) in production? Pros/cons, your choice:
- Order of migration (what first, what last) and why:
- Where will images live (registry)? Who can push?
- How do secrets reach the app in each environment (laptop / CI / production)?

## 4. Definition of done
"It runs in Docker" is not done. List what must be true before production traffic moves:
- [ ]
- [ ]
- [ ]

## 5. Rollback plan
If the containerized version fails on launch day, how do you go back in < 5 minutes?

## 6. Risks
| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| | | | |
