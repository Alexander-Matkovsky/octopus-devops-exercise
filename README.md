# Hello World with a little apples 🍎

[![ci-cd](https://github.com/Alexander-Matkovsky/octopus-devops-exercise/actions/workflows/ci.yml/badge.svg)](https://github.com/Alexander-Matkovsky/octopus-devops-exercise/actions/workflows/ci.yml)

A small web app (Node.js + MongoDB) that shows how many apples are in the database, provisioned
end to end from code: every component in its own container, a load balancer in front, one script
to build it from nothing, automated acceptance tests, a live architecture diagram, and a CI/CD
pipeline that tests every commit and can deploy it to AWS with Terraform.

## Quick start

```bash
git clone https://github.com/Alexander-Matkovsky/octopus-devops-exercise.git
cd octopus-devops-exercise
./scripts/provision.sh
```

Then open **http://localhost:8080**.

Needs: Linux with `bash`, `curl` and `git` (on Ubuntu, Debian, Fedora, CentOS, RHEL and Amazon
Linux the script installs Docker itself), or any machine with Docker already running. From an empty machine
state to a tested, healthy stack takes about 30 seconds once images are cached.

`provision.sh` is idempotent (run it again and it converges to the same state) and does this:

1. installs Docker Engine + the Compose plugin if they are missing
2. creates `.env` from `.env.example` with **random passwords** (`chmod 600`, never committed)
3. builds the app image and starts MongoDB, 2 app replicas and nginx
4. waits until **every health check passes** (`docker compose up --wait`)
5. runs the acceptance tests (`scripts/smoke-test.sh`) and the security checks
   (`scripts/security-check.sh`)
6. prints the live topology and writes a diagram of it (`scripts/topology.sh`)

## The exercise's tests, and where each is covered

| Requirement | How it is met | Check it |
|---|---|---|
| Provision the entire architecture from scratch | `provision.sh` on a clean host; CI does it on a fresh Ubuntu VM on every commit, then destroys everything and provisions **again** | `./scripts/destroy.sh && ./scripts/provision.sh` |
| The HTML page returns the number of apples in the DB | `GET /` reads `qty` of `apples` from MongoDB (5) into `<p id="apples-count">` | `./scripts/smoke-test.sh` |
| Visual demonstration of the architecture | diagram below + a **live** diagram generated from the running containers (names, health, networks, IPs) | `./scripts/topology.sh` → `docs/topology.live.html` |
| Each component in its own container, on Linux | `mongo:7.0` (Ubuntu based), `node:22-alpine`, `nginx:1.30-alpine` | `docker compose ps` |
| Everything as code in Git | Compose, Dockerfile, nginx config, DB seed, scripts, GitHub Actions, Terraform | this repo |
| Bonus: CI/CD with a cloud provider | GitHub Actions: lint → provision + test → push image to GHCR → Terraform deploy to AWS → test the live URL | [CI/CD](#cicd) |
| Bonus: README | this page | |
| Bonus: load balancer | nginx round-robin over the app replicas, with failover | [Load balancing](#load-balancing-and-failover) |
| Bonus: own ideas | container hardening verified by `scripts/security-check.sh`, supply-chain pinning, Dependabot | the pull request into `main` |

## Architecture

```mermaid
flowchart LR
    user(("Browser"))

    subgraph host["Docker host - any Linux"]
        subgraph fe["network: frontend (bridge)"]
            lb["<b>lb</b><br/>nginx 1.30<br/>load balancer"]
        end
        subgraph both["attached to both networks"]
            app1["<b>app</b> replica 1<br/>Node.js 22 + Express"]
            app2["<b>app</b> replica 2<br/>Node.js 22 + Express"]
        end
        subgraph be["network: backend (internal: no internet, no host access)"]
            mongo[("<b>mongo</b><br/>MongoDB 7<br/>db: fruitstore")]
        end
        vol[["volume: mongo-data"]]
    end

    user -->|"http :8080 (:80 on AWS)"| lb
    lb -->|round robin :3000| app1
    lb -->|round robin :3000| app2
    app1 -->|"mongodb :27017<br/>least-privilege user"| mongo
    app2 --> mongo
    mongo --- vol
```

| Container | Image | Networks | Job | Health check |
|---|---|---|---|---|
| `lb` | `nginx:1.30-alpine` | frontend | the only published port; round-robin + failover across app replicas | `GET /lb-health` |
| `app` ×2 | built from `app/` (`node:22-alpine`, 63 MB) | frontend + backend | renders the page and a small JSON API | `GET /health` pings MongoDB |
| `mongo` | `mongo:7.0` | backend only | stores the fruit collection on a named volume | `db.adminCommand('ping')` |

**Request path:** browser → `lb:80` (host port 8080) → one of the `app` replicas on port 3000 →
`mongo:27017` → page with the apples count, a row of 🍎 and the full fruit table. The footer shows
which container answered, so refreshing the page shows the load balancer at work.

Endpoints: `/` (HTML), `/api/apples` (`{"name":"apples","qty":5,"servedBy":"<container>"}`),
`/health` (app + DB readiness), `/lb-health` (nginx itself).

### Design decisions

- **One container per component, stateless app.** The app keeps no state, so it scales
  horizontally (`scripts/scale.sh 4`); all state lives in MongoDB on a named volume.
- **Two networks, the database isolated.** `backend` is an `internal` network: MongoDB has no
  published port, can't be reached from the host or from nginx, and has no route to the
  internet. Only the app containers sit on both networks. (Verified: `nc localhost 27017` fails
  and a container on `backend` can't reach the internet.)
- **Least privilege in the database.** The root user is only used by MongoDB's first-start init.
  `db/init/01-seed.js` creates `apples_app` with `readWrite` on `fruitstore` only, and that is
  the user the app connects with (it is refused on `admin`).
- **Seeding is idempotent.** MongoDB runs `docker-entrypoint-initdb.d` scripts only when the data
  volume is empty, so re-provisioning never duplicates data; `destroy.sh` removes the volume for
  a true from-scratch run.
- **Health checks drive the start order.** `depends_on: condition: service_healthy` starts the
  app only when MongoDB answers, and nginx only when the app does; `--wait` makes provisioning
  block until everything is healthy, so "provisioned" means "working". The app also retries its
  DB connection and shuts down gracefully on `SIGTERM`.
- **Secrets never in Git.** `.env` is generated with random passwords on first run;
  `.env.example` documents the keys.
- **Small, reproducible, non-root image.** Multi-stage build, `npm ci` from a committed
  lockfile, production dependencies only, runs as the `node` user, has its own `HEALTHCHECK`.
- **Same script everywhere.** The laptop, the CI runner and the AWS VM all run
  `scripts/provision.sh`, so what CI tests is what gets deployed.
- **Hardened containers, and tested.** The app and nginx run with a read-only root filesystem
  (writable `tmpfs` only where needed), all Linux capabilities dropped (nginx keeps only the four
  it needs to bind port 80 and switch to its worker user), `no-new-privileges`, and CPU/memory
  limits on every container. `scripts/security-check.sh` verifies all of this, plus "no published
  port except the load balancer" and "the app uses the least-privilege DB user", against the
  running containers on every provision and every CI run.
- **Supply chain.** GitHub Actions are pinned to full commit SHAs (a moved tag can't inject
  code), Dependabot proposes weekly updates for npm, Docker images, Actions and Terraform, and CI
  runs `hadolint` on the Dockerfile and `npm audit` on the dependencies.

### Load balancing and failover

nginx balances round-robin across the replicas of the `app` service. If a replica stops
answering, nginx benches it after one failed connect (2 s timeout) and **retries the request on
another replica**, so clients don't see errors. Tested by killing a replica under traffic:
40 of 40 requests returned 200.

nginx resolves the replicas when it starts or reloads, so `scripts/scale.sh N` reloads it
(gracefully) after scaling. I also tried open-source nginx's newer `server ... resolve` option,
which finds new replicas by itself, but when a replica died it did not retry on another one (the
client got a 502), so I kept the version that fails over cleanly.

## CI/CD

```mermaid
flowchart LR
    push["push / pull request"] --> lint
    lint["<b>lint</b><br/>ShellCheck, hadolint<br/>npm audit<br/>compose config<br/>terraform fmt + validate"] --> test
    test["<b>test</b><br/>provision from scratch on a clean Ubuntu runner<br/>destroy + provision again<br/>acceptance + security tests<br/>live topology in the job summary"] --> publish
    publish["<b>publish</b> (main only)<br/>build + push image to GHCR<br/>tag: commit SHA"] --> deploy
    deploy["<b>deploy-aws</b> (when AWS is configured)<br/>terraform apply<br/>VM runs provision.sh with that image<br/>acceptance tests against the public URL"]
```

`.github/workflows/ci.yml` runs on every push and pull request. The **test** job proves the
"provision from scratch" requirement on a brand-new VM each time, and the live topology diagram
appears in the run's summary page.

### AWS deployment (Terraform, `infra/aws`)

- One **Ubuntu 24.04 EC2** instance (`t3.small`) in the default VPC. At first boot, cloud-init
  clones this repo at the exact commit CI tested and runs `scripts/provision.sh` with the image CI
  pushed. If the image can't be pulled, it builds from the same commit.
- **Only port 80 is open.** There is no SSH port; shell access goes through AWS Systems Manager
  (`terraform output shell`), authenticated by IAM.
- **IMDSv2 required, encrypted disk.** A new commit replaces the VM rather than patching it
  (`user_data_replace_on_change`), so every deploy is reproducible.
- **No long-lived AWS keys in GitHub.** The workflow assumes an IAM role through GitHub's OIDC
  token. Terraform state lives in S3 with native state locking.

To switch it on for a fork, once:

1. Create an S3 bucket for Terraform state.
2. In IAM, add the OIDC provider `token.actions.githubusercontent.com` and a role that trusts
   `repo:<owner>/<repo>:environment:aws`, allowed to manage EC2, the security group, the IAM
   role and instance profile, and the state bucket.
3. In the repo's *Settings → Variables*, set `AWS_ROLE_ARN`, `TF_STATE_BUCKET` and optionally
   `AWS_REGION` (default `eu-central-1`; `il-central-1` works once enabled on the account).

The next push to `main` deploys and tests the live URL. The **aws-destroy** workflow (manual)
removes everything. Without those variables the deploy job is skipped and the rest of the
pipeline still runs.

To run Terraform by hand instead:

```bash
cd infra/aws
terraform init
terraform apply -var repo_url=https://github.com/Alexander-Matkovsky/octopus-devops-exercise.git
terraform output url
```

## Operating it

| Command | What it does |
|---|---|
| `./scripts/provision.sh` | build, start, wait for health, test, show topology (safe to re-run) |
| `./scripts/smoke-test.sh` | acceptance tests; `BASE_URL=http://<ip> ./scripts/smoke-test.sh` tests any deployment |
| `./scripts/security-check.sh` | verifies the hardening and isolation on the running containers |
| `./scripts/topology.sh` | live containers, networks and IPs + `docs/topology.live.md` / `.html` diagrams |
| `./scripts/scale.sh 4` | run 4 app replicas and reload the load balancer |
| `./scripts/destroy.sh` | remove containers, networks and the data volume |
| `docker compose logs -f app` | follow the app logs |
| `curl -si localhost:8080/ \| grep X-Upstream` | see which replica answered |

Settings live in `.env`: `HTTP_PORT` (default 8080), `APP_REPLICAS` (default 2), database names
and users. Environment variables override them, e.g. `HTTP_PORT=9090 ./scripts/provision.sh`.

**Troubleshooting:** `docker compose ps` shows each container's health; a container stuck in
`starting` shows why in `docker inspect --format '{{json .State.Health}}' <name>`. If port 8080
is taken, set `HTTP_PORT`.

## What I'd add for production

- Run MongoDB as a **replica set** (or a managed service such as Atlas / DocumentDB) with
  backups; one container with a volume is a single point of failure.
- Move from one VM to **ECS or Kubernetes** behind a managed load balancer (ALB) with **TLS**,
  spread across availability zones.
- **Secrets** in AWS Secrets Manager or SSM Parameter Store instead of a generated `.env`.
- **Observability**: metrics (Prometheus/Grafana or CloudWatch), centralized logs, and alerts on
  the health endpoints.

## Repository layout

```
app/                  Node.js app: server.js, package.json + lockfile, Dockerfile
db/init/01-seed.js    creates the app user and inserts the 4 fruits (first start only)
lb/nginx.conf         load balancer: round robin, failover, health endpoint
docker-compose.yml    the whole architecture: 3 services, 2 networks, 1 volume
scripts/              provision, smoke-test, security-check, topology, scale, destroy
infra/aws/            Terraform: EC2 + security group + SSM role, cloud-init bootstrap
.github/workflows/    ci.yml (lint → test → publish → deploy), aws-destroy.yml
```

## Use of AI

As the brief asks: I used **Claude** (Anthropic's AI assistant) while building this exercise, to
help write and review the code, configuration and documentation and to debug. Everything here
was run and tested end to end (provisioning from scratch, the acceptance tests, failover and
scaling) before submitting, and I'm happy to walk through any part of it.
