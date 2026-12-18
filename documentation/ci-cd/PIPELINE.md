# CI/CD pipeline (Jenkins)

The [`Jenkinsfile`](../../Jenkinsfile) takes a commit from GitHub all the way to a tested deployment
on Kubernetes:

1. Find out which services changed.
2. Test those services and check them for security problems.
3. Build, scan and push their Docker images; reuse the others' images.
4. Deploy to a throwaway Minikube cluster and test it there (e2e, k6, OWASP ZAP).
5. Deploy to the long-running cluster.
6. Email the result.

Every stage is a gate: if one fails, the build stops, and nothing after it runs. That way, an
image that fails its tests or scans never reaches Docker Hub or the cluster.

```mermaid
flowchart LR
  A[Checkout] --> D0[Detect changed<br/>services]
  D0 --> B

  subgraph B["Test (parallel, changed only)"]
    direction TB
    b1[Go] ~~~ b2[Resource + Request] ~~~ b3[Matching + Notification] ~~~ b4[Client]
  end

  B --> C

  subgraph C["Security scans (parallel)"]
    direction TB
    c1[gosec + govulncheck] ~~~ c2[npm audit]
  end

  C --> D[SonarQube<br/>quality gates]
  D --> E["Build images<br/>(changed only)"]
  E --> F[Trivy<br/>image scan]
  F --> G[Push changed,<br/>retag the rest]
  G --> H["Disposable Minikube:<br/>deploy, e2e + k6, ZAP"]
  H --> I[Deploy to the<br/>live cluster]
  I --> J[Check relieflink.local<br/>through the Ingress]
```

## Building only what changed

The seven images each come from one folder:

| Image | Folder |
|---|---|
| `coordinator` | `storage-coordinator-service/` |
| `storage-node` | `storage-node/` |
| `resource-service`, `request-service`, `matching-service`, `notification-service` | the folder of the same name |
| `client` | `client/` |

The *Detect changed services* stage compares the commit with the one the **last successful build**
used (`deploy/images.sh changed`). Only the images whose folder changed are tested, scanned,
analysed by SonarQube, built and scanned by Trivy. A commit that changes only
`matching-service/` runs only the Matching Service's tests and builds only its image.

The deployment still uses a single tag (the build number) for every image. For each unchanged
image, the *Push images* stage gives the image from the last successful build this build's tag
on Docker Hub (`deploy/images.sh retag`, with `docker buildx imagetools create`). Nothing is
pulled or rebuilt.

Every image is built when:
- there is no earlier successful build (the first run), or its commit is unknown;
- `deploy/images.sh` itself changed, since it decides how images are built;
- `BUILD_ALL` is ticked.

An unchanged image is also built when the last successful build's tag is not on Docker Hub,
for example because that build ran without `PUSH_IMAGES` or pushed to another account.

Changes outside the seven folders (`deploy/`, `tests/`, documentation, the Jenkinsfile) build
no image, but the build still deploys and tests the whole system.

## Stages

| # | Stage | What it does | Fails when |
|---|---|---|---|
| 1 | **Check build tools** | Puts `TOOLS_PATH` in front of `PATH` and prints the versions of Git, Go, Java, Maven, Node, Python and Docker. | a tool is missing |
| 2 | **Checkout** | Checks out the commit and notes the last successful build and its commit. | the repository can't be reached |
| 3 | **Detect changed services** | Decides which images to build and which to reuse (above), and shows it in the build's description. | |
| 4 | **Test** | For the changed services only, in four parallel lanes: the Go modules; the Spring services in two lanes of two (unit + Spring Boot integration tests); and the client (`npm ci` + vitest). All run with coverage. | any test fails |
| 5 | **Security scans** | **gosec** and **govulncheck** on the changed Go modules, **npm audit** on the client if it changed. | a medium+ gosec finding, a reachable Go vulnerability, or a high/critical npm one |
| 6 | **SonarQube quality gates** | Starts SonarQube, analyses the changed projects with their coverage and waits for each quality gate. | a project fails its gate |
| 7 | **Build images** | Builds the changed images for `IMAGE_PLATFORM` in four lanes. Each is tagged with the **build number** and `latest`. | a build fails |
| 8 | **Scan images (Trivy)** | Scans the built images' OS packages and libraries. | a fixable HIGH or CRITICAL vulnerability (minus the reviewed exceptions in `secops/trivyignore.yaml`) |
| 9 | **Push images** | Logs in to Docker Hub with the token (via stdin, in a temporary Docker config), pushes the built images and retags the reused ones. | the push is refused |
| 10 | **Prepare deployment tools** | Installs pinned Ansible and the `kubernetes.core` collection in a virtual environment. | |
| 11 | **Verify in disposable Minikube** | Starts a fresh cluster for this build, deploys with Ansible, runs the end-to-end suite and the k6 functional tests, scans the app with OWASP ZAP through the Ingress, and always deletes the cluster. | any check fails |
| 12 | **Deploy ReliefLink** | Deploys the verified images to the long-running cluster (`MINIKUBE_PROFILE`), which is created with the fixed IP `CLUSTER_IP`. | a rollout doesn't become ready |
| 13 | **Check ReliefLink on relieflink.local** | Checks that the app, Grafana and Prometheus answer through the cluster's Ingress at http://relieflink.local, http://grafana.relieflink.local and http://prometheus.relieflink.local, and prints the `/etc/hosts` line if this machine doesn't resolve them yet. | one doesn't answer |

**Always, at the end** (pass or fail):
- Publishes the JUnit test results.
- Archives `secops/reports/**` with the build: coverage, gosec, Trivy, ZAP and k6 reports.
- Removes older local images, so the disk doesn't fill up.
- If `EMAIL_CREDENTIALS` is set, emails the result (with the images built, and the
  `relieflink.local` links after a deploy) through Gmail SMTP. A failure to send the email does
  not fail the build.

## Why it's shaped this way

- **Only rebuild what changed.** A small change costs one service's tests and one image build,
  not seven. The reused images are byte-for-byte the ones the last successful build tested.
- **Fast feedback first.** Tests and cheap scans run before anything slow; images are built only
  from code that passed.
- **Parallel where independent, within the machine's memory.** The Spring services go two per
  lane: four Maven builds at once, next to the running cluster and SonarQube, push a 16 GB
  machine into swap.
- **Scan before push.** Trivy runs before the push, so a vulnerable image never reaches
  Docker Hub.
- **One tag per build.** The build number identifies exactly what is deployed. A new tag makes
  Kubernetes roll the pods out (no downtime); an older tag rolls back.
- **Test on a clean cluster before the real one.** A build reaches the long-running cluster only
  after it worked on a throwaway one.

## Parameters

Chosen with *Build with Parameters*. Jenkins only shows them after the first run of the job.

| Parameter | Default | What it sets |
|---|---|---|
| `DOCKERHUB_USER` | `humanoid2005` | the Docker Hub account the images are pushed to and deployed from |
| `DOCKERHUB_CREDENTIALS` | `dockerhub` | the Jenkins credential holding that account's token |
| `IMAGE_PLATFORM` | `linux/amd64` | the platform the images are built for; must match the Minikube node |
| `TOOLS_PATH` | `/snap/bin:/usr/local/go/bin:/usr/local/bin` | folders put in front of `PATH` (Jenkins does not read your shell profile) |
| `MINIKUBE_PROFILE` | `relieflink-ci` | the long-running cluster's profile |
| `APP_HOST` | `relieflink.local` | the host name the Ingress serves the app on; Grafana and Prometheus get `grafana.` and `prometheus.` in front of it |
| `CLUSTER_IP` | `192.168.200.10` | the fixed IP of the long-running cluster, which `/etc/hosts` points the host names at |
| `EMAIL_CREDENTIALS` | empty | the Jenkins credential for Gmail SMTP; empty sends no build email |
| `NOTIFY_EMAIL` | empty | who gets the email (empty: the Gmail account itself) |
| `BUILD_ALL` | off | test, scan and build every service |
| `RUN_TESTS` | on | tests, and the disposable-cluster verification |
| `SONAR` | on | the SonarQube stage, for when SonarQube isn't wanted |
| `PUSH_IMAGES` | on | the push, and with it the deploys: the clusters pull images from Docker Hub |
| `DEPLOY` | on | both deploys and the checks on them |

## Secrets and credentials

The app's own secrets (JWT signing key, internal service token, MongoDB and RabbitMQ passwords,
Grafana admin password) live in the **encrypted Ansible vault** `deploy/ansible/secrets.yml`, in
the repository. Jenkins only holds the vault's password, and the tokens for outside services.
To change an app secret, edit the vault and push; the next deploy uses it:

```bash
ansible-vault edit deploy/ansible/secrets.yml --vault-password-file ~/.ansible/relieflink-vault-pass
```

Jenkins credentials (*Manage Jenkins → Credentials*), masked in the logs. Keep each value only in
the credential's secret field: Jenkins shows the ID and description in plain text, including in
every checkout log.

| ID | Type | Used by |
|---|---|---|
| `ansible-vault-pass` | Secret file: the vault password file (`~/.ansible/relieflink-vault-pass`) | Deploys |
| `dockerhub` | Username with password (Docker Hub account + access token) | Push images |
| `sonar-token` | Secret text | SonarQube quality gates |
| any, set in `EMAIL_CREDENTIALS` | Username with password (Gmail address + app password) | Build email (optional) |

## Settings

- One build at a time (`disableConcurrentBuilds`): two deploys must not race on the cluster.
- A 90-minute timeout, timestamps on every log line, and the last 10 builds kept.
- A GitHub webhook starts a build on every push (`githubPush()`).

## Setting up the job (Linux)

1. Install Jenkins with the *Pipeline*, *Git*, *GitHub*, *Credentials Binding* and *JUnit*
   plugins. Add the `jenkins` user to the `docker` group (`sudo usermod -aG docker jenkins`,
   then restart Jenkins).
2. Install the tools (Ubuntu 24.04; Docker Engine with the buildx plugin, kubectl and minikube
   as in [SETUP.md](../deployment/SETUP.md)):
   ```bash
   sudo apt install openjdk-21-jdk maven python3-venv
   sudo snap install go --classic && sudo snap install k6
   ```
   Node 20 comes from NodeSource (Ubuntu's own `nodejs` package is too old for the client build).
   Jenkins does not read your shell profile: if a tool is outside `/usr/bin`, add its folder to
   `TOOLS_PATH` (the default already covers `/snap/bin` and `/usr/local/bin`). The pipeline runs
   the k6 binary inside the snap directly, because the snap's `k6` command refuses to run inside
   the Jenkins service. Deployment tools come from a virtual environment the pipeline creates:
   ansible-core 2.21, the newest line that runs on Ubuntu's Python 3.12.
3. Add the credentials above (the first three; the email one only if you want build emails).
4. Create a **Pipeline** job named `ReliefLink` with *Pipeline script from SCM*: Git,
   the repository URL, branch `*/main`, script path `Jenkinsfile`. Tick *GitHub hook trigger for
   GITScm polling* and add the webhook in the GitHub repository's settings.
5. Point the host names at the live cluster's fixed IP, once (replace any older `relieflink.local`
   line in `/etc/hosts`):
   ```bash
   echo '192.168.200.10 relieflink.local grafana.relieflink.local prometheus.relieflink.local' | sudo tee -a /etc/hosts
   ```
6. Run it once (that run builds everything and registers the parameters), then use
   *Build with Parameters*. After a deploy, the app is at http://relieflink.local, Grafana at
   http://grafana.relieflink.local and Prometheus at http://prometheus.relieflink.local.
