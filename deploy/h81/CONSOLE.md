# Thinkvalley Console

https://console.thinkvalleysoftwares.in: clients sign in with Google and see
the servers you gave them, with the panel link, their Linux username and the
SSH command. The servers themselves stay private: clients still need Tailscale
and their Linux password to open a panel or SSH in.

- Only console admins, and people who have been given at least one server, can
  sign in. Everyone else gets "doesn't have console access yet".
- Removing someone's last server ends their console session at once.
- Admins (emails in `TVASW_CONSOLE_ADMINEMAILS`) see an **Admin** tab: add
  servers, give or remove access by Google email, and see who has signed in.
- "Online" means H81 could open the server's panel port in the last 30 seconds.

Code: `tvasw-backend` (`/api/console/**`, `ConsoleService`) and
`tvasw-frontend/public/console.*`. The frontend serves only the console page
and `/api/console` on the console address.

## One-time setup

1. **Google OAuth client** ([Google Cloud Console](https://console.cloud.google.com/apis/credentials)):
   - OAuth consent screen: External, app name "Thinkvalley Console", your
     support email, authorised domain `thinkvalleysoftwares.in`. Publish the
     app ("In production"); the basic sign-in scopes need no Google review.
   - Credentials → Create credentials → OAuth client ID → Web application.
     Authorised JavaScript origins: `https://console.thinkvalleysoftwares.in`.
     No redirect URI is needed.
   - Copy the **Client ID**. There's no client secret to keep: the console
     never uses one.
2. Deploy, then run the setup from your Mac:
   ```sh
   deploy/h81/deploy.sh
   deploy/h81/console-setup.sh
   ```
3. Add the DNS record the script prints (Cloudflare → DNS):
   `CNAME console → <tunnel id>.cfargotunnel.com`, proxied.
4. Tailscale policy: let H81 check tvadev's panel (for the Online status):
   ```jsonc
   {
     "src": ["tag:deployment-server"],
     "dst": ["tag:tva-dev-server"],
     "ip":  ["tcp:5090"],
   },
   ```
5. Sign in at https://console.thinkvalleysoftwares.in with an admin email,
   open **Admin** and add the servers (name, Tailscale IP, panel port 5090).

## Giving a client a server

1. On the server: create their Linux user and set a password
   (`sudo adduser <name>`), then `sudo bash panel/install-cockpit.sh --users-only`.
2. Tailscale: share the server with them and allow `tcp:5090` (and `tcp:22`)
   in their `group:client-<name>` grant.
3. Console → Admin → the server → enter their Google email and Linux username
   → **Give access**. They can sign in straight away.
