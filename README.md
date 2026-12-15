# Discord reader MCP server (Hetzner VPS)

## 1. Make the bot
1. Go to https://discord.com/developers/applications and choose New Application.
2. Bot tab: turn on **Message Content Intent**, then Reset Token and copy it.
3. OAuth2 > URL Generator: scope `bot`; permissions View Channels and Read Message History only.
4. Open the generated URL and add the bot to each server (repeat per server).
   You need Manage Server there; otherwise send the URL to an admin. For private channels, add the bot to each one.
5. In Discord, turn on Settings > Advanced > Developer Mode. Right-click each server name > Copy Server ID.
   To limit reading to certain channels, also copy those channel IDs.

## 2. Point a name at the VPS
Add a DNS A record such as `mcp.yourdomain.com` with the VPS's IPv4 address.
No domain? Use `1-2-3-4.sslip.io`, replacing 1-2-3-4 with the VPS address.

Allow inbound TCP 80 and 443 in the Hetzner firewall and any firewall on the server.

## 3. Install on the VPS
SSH into the VPS, then:

    git clone https://github.com/YOUR_USER/discord-todo-mcp.git
    cd discord-todo-mcp
    sudo ./install.sh

(No GitHub? Copy the folder over with scp and run the same script.)

The script installs Docker if you agree, refuses to continue if something else uses ports 80 or 443,
asks for your bot token and server IDs (hidden input), creates a random access key, starts the
server, and prints the connector settings. Run it again to update; keep the existing `.env` when asked.

Hetzner firewall: allow inbound TCP 80 and 443 in the Hetzner console.
Hostname: press Enter to use the suggested `1-2-3-4.sslip.io`, or enter your own domain.

## 4. Add it to Claude
Customize > Connectors > Add custom connector.
- URL: `https://YOUR_PUBLIC_HOST/mcp`
- Authentication: No sign in
- Request headers: name `authorization`, value `Bearer YOUR_MCP_API_KEY`

Then ask Duet, with your Discord username filled in:

> Every morning, read the last 48 hours of my Discord. My username is ___. List what I've been
> asked to do or said I would do, with who and where. Keep a running list, and drop items once
> the conversation shows they're done or I tell you.

## Notes
- The server only sends GET requests to Discord, so it can't post, react or edit.
- It reads text channels and active threads. Archived threads are not read.
- To keep the bot out of a channel, remove its View Channel permission there.
