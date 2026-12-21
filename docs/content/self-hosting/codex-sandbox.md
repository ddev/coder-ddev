# Codex sandbox

Codex runs each command in a [bubblewrap](https://github.com/containers/bubblewrap) sandbox unless it is told not to. The workspace image includes `bubblewrap`, but on Ubuntu 24.04 hosts the sandbox still fails inside a Sysbox workspace:

```text
bwrap: loopback: Failed RTM_NEWADDR: Operation not permitted
```

The host's `kernel.apparmor_restrict_unprivileged_userns = 1` blocks the user namespace bubblewrap needs, and nothing inside the workspace can change that. This is why Freeform's **Codex: dangerously skip permissions** switch is on by default: the workspace container is the isolation boundary instead.

If you want Codex's sandbox to work, an administrator can install the bubblewrap AppArmor profile from OpenAI's [sandbox prerequisites](https://developers.openai.com/codex/concepts/sandboxing#prerequisites) on each Docker host. This has not been tested on coder.ddev.com. Don't disable AppArmor or change the user-namespace sysctl globally to work around it, since that affects every workspace on the host.

To check from a workspace, with the switch off:

```bash
codex sandbox -- /usr/bin/true
```
