# Itsaplan on devbox

Native deployment: Bun runs API/worker/bot/migrations; Node 24 runs the production Next.js standalone build. No Docker, container images, or whole-system switch. Source is fixed to c7914b1783270afa6b229da47df0a69de72d62b3 (1.15.0).

## Configuration

- Package: `packages/itsaplan.nix`. Frozen Bun lockfile; fixed-output dependencies; native glibc modules patched by Nix.
- Home Manager: `hosts/devbox/itsaplan.nix`, imported by `hosts/devbox/user.nix`; independent PostgreSQL/RustFS/decrypt services live in `hosts/devbox/itsaplan-infrastructure.nix`.
- Encrypted credentials: `secrets/devbox-itsaplan.env`, recipients admin/devbox; sops-nix declares `/run/secrets/itsaplan-env` for regular host activation. Targeted deployment decrypts the same file with the existing age key via a oneshot user unit. Plaintext is never stored in Nix store.
- Data: `~/.local/share/itsaplan` (private PostgreSQL 17 cluster, attachments, backups, runtime secrets).
- Listener ports: API `127.0.0.1:3010`, web `127.0.0.1:3011`, PostgreSQL `127.0.0.1:5432`, RustFS S3 `127.0.0.1:19010`, console `127.0.0.1:19011`. Existing gateway on port 3000 is untouched.
- PostgreSQL role/database `itsaplan`; role cannot create databases/roles and is not a superuser. Only the dedicated private socket permits peer admin access.
- Telemetry disabled for the application and Next.js.

## Build and deploy

From `~/nix-config`:

```sh
just test-itsaplan-service
just build-package itsaplan --no-link
just deploy-itsaplan
```

New files must be visible to the Git-backed flake (`git add -N` suffices during development). `deploy-itsaplan` builds and pins only this stack, installs the generated user units, and enables/starts `itsaplan.target`. It never activates unrelated Home Manager/system-manager configuration. A normal later `just build-devbox` includes the same declarations but is a whole-host switch and should be authorized separately.

The root profile `~/.local/state/nix/profiles/itsaplan-deployment` keeps units and their executable closure alive across Nix GC. Decrypt, PostgreSQL and RustFS are independently enabled user services (`WantedBy=default.target`), with no `PartOf=itsaplan.target`. Stopping/restarting the application target leaves infrastructure running; stopping PostgreSQL explicitly still affects the dependent application, as intended. The deployment script reloads new unit definitions and enables infrastructure before stopping the app target, including when upgrading old coupled units. The target starts provision/migrate → applications; API also waits for RustFS and bucket creation. Pending upgrades take PostgreSQL custom-format backups before migration and abort if a backup fails; retained for 30 days. Never change `APP_ENCRYPTION_KEY` on an existing instance.

## Access and operations

Open **https://plan.byte.gkzhb.top** from a network that can reach devbox (`10.37.58.215`). DNS already points there; this is not a public-internet endpoint.

The host-managed Nginx site is stored in `hosts/devbox/nginx/itsaplan.conf` and installed at `/etc/nginx/conf.d/itsaplan.conf`; it is not managed by system-manager/Home Manager. It reuses the existing Let's Encrypt wildcard certificate via `/etc/nginx/cert_params`. HTTP redirects to HTTPS. Frontend requests go to `127.0.0.1:3011`; `/api/` goes to `127.0.0.1:3010/`, stripping the public prefix. Streaming responses are unbuffered and WebSocket upgrade headers are forwarded.

The units declare `APP_URL=https://plan.byte.gkzhb.top` and `API_URL=https://plan.byte.gkzhb.top/api`. This is runtime configuration, so no frontend rebuild is required. The browser API base includes `/api`: auth calls use `/api/api/auth/*` publicly and `/api/auth/*` internally, as supported by the upstream application. Next.js server-side requests still use `SERVICE_URL_API=http://127.0.0.1:3010`. Loopback ports and database/storage isolation are unchanged.

To update an existing site after reviewing/backing up its current file:

```sh
sudo install -m 0644 hosts/devbox/nginx/itsaplan.conf /etc/nginx/conf.d/itsaplan.conf
sudo /usr/sbin/nginx -t && sudo systemctl reload nginx
```

`just deploy-itsaplan` deploys the application units only; it does not install the Nginx site. For this domain change, the existing application package/units were retained and the same public URLs applied in `~/.config/systemd/user/itsaplan-{api,web,worker,bot}.service.d/50-public-url.conf` (systemd drop-ins). A fresh unit-bundle build was not activated because it required unrelated toolchain/source downloads. The Nix declarations already contain the same values; remove these four drop-ins only after a successful later unit deployment if you no longer need the fixed override. No database migration or application upgrade was performed. A direct localhost/SSH-tunnel page now still uses the domain API; use the HTTPS domain for normal access. Existing users must sign in again on the new origin. The first registered account becomes instance admin; the domain was enabled only after confirming an account already exists. No new account, DNS record or firewall rule was created.

```sh
systemctl --user status itsaplan-{api,web,worker,bot}.service postgres.service rustfs.service
journalctl --user -u itsaplan-api.service -u itsaplan-web.service -n 80
systemctl --user restart itsaplan.target
systemctl --user disable --now itsaplan.target
```

## RustFS endpoints and independent services

- S3 API: **https://s3.byte.gkzhb.top** → `127.0.0.1:19010`. Use path-style addressing (`forcePathStyle=true`, `s3_use_path_style=true`); bucket subdomains are not configured. Nginx preserves Host/URI and streams uploads for AWS SigV4. Unauthenticated root requests should be refused, not show a web page.
- Admin console: **https://s3-admin.byte.gkzhb.top** → `127.0.0.1:19011`. Only unsigned browser GET/HEAD of the root redirects to RustFS's embedded `/rustfs/console/` UI prefix. Signed ListBuckets GET/HEAD and presigned query requests are also API operations and pass through unchanged; redirecting these to `/rustfs/console/` invalidates their path signature and causes a post-login 403. Signed STS login POSTs to `/` must pass through unchanged; a 302 on POST changes it to GET and produces `SignatureDoesNotMatch: missing signed header: content-type`. Uses the existing encrypted RustFS access/secret credentials; no credentials were changed or written here.
- Site: `hosts/devbox/nginx/rustfs.conf` → `/etc/nginx/conf.d/rustfs.conf`, sharing the existing wildcard certificate. Both domains require devbox network access.
- Application keeps its internal `S3_ENDPOINT=http://127.0.0.1:19010`; database and attachment data paths are unchanged.

The independent service names are **`postgres.service`** and **`rustfs.service`** (decrypt remains `itsaplan-secrets.service`). The runtime rename was verified: both new units active/enabled, old units absent, database user/table counts unchanged, signed existing-bucket HEAD and all three application/storage domain probes passed. This name transition restarted the two infrastructure services; no package upgrade, data migration or unrelated service restart occurred. Application migration/bucket dependencies and the deployment bundle/scripts use these names. The former `itsaplan-postgres.service`/`itsaplan-storage.service` units are removed, not left enabled as aliases. Data directories, the private `itsaplan-postgres` socket/runtime directory, credentials, ports and domain routing are unchanged.

For the running existing package, the three infrastructure unit files were copied to `~/.local/share/itsaplan/independent-units`, target membership removed and `WantedBy=default.target` added, then the user-unit symlinks repointed there. This host systemd does not reset `PartOf` with an empty drop-in assignment, so full unit definitions are needed. These units preserve the original executable paths and mirror the Nix module without rebuilding/upgrading unrelated packages. The existing deployment profile continues to pin their executables against Nix GC; a later declarative deployment replaces these symlinks with the generated units. PostgreSQL needs no restart; RustFS must restart to enable the second port. Application stop/start is verified separately without infrastructure restarts.

```sh
systemctl --user status postgres.service rustfs.service
# Application-only stop/restart leaves both infrastructure services running:
systemctl --user restart itsaplan.target
# Independently manage infrastructure when explicitly needed:
systemctl --user restart rustfs.service
# Install updated site only after backing up/reviewing the existing config:
sudo install -m 0644 hosts/devbox/nginx/rustfs.conf /etc/nginx/conf.d/rustfs.conf
sudo /usr/sbin/nginx -t && sudo systemctl reload nginx
```

Post-login bucket-list fix verified (2026-12-14): anonymous navigation alone redirects; Authorization-signed and AWS presigned requests keep their URI. A real STS login followed by temporary-credential ListBuckets GET returned 200, as did permanent-key ListBuckets; invalid signatures still returned 403. All seven console regression cases and 21 command-routing tests passed with no service restart. This fixes the signed GET `/` → `/rustfs/console/` redirect that caused post-login signature 403.

Console signature fix verified (2026-12-14): the same signed STS POST returned 200 both directly and through HTTPS after changing the root redirect to GET/HEAD only; previously the proxy returned 302 followed by the exact missing signed `content-type` error. The three console regression tests and 21 command-routing tests passed, as did S3/app probes. No service was restarted and credentials were not changed.

Console login regression probe on deployed devbox: `just test-rustfs-console`. It reads the existing runtime keys locally, sends the same signed STS AssumeRole POST used for Key Login, and verifies returned temporary credentials without printing them. It also tests post-login temporary credentials listing buckets, signed GET routing, invalid-signature rejection, presigned query handling, browser root navigation and the login page; no user/account/data mutation is performed.

Infrastructure/domain verification (2026-12-14): 25 Nix assertions and 9 Python tests passed. A real stop/start of `itsaplan.target` preserved PostgreSQL/RustFS PIDs and health; all infrastructure units are independently enabled with empty `PartOf`. Both TLS domains, HTTP redirects, console prefix/assets, anonymous S3 denial and AWS SigV4 signed HEAD of the existing attachment bucket passed. BrowserOS rendered the console login page; no credentialed console login was attempted. PostgreSQL/newapi/Magpie were not restarted, and the Nginx master PID stayed unchanged.

## Verified deployment

Native Nix package and user-unit bundle built successfully. API health and web `/login` return HTTP 200; PostgreSQL has 222 applied migrations and 124 public tables. Passwordless TCP access is rejected. Data directories are 0700 and runtime secrets 0600. No initial account was created; register your own first account locally. Existing newapi and Magpie service PIDs remain unchanged. Runtime tests also cover PostgreSQL restart persistence, repeat migrations, S3 bucket creation/upload/download, and standalone SSR.

Domain verification (2026-12-14): trusted HTTPS, HTTP redirect with query preservation, `/login` and static assets, domain runtime API URL/CSP, anonymous auth session and origin/credential headers, API prefix routing, protected-route 401, and OAuth discovery all passed. BrowserOS rendered the sign-in page; no account was created and no credentialed login was attempted. Nginx was reloaded (master PID unchanged); PostgreSQL, RustFS, newapi and Magpie were not restarted.

Stopping/removing units does not remove data. Restore/downgrade needs a compatible application release and an explicit database restore; changing a Nix generation alone does not undo schema migrations. PostgreSQL major upgrades require a separate migration.
