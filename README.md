# Let's Encrypt Automation Container (Certbot CRON)

![GitHub release (latest by date)](https://img.shields.io/github/v/release/alexanderwolz/letsencrypt)
![GitHub](https://img.shields.io/github/license/alexanderwolz/letsencrypt)
![GitHub code size in bytes](https://img.shields.io/github/languages/code-size/alexanderwolz/letsencrypt)
![GitHub all releases](https://img.shields.io/github/downloads/alexanderwolz/letsencrypt/total?color=informational)

## 🧑‍💻 About

This repository holds a Dockerfile to provide a CRON'ed execution of Let's Encrypt's certbot renew procedure.

Two modes are supported:

- **webroot** (default): certbot writes the challenge into a shared folder (`WEBROOT`), which has to be served by an external webserver on port 80 (see [examples/webroot.yml](examples/webroot.yml))
- **standalone**: certbot starts its own webserver on port 80 in a sibling container via the docker socket (see [examples/standalone.yml](examples/standalone.yml))

## 🚀 Usage

Mount your domains to `/config/domains.conf` (one certificate per line, multiple domains per line create a multi domain certificate, see [build/config/domains.conf](build/config/domains.conf)) and the certificates volume to `/etc/letsencrypt`. Then create the certificates once and let CRON do the renewal:

```
docker exec <container> bash init.sh      # create certificates for all domains in domains.conf
docker exec <container> bash renew.sh     # renew manually (CRON does this by default at 3am)
```

Both scripts support `-d` (dry run), `init.sh` additionally `-s` (use Let's Encrypt staging).

## ⚙️ Environment

| Variable | Description | Default |
|---|---|---|
| `EMAIL` | contact address for Let's Encrypt (required) | |
| `CRON_PATTERN` | CRON pattern for the renewal | `0 3 * * *` |
| `WEBROOT` | webroot folder (webroot mode) | `/var/www/certbot` |
| `STANDALONE` | `true` to use standalone mode | `false` |
| `DATA_VOLUME` | docker volume (or local folder) holding `/etc/letsencrypt` (standalone mode, required) | |
| `DATA_VOLUME_SUBFOLDER` | subfolder inside of `DATA_VOLUME` (standalone mode) | |
| `KEY_TYPE` | `ecdsa` or `rsa` | `ecdsa` |
| `RSA_KEY_SIZE` | key size, only for `rsa` | `2048` |
| `ELLIPTIC_CURVE` | curve, only for `ecdsa` | certbot default |
| `CERTBOT_ARGS` | additional arguments for certbot, e.g. `--server` | |
| `DOCKER_RUN_ARGS` | additional arguments for the standalone `docker run` | |

The key type is only applied on creation. Existing certificates keep theirs on renewal.

## 🪝 Hooks

`/config/pre.sh` and `/config/post.sh` are executed before and after each creation/renewal. They receive the action (`create` or `renew`) as first argument, `post.sh` additionally the outcome (`success` or `failed`) as second argument. The post script runs even if certbot failed, `create.sh`, `renew.sh` and `init.sh` exit with a non-zero code in that case.

## 🧪 Testing

`./test.sh [--build] [--keep]` starts the container together with [Pebble](https://github.com/letsencrypt/pebble) (Let's Encrypt's ACME test server) and runs the standalone mode end to end: create, renew, key types, hooks and error handling. It requires docker and a free host port 80. The webroot mode is not covered yet.

## 🐳 Docker Hub
```docker pull alexanderwolz/letsencrypt:5.12.1```

The image version follows the bundled certbot version.


- - -

Made with ❤️ in Bavaria
<br>
© 2026, <a href="https://www.alexanderwolz.de"> Alexander Wolz
