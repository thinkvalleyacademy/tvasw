# Thinkvalley Server Panel (Cockpit)

A web panel where each person logs in with their own Linux account:

- **Clients** get a terminal, a file manager for their home folder and their
  own logs. They can't install packages, change system settings or open other
  users' files.
- **Admins** (members of the `sudo` group: `tva-pd`, `tvadev01`) can switch on
  "Administrative access" and manage everything.

Clients see only **Logs, Terminal and Files**. Overview, Services, Performance,
Accounts, Storage, Networking and Software Updates are for admins only
(`ADMIN_ONLY_PAGES` and `CLIENT_OVERRIDE` in the script). This only tidies the
panel: a client can still look up server details or account names in the
Terminal (`uname -a`, `free`, `/etc/passwd`), as on any shared Linux server.
Clients change their own password in the Terminal with `passwd`.

| Server | Panel |
|--------|-------|
| H81    | http://100.114.88.64:5090 |
| tvadev | http://100.101.103.63:5090 |

The panel listens on the Tailscale address only. Port 9090 is not used because
Prometheus runs there on tvadev.

## Install or update

```sh
scp -r deploy/panel tva-pd@100.114.88.64:
ssh -t tva-pd@100.114.88.64 'sudo bash panel/install-cockpit.sh'

scp -r deploy/panel tvadev01@100.101.103.63:
ssh -t tvadev01@100.101.103.63 'sudo bash panel/install-cockpit.sh'
```

At the end the script lists every account and whether it has a password.
Accounts that only use Tailscale SSH often have none; set one with
`sudo passwd <user>` before that person can log in to the panel.

The theme (`branding/`) replaces Cockpit's Ubuntu branding through
`dpkg-divert`, so package upgrades keep it. After editing it:

```sh
sudo bash panel/install-cockpit.sh --theme-only
sudo bash panel/install-cockpit.sh --remove-theme   # back to the default look
```

The theme covers the login page, logo, browser-tab icon and accent colour.
The pages inside the panel keep Cockpit's own styling.

## Adding a client

1. Create their Linux user on the server: `sudo adduser <name>` (no sudo group).
2. In the Tailscale policy, give their `group:client-<name>` `tcp:5090` on that
   server, next to their other ports.
3. Apply the client view: `sudo bash panel/install-cockpit.sh --users-only`.
4. Send them the panel link and their username.

## Removing access

Remove `tcp:5090` from their Tailscale grant, or lock the account with
`sudo usermod -L <name>`.
