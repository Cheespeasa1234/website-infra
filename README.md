# website-infra

Everything needed to rebuild the natelevison.com droplet from nothing.

| Path | What it is |
|---|---|
| `cloud-config` | User data for a new droplet: clones this repo to `/opt/website-infra` and runs `setup.sh`. |
| `setup.sh` | Provisions the box: packages, firewall, SSH hardening, Node 24, users, nginx, the site service. Safe to re-run. |
| `deploy.sh` | Pulls both site repos from GitHub, rebuilds, restarts. Use it for every site update. |
| `website-nginx/` | `nginx.conf` plus site configs. Only `sites-enabled/` is live; `sites-available/` holds the old dev/stage/hcst/makeohio/ttt sites. |
| `website-system/website.service` | systemd unit running the SvelteKit build as the `website` user on 127.0.0.1:4000. |
| `website-ssh/60-hardening.conf` | sshd drop-in: root by key only, no X11 forwarding, 3 auth tries. |

Secrets are never in this repo. The only one is the Cloudflare origin certificate.

## Make a new droplet

1. Create an Ubuntu 24.04 droplet with your SSH key. Under **Advanced options → Add Initialized Data**, paste `cloud-config`.
2. Wait a few minutes, then SSH in. The login message says the site isn't serving yet: that's expected.
   Progress and errors are in `/var/log/cloud-init-output.log`.
3. Add the origin certificate (Cloudflare → SSL/TLS → Origin Server, or copy from the old droplet's `/etc/ssl/cloudflare/`):
   ```sh
   sudo nano /etc/ssl/cloudflare/origin.pem
   sudo nano /etc/ssl/cloudflare/origin.key
   sudo bash /opt/website-infra/setup.sh
   ```
4. Point Cloudflare DNS (or the reserved IP) at the new droplet.

## Update the site

```sh
sudo bash /opt/website-infra/deploy.sh
```

## Change server config

Edit the files here, push, then on the droplet:

```sh
sudo git -C /opt/website-infra pull
sudo bash /opt/website-infra/setup.sh
```
