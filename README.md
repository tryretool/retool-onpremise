<p align="center">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://docs.retool.com/brand/icons/logo-light.svg">
      <img alt="Retool Logo" height="100" src="https://docs.retool.com/brand/icons/logo-dark.svg">
    </picture>
</p>
<h3 align="center">The best way to build internal software</h3>

<br>

Below are the instructions for deploying with Docker Compose, see [our docs](https://docs.retool.com/self-hosted) for more specific details, including deploying with [Kubernetes](https://docs.retool.com/self-hosted/self-managed/tutorials/kubernetes) or [Helm](https://docs.retool.com/self-hosted/self-managed/tutorials/kubernetes/kubernetes-helm). Check out our [Community Forums](https://community.retool.com/) if you have questions or issues, and see our [deprecated-onpremise repo](https://github.com/tryretool/deprecated-onpremise) if you need to reference legacy deployment instructions. 

<br>

Deploy with Docker Compose
------

[Install](#install) &#8594; [Configure](#configure) &#8594; [Profiles](#profiles) &#8594; [Run](#run) &#8594; [Upgrade](#upgrade)

<br>

Install
------
> [!IMPORTANT]  
> We test and support running on Ubuntu. If on a different platform, you may need to manually install requirements like Docker.

1. Download this repo

```
git clone https://github.com/tryretool/retool-onpremise retool && cd retool
```

2. Run our install script to attempt to set up Docker and initialize the `.env` files

```
./install.sh
```
The script will create `docker.env` and `retooldb.env` if successful, else it should call out potential issues to address before rerunning. It does not choose which services run; that's done with [Compose profiles](#profiles) when you bring the stack up.

> [!WARNING]  
> We now assume Compose v2 is installed as a plugin accessed through `docker compose`, we no longer use the legacy v1 `docker-compose` syntax. You may need to use the latter based on your OS and installation, see [Docker's docs](https://docs.docker.com/compose/intro/history/) for more context on the versions.

<br>

Configure
------
> [!TIP]  
> Optionally run `sudo usermod -aG docker $USER` and log out/back in to not require `sudo` for every Docker command moving forward. Not required, but we'll assume this in the guide

1. Check the generated `.env` files to make sure the license key and randomized keys were set as expected during the installation.

2. Review the blob storage settings in `docker.env`. The generated defaults use bundled MinIO through `RR_BLOB_STORAGE_PROVIDER=s3` and `RR_DEFAULT_S3_*` variables. For production, replace these with your external object store credentials. For AWS S3, remove `RR_DEFAULT_S3_ENDPOINT` and `AWS_ENDPOINT_URL`; for S3-compatible providers such as MinIO, set both endpoint variables to the provider endpoint.

3. Save off the `ENCRYPTION_KEY` value, since this is needed to encrypt/decrypt values saved into the Postgres database the Retool instance runs on.

4. Replace `X.Y.Z-stable` in `Dockerfile` with the desired Retool version listed in our [Dockerhub repo](https://hub.docker.com/r/tryretool/backend/tags), we recommend the latest patch of the most recent [stable version](https://hub.docker.com/r/tryretool/backend/tags?name=stable).

5. To set up HTTPS, you'll need your domain pointing to your server's IP address. If that's in place, make sure `DOMAINS` is correct in `docker.env`, and then set `STAGE=production` in `compose.yaml` for the `https-portal` container to attempt to get and use a free `Let's Encrypt` cert for your domain on startup.

> [!WARNING]  
> You must set `COOKIE_INSECURE=true` in `docker.env` to allow logging into Retool without HTTPS configured (not recommended)

6. By default, the deployment will include a Temporal container for Workflows. If you have an Enterprise license and would like to instead use Retool's managed Temporal cluster, comment out the `include` block in `compose.yaml` and the `WORKFLOW_TEMPORAL_...` environment variables in `docker.env`. Check out [our docs](https://docs.retool.com/self-hosted/self-managed/concepts/temporal) for more information on Temporal deployment options.

7. The `app-builder` profile includes an `mcp` container that serves Retool's [MCP server](https://docs.retool.com/org-users/guides/mcp) at `/mcp`, letting external MCP clients connect to your instance. It needs HTTPS and the `OAUTH_MAIN_DOMAIN`, `MCP_SERVICE_EXTERNAL_URL`, and `OAUTH_INTROSPECTION_AUTH_TOKEN` variables in `docker.env` (all set by `install.sh`). The `https-portal` container routes `/mcp` to it via `CUSTOM_NGINX_SERVER_CONFIG_BLOCK`; the OAuth metadata and introspection endpoints it depends on are served by the `api` service. When the `mcp` container isn't running, `/mcp` returns a 502 and everything else works as normal. Point your MCP client at `https://<your-domain>/mcp`.

<br>

Profiles
------

`compose.yaml` groups services into [Compose profiles](https://docs.docker.com/compose/how-tos/profiles/) so you only run the pieces you need. The `api` and `jobs-runner` services have no profile and always run; everything else is opt-in. Profiles need Compose v2.20.0 or newer (`install.sh` and `upgrade.sh` check this).

| Profile | Services | Use it for |
| --- | --- | --- |
| *(none)* | `api`, `jobs-runner` | Classic Apps against an external Postgres, with your own proxy or load balancer in front of `api:3000` |
| `https-portal` | `https-portal` | Bundled nginx that terminates TLS for `DOMAINS` and routes `/mcp` |
| `postgres` | `postgres`, `retooldb-postgres` | Bundled Postgres for Retool's internal DB and Retool DB (`retooldb` enables only the latter) |
| `file-storage-minio` | `minio`, `minio-init` | Bundled MinIO object store (Chainguard build). Named for the backend so an alternative such as `file-storage-garage` can sit alongside it without changing existing deployments |
| `app-builder` | `mcp`, `js-executor` | App Builder and the MCP server |
| `workflows` | `workflows-backend`, `workflows-worker`, `temporal`, `code-executor`, `js-executor` | Workflows |
| `agents` | `agent-worker`, `agent-eval-worker`, `r2-agent-worker`, `agent-sandbox-controller`, `agent-sandbox-proxy`, `retoolos-temporal-worker` (plus `temporal` and the executors) | Agents, the agent sandbox, and RetoolOS |
| `all` | `app-builder` + `workflows` + `agents` + `https-portal` | Every Retool service, with your own Postgres and object store |
| `all-local` | `all` + `postgres` + `file-storage-minio` | Everything, no external dependencies |

Common setups (add `--profile https-portal` to any of them for the bundled TLS proxy):

```
# Quick local start: every Retool service with bundled Postgres, MinIO, and TLS proxy
docker compose --profile all-local up -d

# Classic Apps only, bare minimum, external Postgres configured in docker.env
docker compose up -d

# Classic Apps with the bundled database
docker compose --profile postgres up -d

# Current Retool (App Builder + Workflows), external Postgres and object store
docker compose --profile app-builder --profile workflows up -d

# Existing Docker deployment moving to App Builder, keeping the bundled Postgres and MinIO
docker compose --profile app-builder --profile file-storage-minio --profile postgres up -d
```

Rather than passing `--profile` on every command, set `COMPOSE_PROFILES` in a `.env` file next to `compose.yaml`. Compose reads it automatically, so plain `docker compose up -d`, `docker compose build`, and `./upgrade.sh` all use the same selection. Neither `install.sh` nor `upgrade.sh` writes this file; `install.sh` reminds you to choose, and `upgrade.sh` stops if nothing is set, so an upgrade never silently touches only the default services. The `docker.env` that `install.sh` generates assumes the bundled Postgres and MinIO, so `all-local` matches a fresh install; trim the list as you externalize services:

```
# .env
COMPOSE_PROFILES=app-builder,workflows,postgres,file-storage-minio
```

Precedence, highest first: `--profile` flags, then `COMPOSE_PROFILES` in the shell environment, then `.env`. Each level replaces the one below rather than adding to it, so `docker compose --profile postgres up -d` starts only `postgres` and the always-on services even when `.env` says `all-local`, and `COMPOSE_PROFILES=all ./upgrade.sh` overrides `.env` for that one run.

> [!NOTE]
> Services that depend on `postgres` or `minio-init` declare those dependencies as `required: false`, so the project validates when those profiles are off. Make sure `docker.env` points at your external Postgres (`POSTGRES_HOST`) and object store (`RR_DEFAULT_S3_*`) before leaving them out. Commands like `docker compose ps`, `logs`, and `down` only see services in active profiles; use `docker compose --profile "*" down` to stop everything regardless of selection.

<br>

Run
------

1. Bring up containers with the [profiles](#profiles) you want. With nothing set, only `api` and `jobs-runner` start, which fails against the bundled-Postgres settings `install.sh` writes, so pick one of:
   
```
# Full stack with bundled Postgres, MinIO and TLS proxy, every time
echo 'COMPOSE_PROFILES=all-local' > .env
docker compose up -d

# or, the same without persisting the choice
docker compose --profile all-local up -d
```

2. Check your container statuses after a few minutes

```
docker compose ps
```

3. Check your container logs if any container isn't up and running

```
docker compose logs
```

4. Go to your domain or IP in a browser and click `Sign up` to initialize and log into the new instance

<br>

Upgrade
------

Pull the latest `master` of this repo first, so you have the newest scripts and `compose.yaml`. Before you pull, note the images your `postgres` and `retooldb-postgres` services run, and stash your local changes, such as the version you set in `Dockerfile`, because `git pull --rebase` won't run with uncommitted changes:

```
docker compose ps postgres retooldb-postgres
git stash
git pull --rebase origin master

# Review and re-apply still necessary changes
git stash show -p
```

Then set the new version in `Dockerfile`, and either run `./upgrade.sh` or follow the below steps:

> [!WARNING]
> PostgreSQL can't start on data from an older major version. If the new `compose.yaml` runs `postgres` or `retooldb-postgres` on a different PostgreSQL major version than the image you noted, set that service's `image` back to the one you noted. If your PostgreSQL is older than the [minimum Retool supports](https://docs.retool.com/self-hosted/self-managed/guides/storage-database#prerequisites), upgrade it before you upgrade Retool. RetoolOS search needs pgvector, which the reference `postgres` image includes. If your `postgres` image doesn't include it, leave `RETOOLOS_SEARCH_ENABLED` off, or Retool won't start.

> [!NOTE]
> Services are now selected with [Compose profiles](#profiles). Deployments set up before profiles existed have no `.env`, and without one `docker compose build` and `up -d` only touch `api` and `jobs-runner`, leaving every other container on the old version. `./upgrade.sh` refuses to run until `COMPOSE_PROFILES` is set and never writes it for you. `all-local` matches everything the stack ran before profiles existed; trim it to what you actually use (for example drop `postgres` or `file-storage-minio` if `docker.env` already points at external services, or `https-portal` if a load balancer fronts `api:3000`). Set it before the manual steps below too:
>
> ```
> echo 'COMPOSE_PROFILES=all-local' > .env
> ```

> [!NOTE]
> The `mcp` service reads `OAUTH_MAIN_DOMAIN`, `MCP_SERVICE_EXTERNAL_URL`, and `OAUTH_INTROSPECTION_AUTH_TOKEN` from `docker.env`. `install.sh` only writes these on a fresh install, so if you are upgrading an existing deployment add them yourself (see step 7 under [Configure](#configure)). Without them the `mcp` container still starts but MCP clients fail to authenticate.

> [!NOTE]
> On hosts with AppArmor, such as Ubuntu, the agent sandbox needs the bundled `docker-default` AppArmor profile. Installs set up with an older `install.sh` don't have it, and without it the agent sandbox fails to start. `./upgrade.sh` installs it when it's missing. On Ubuntu 24.04 and later, Code Executor also needs the `usr.bin.nsjail` profile, which `upgrade.sh` doesn't install. If your install predates it, follow the nsjail steps in [appArmor/README.md](appArmor/README.md).

1. Install or reapply the agent sandbox's AppArmor profile. This skips hosts without AppArmor. On hosts with AppArmor, it reloads the profile even when already installed and requires sudo for non-root users.

```
./scripts/setup-docker-apparmor.sh
```

2. Download and build the new images

```
docker compose build
```

3. Bring up the new containers to replace the old ones

```
docker compose up -d
```

4. Remove the agent sandbox containers. The agent sandbox controller creates them outside Compose, so step 3 doesn't replace them, and it can assign the old version's to new sessions. It starts new ones on the new version.

```
docker ps -aq --filter label=com.retool.agent-executor.role=sandbox | xargs -r docker rm -f
```

5. Remove the old images Compose built for this deployment. Compose labels each image it builds with the project name, so other images on the host stay.
```
docker image prune -a -f --filter "label=com.docker.compose.project=$(docker compose config | sed -n 's/^name: //p')"
```

<br>
