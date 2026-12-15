# mmo-cr-backend-local

Test tooling and reference-data master files for the `mmo-cr` backend services.

This repo originally orchestrated the backend services locally with Docker Compose. The
services now depend on cloud services, so the repo is used to **check and test services
deployed in the different environments** and to hold the **last valid copy of the reference
data master files**.

```text
mmo-cr-backend-local/
├── datafiles/          # current reference-data master files (gears, ports, species, vessels, maps)
├── archiveDataFiles/   # previous versions of master files (e.g. gears-until-091226.json)
├── entra-scripts/      # Entra sign-in / token / test-user helpers (see entra-scripts/README.md)
├── scripts/            # curl helpers and data upload scripts
├── compose.yml, compose/   # legacy local Docker Compose setup (not maintained)
└── gears.json, snapshot.json
```

## Reference data (`datafiles/`)

The files in `datafiles/` are the last valid reference-data collections. Each file carries its
own envelope (`dataset`, `schemaVersion`, `version`). Move superseded versions to
`archiveDataFiles/`.

Upload every file to a running reference-data service:

```bash
scripts/upload-datafiles.sh
```

See the header of the script for the required arguments and environment.

## Entra authentication (`entra-scripts/`)

Scripts to sign in to Entra, decode tokens and create test users, so you can call the deployed
services with a Bearer token. See [entra-scripts/README.md](entra-scripts/README.md).

```bash
source ./entra-scripts/entraSign-in-export.sh <username> <password>   # exports TOKEN
```

## Manual service checks (`scripts/`)

Curl helpers for calling the services in a given environment. Run each script without
arguments to see its usage.

| Script | Service |
| --- | --- |
| `scripts/CRmanual.sh` | Catch recording service |
| `scripts/RDmanual.sh` | Reference data service |
| `scripts/UPmanual.sh` | User profile service |

## Service repositories

The backend service repositories are **not** part of this repo. If you need them locally,
run `scripts/install.sh`; they are cloned into `mmo-cr-*/` folders, which are git-ignored.

## Legacy local setup

`compose.yml`, `compose/`, `scripts/restart.sh` and `scripts/start-up.sh` ran all services
locally with Docker Compose (shared `cdp-tenant` network, Floci as AWS emulator). They need the
service clones from `scripts/install.sh` and are no longer maintained.
