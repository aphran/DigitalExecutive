# Docker deployment

**Warning:** upstream states Digital Executive is a sandbox, not intended for
deployment. Per-resource authorization is incomplete, sign-up is open, and
data is not encrypted at rest. Do not treat this setup as production-safe.

## Use

Run these commands from the `deploy` directory:

```sh
./digitalexec.sh config        # first run creates config/config.env; edit it, rerun
./digitalexec.sh build         # generates the cert/key if needed, then builds the image
./digitalexec.sh up -d
```

- `config/config.env`: `APP_PORT` (server and published port, all host
  addresses), `hostname`, `CERT_DAYS`. The hostname determines the public
  HTTPS URL and certificate DNS name.
- For a build proxy, set `BUILD_HTTP_PROXY` and `BUILD_HTTPS_PROXY` in
  `config/config.env`. The proxy address must resolve and be reachable from
  the build container. These settings apply to both build paths, not to the
  running app.
- If the build proxy uses a private CA, place its trusted PEM-encoded CA
  certificate at `config/build-ca.pem` before building. It is installed in
  the image's system trust store and remains in the image. Without a custom
  CA, the build wrapper creates an empty file there.
- `config/tls/`: `cert.pem` is baked into the image; `key.pem` never
  is, it is mounted at runtime as a Compose secret. A later nginx can trust
  `cert.pem` (`proxy_ssl_trusted_certificate`) if `hostname` matches the name it
  connects to.
- After changing `hostname`, run `./digitalexec.sh build` to generate a matching
  certificate and rebuild the image. Other commands stop on a mismatch.
- Optional `config/app.env`: AI provider and login settings from
  `../.env.example` (e.g. `OPENAI_API_KEY`). Without them chat runs in
  source-preview mode.
- App data: named volume `digital-executive_app-data`.
- On native Linux the container user (uid 1000) must be able to read `key.pem`.
