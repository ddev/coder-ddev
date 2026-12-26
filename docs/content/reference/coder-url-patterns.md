# URL and Routing Patterns

How Coder builds workspace URLs, which environment variables a workspace has, and how the templates route those URLs to DDEV projects. Read this when you configure a dev server, a proxy or a script that needs to know its public URL. For everyday use, [Multiple projects](../freeform/multiple-projects.md#how-it-works) has the short version.

## App URLs

Each app button on the workspace page (a project's site, Mailpit, xhgui, VS Code) has its own subdomain:

```text
https://<slug>--<workspace>--<owner>.coder.ddev.com/
```

| Part        | Example              | Where it comes from                                         |
| ----------- | -------------------- | ----------------------------------------------------------- |
| `slug`      | `blog`, `mailpit-blog`, `drupal-site` | The app's `slug` in the template              |
| `workspace` | `agency`             | The workspace name (`CODER_WORKSPACE_NAME`)                 |
| `owner`     | `jdoe`               | Your Coder username, not your display name (`CODER_WORKSPACE_OWNER_NAME`) |

The slugs the templates use:

| Template       | Site                | Mailpit           | xhgui           |
| -------------- | ------------------- | ----------------- | --------------- |
| freeform       | `<project>`         | `mailpit-<project>` | `xhgui-<project>` |
| drupal-core    | `drupal-site`       | `mailpit`         |                 |
| drupal-contrib | `drupal-site`       | `mailpit`         |                 |

For example, the freeform project `blog` in workspace `agency` owned by `jdoe` is at `https://blog--agency--jdoe.coder.ddev.com/`.

Coder terminates TLS and sends the request on to the workspace over plain HTTP. Only you can open app URLs unless the app is shared; the **Public Sharing** setting makes the site apps public, and Mailpit and xhgui always stay private. Coder's [wildcard access URL documentation](https://coder.com/docs/admin/networking/wildcard-access-url) describes the format.

## Port URLs

Any port listening in the workspace can be opened from the workspace page with the **Ports** button, without a template app. Port URLs include the agent name, which is `main` in all of these templates:

```text
https://<port>--main--<workspace>--<owner>.coder.ddev.com/
```

For example, port 5173 in workspace `agency` is at `https://5173--main--agency--jdoe.coder.ddev.com/`. Add `s` after the port number (`5173s--main--...`) when the service in the workspace itself speaks HTTPS.

DDEV add-on services with a web interface get URLs of this form; `ddev launch` lists them after `ddev coder-setup`. They're private unless you share the port from the **Ports** menu.

!!! note "63-character limit"
    Each part of a hostname between dots can be at most 63 characters. A long workspace name and username together can push a URL past the limit, and then that URL doesn't work. Pick a shorter workspace name if this happens. Port forwarding from the CLI isn't affected.

See Coder's [port forwarding documentation](https://coder.com/docs/admin/networking/port-forwarding).

## Forwarding to your computer

The Coder CLI can make a workspace port available as `localhost` on your computer. No coder.ddev.com URL is involved:

```bash
coder port-forward agency --tcp 8080:80           # localhost:8080 → workspace port 80
coder port-forward agency --tcp 3000,9990-9999    # several ports and ranges
```

After `coder config-ssh`, plain SSH forwarding works too, with `<workspace>.coder` as the host:

```bash
ssh -L 8080:localhost:80 agency.coder
```

See [Using the Coder CLI](../workspaces/coder-cli.md#forward-ports-to-your-computer).

## How requests reach a DDEV project

In a freeform workspace, every project's site and Mailpit and xhgui apps point at DDEV's router inside the workspace. Coder passes the original hostname along, and the router picks the project by that hostname:

1. `ddev coder-setup` adds `.ddev/config.coder.yaml` to the project. It contains a post-start hook that runs `ddev coder-routes`.
2. On every `ddev start`, `ddev coder-routes` writes Traefik rules that match the project's `coder.ddev.com` hostnames and send them to the project's web, Mailpit and xhgui containers.
3. The rules also set `X-Forwarded-Proto: https`, `X-Forwarded-Ssl: on` and `X-Forwarded-Port: 443`. Without them, applications would see the plain-HTTP hop from Coder and build `http://` links, which breaks things such as the TYPO3 backend and Vite dev servers.

A project whose name isn't registered has no app for the router to serve. `ddev coder-setup` sets a fixed `host_webserver_port` for it, and its [port URL](#port-urls) goes straight to the web container. Coder sets `X-Forwarded-Proto: https` on those requests itself.

The drupal-core and drupal-contrib templates have one project each and route to it directly.

## Environment variables

These are set in the workspace. `ddev coder-setup` also passes them into the project's web container, so a dev server running there can build its public URL.

| Variable                      | Example                                          | Notes |
| ----------------------------- | ------------------------------------------------ | ----- |
| `CODER`                       | `true`                                           | Set in every Coder workspace |
| `CODER_WORKSPACE_NAME`        | `agency`                                         | |
| `CODER_WORKSPACE_OWNER_NAME`  | `jdoe`                                           | Coder username |
| `CODER_WORKSPACE_AGENT_NAME`  | `main`                                           | |
| `CODER_AGENT_URL`             | `https://coder.ddev.com/`                        | The Coder server, not the wildcard domain |
| `VSCODE_PROXY_URI`            | `https://{{port}}--main--agency--jdoe.coder.ddev.com` | Port URL template; replace `{{port}}` with a port number |

The wildcard domain (`coder.ddev.com`) isn't set as a variable of its own. Take it from `VSCODE_PROXY_URI`, then build any app URL:

```bash
DOMAIN=$(echo "$VSCODE_PROXY_URI" | sed -E 's|https?://[^.]+\.([^/]+).*|\1|')
echo "https://my-app--${CODER_WORKSPACE_NAME}--${CODER_WORKSPACE_OWNER_NAME}.${DOMAIN}"
```

Running your own Coder server? The server needs a wildcard access URL and a wildcard TLS certificate for these URLs to work; see [Server setup](../self-hosting/server-setup.md).
