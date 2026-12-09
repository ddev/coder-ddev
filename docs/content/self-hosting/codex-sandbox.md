# Codex sandbox prerequisites

Freeform installs Ubuntu's `bubblewrap` package when Codex is selected, using the registry module's pre-install hook. This runs on workspace starts, including when a recreated container uses an older base image. No image release is required for this template-level dependency. When the default-off skip-permissions switch remains off, the post-install hook checks the sandbox without sending a model prompt or changing the user's Codex configuration. With the switch on, the terminal launcher uses workspace isolation, the template supplies system permission defaults inside the workspace, and the probe is explicitly skipped. Desktop-created chats can inherit those defaults, subject to client and user overrides; verify their effective permissions. See [Codex permission modes](../freeform/codex-desktop.md#permission-modes).

AppArmor policy and namespace restrictions are enforced by the **Coder Docker host's kernel**, shared by its Sysbox workspaces. Installing packages inside a workspace does not necessarily load a host policy. The template must not disable AppArmor, change shared-host sysctls or mount host security interfaces to fix an individual workspace.

## Ubuntu host profile

OpenAI documents a targeted bubblewrap profile for Ubuntu 24.04 in its [sandbox prerequisites](https://developers.openai.com/codex/concepts/sandboxing#prerequisites). On a host affected by the unprivileged user-namespace restriction, an administrator should inspect existing profiles and audit denials before installing or replacing a policy. Apply the profile on the Docker host, not in the workspace terminal.

A guarded helper is included at `scripts/codex-bwrap-host-setup.sh` in the repository. Copy it to the Docker host and run it there with `sudo bash codex-bwrap-host-setup.sh`. It requires Ubuntu 24.04 and a writable host AppArmor policy interface, refuses container execution, validates the distribution profile, and refuses to replace a different existing profile. It does not change global sysctls. The helper has been syntax-checked, but host execution remains unverified.

The equivalent documented package/profile setup is:

```bash
sudo apt-get update
sudo apt-get install apparmor-profiles apparmor-utils
sudo install -m 0644 \
  /usr/share/apparmor/extra-profiles/bwrap-userns-restrict \
  /etc/apparmor.d/bwrap-userns-restrict
sudo apparmor_parser -r /etc/apparmor.d/bwrap-userns-restrict
```

Preserve any existing locally customized profile before replacing it. The profile must be available in the host's package version, and its executable attachment must apply to the workspace's `/usr/bin/bwrap`. Sysbox and AppArmor versions can affect confinement and profile attachment; loading the profile is not proof that it fixes a container. Verify from a workspace as its normal `coder` user:

```bash
bwrap --version
codex sandbox -- /usr/bin/true
```

The second command must exit successfully. If it still fails, inspect the host's AppArmor audit log at that time to identify the denying profile and capability. Choosing the explicit full-access mode uses workspace isolation instead; it does not establish that Codex sandboxing works. Keep global unprivileged-user-namespace restrictions unchanged when applying this targeted profile. Host policy changes require administrator review because they can affect other workspaces.

## What has been tested

In a user-created Ubuntu 24.04 Sysbox workspace, installing bubblewrap removed the missing-package condition but the sandbox probe still failed with `Failed RTM_NEWADDR: Operation not permitted`. The workspace reported an enabled unprivileged-user-namespace restriction, and did not expose a loaded AppArmor profile interface. Desktop SSH access worked independently of that failure. The host profile remedy above is documented by OpenAI but has not yet been verified on this deployment.
