# Bird Lab app

The Bird Lab app and backend are a separate project that depends on the package. Decisions in this part do not constrain other operations that adopt the package.

## Target state

```mermaid
flowchart LR
  U[Laptop / iPad browser] -->|HTTPS| P[Reverse proxy / authentication]
  P --> S[Shiny server in a container]
  S -->|DBI storage adapter, upsert by UUID| D[(Managed Postgres)]
  D --> S
  U -. draft form state, active session, unconfirmed saves .- I[(Browser IndexedDB)]
  D -->|read-only role| R[Reporting app]
```

## Bird Lab constraints

| Area | Constraint |
|---|---|
| Connectivity | Cell signal is available about 98% of the time. The app only needs to tolerate occasional disconnections. |
| Assumption | Bird Lab runs in hosted mode (P9), so the user has an internet connection when they start a session. Without one, the app cannot be loaded. |
| Devices | Data entry on a laptop. The app must also work in iPad browsers. |
| Users | About 5 Bird Lab users need login access. |
| Reporting | Out of scope. A separate reporting app consumes the data. |
| Access | Only Bird Lab personnel may log in. |
| URL | Served at a subdomain of the existing site (for example `banding.birdlab.org`), with a sign-in page. |
| Budget | Hosting cost is a significant factor. Self-hosting in the cloud is substantially cheaper than a managed Posit Connect deployment, at the cost of more maintenance. Authentication is the main driver of the difference. |

## Decisions

### B1. Hosted Shiny app with a central database

**Status:** **CONFIRFMED**

The app runs on a server and writes to a central database. Alternatives considered:

- **Local-first (Shiny on the banding laptop, periodic sync):** rejected. iPads cannot run R, and field laptops would need installation and maintenance.
- **Offline-capable PWA with an API:** rejected as overbuilt for 98% connectivity. It would move data entry out of Shiny.

### B2. Database access

**Status:** proposed

- Use the package's DBI storage adapter with `pool` and `RPostgres`.
- Credentials come from server environment variables only.
- The reporting app connects with a read-only database role.

**OPEN:** whether the Bird Lab backend is a database the app connects to directly, or an API in front of one. If it is an API, the app would use a REST storage adapter instead of DBI.

### B3. Authentication

**Status:** **OPEN**

Options:

- Reverse proxy with OIDC (for example Caddy or oauth2-proxy). Leaves app code unchanged.
- `shinymanager`, with a user table in the database.
- Organization SSO, if available.

Shiny Server Open Source has no built-in authentication, so this choice must be made before deployment.

### B4. Database hosting

**Status:** **OPEN**

- Managed Postgres (RDS, Cloud SQL, Supabase, Neon): higher cost, backups and patching handled.
- Postgres in a container on the same VM: cheaper, but backups and recovery are our responsibility.

### B5. App hosting platform

**Status:** **CONFIRFMED**

- Self-hosted container on a cloud VM (Shiny Server Open Source or ShinyProxy). Cheapest, more maintenance.

Considered but rejected:
- Posit Connect Cloud (Advanced plan). Much higher cost, less maintenance.

## Cost comparison (B5)

Assumes about 5 Bird Lab users who need login access. Figures are list prices from public pricing pages as of December 2026 and should be re-checked before a decision. The database is a separate cost in both options and is excluded from the app hosting rows.

| Item | Posit Connect Cloud (Advanced plan) | Self-hosted container on a cloud VM |
|---|---|---|
| App hosting | about $2,490/yr (annual) to $2,988/yr (monthly): $249/month for 5 seats | about $144/yr (2 GB VM) to $288/yr (4 GB VM), before extras |
| Authentication | Included (role-based access control, email authentication) | Built and maintained by us |
| Backups, patching, TLS, monitoring | Handled by Posit | Handled by us |
| Database | Separate cost | Separate cost |
| Indicative total (app only) | $2,490-2,988/yr | about $170-240/yr plus extras below |

### Notes

- Connect Cloud Advanced is the cheapest Connect Cloud tier that restricts access to named users. The Enhanced tier uses private links without login, which is not identity-gated access. SSO is only on Enterprise.
- A 2 GB VM is likely tight for Shiny, tidyverse, arrow, and a reverse proxy together. A 4 GB VM is safer.
- The app will be served at a subdomain of the existing site (for example `banding.birdlab.org`), so no new domain registration is needed. Either option requires someone with access to the `birdlab.org` DNS records to add a record for the subdomain.
- Connect Cloud Advanced lists support for up to 5 custom domains, so a custom subdomain should be possible. The sign-in page is the platform's own, with limited branding control.
- Self-hosted gives full control of the sign-in page, but we are responsible for TLS certificates (for example Let's Encrypt) and DNS.
- The self-hosted figure excludes snapshot storage and any hosted identity provider.
- The largest self-hosted cost is maintenance time, which is not in these dollar figures.
- The Connect Cloud figures are for the hosted service, not self-hosted Posit Connect, which is priced much higher.

### Unverified items

- Whether 5 seats cover everyone who needs login access, including reviewers and the admin who publishes.
- Whether the 200 monthly usage credits per seat cover expected Shiny session usage.
- The current price of additional seats beyond 5.
- Current Connect Cloud plan prices (taken from search results, not checked on the live pricing page).
- Whether a 2 GB VM is enough for the app under real load.
- Whether Connect Cloud supports a custom subdomain such as `banding.birdlab.org` on the Advanced plan in practice, and how much of the sign-in page can be branded.
- Who controls the `birdlab.org` DNS records and how long a change takes.
- Costs of the authentication layer for the self-hosted option (OIDC provider, or shinymanager setup and upkeep).
- Database hosting cost, which depends on B4.