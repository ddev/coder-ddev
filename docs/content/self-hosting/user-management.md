# User Management

Coder manages accounts, roles and tokens; the templates add nothing of their own. This page covers what matters when you run the templates for other people: who can sign up, which roles to give, tokens for automation, and removing users. For everything else, see [Coder's user management docs](https://coder.com/docs/admin/users).

## Roles

Coder's built-in site roles:

| Role               | Can                                                                 | Give it to                                    |
| ------------------ | ------------------------------------------------------------------- | --------------------------------------------- |
| **Owner**          | Everything, including every user's workspaces and server settings   | Server administrators, the idle cleanup account |
| **Template Admin** | Push and edit templates, and see all workspaces                      | People and CI accounts that push templates    |
| **User Admin**     | Create, suspend and delete users, and change their roles            | People who handle accounts but not templates  |
| **Auditor**        | Read the audit log                                                  | People who review activity                    |
| **Member**         | Create and use their own workspaces                                 | Everyone; all users have it                   |

```bash
coder users list
coder users show alice
coder users edit-roles alice --roles template-admin --yes
```

`--roles` replaces the user's whole set of site roles, so list every role they should keep.

!!! warning "Template Admin is host access"
    A template's Terraform runs on the Coder server's provisioner. The coder-ddev templates use this to run `sudo coder-delete-workspace-dir` on the host when a workspace is deleted, and any template can run other commands there. Give Template Admin only to people you would trust with the server.

See [Coder's roles documentation](https://coder.com/docs/admin/users/groups-roles) for the exact permissions.

## Who can sign up

Coder can create accounts automatically when someone first signs in with GitHub or an OIDC provider. With GitHub, you can restrict sign-up to members of particular GitHub organizations. [Server setup](server-setup.md) shows the full configuration; the relevant settings in `/etc/coder.d/coder.env` are:

```bash
CODER_OAUTH2_GITHUB_CLIENT_ID=your-client-id
CODER_OAUTH2_GITHUB_CLIENT_SECRET=your-client-secret
CODER_OAUTH2_GITHUB_ALLOW_SIGNUPS=true
CODER_OAUTH2_GITHUB_ALLOWED_ORGS=my-company,my-access-list
```

- Coder asks for GitHub's `read:org` scope when someone signs in, so it can see private organization membership. Members don't have to make their membership public.
- Changing the organization list needs a Coder restart. Changing who is in those organizations doesn't, so a GitHub organization used only as an access list is the easiest way to let individuals in.
- Don't turn on `CODER_OAUTH2_GITHUB_DEVICE_FLOW` together with `CODER_OAUTH2_GITHUB_ALLOWED_ORGS`. Device flow doesn't request `read:org`, so the membership check fails.
- Accounts created before you restrict sign-up stay active.

New accounts get the Member role and can use every template.

### Access on coder.ddev.com

coder.ddev.com lets in members of the `ddev` GitHub organization, of the `coder-ddev-com` organization, and of the organizations of DDEV sponsors at $100 a month or more. The list is `access/allowed-orgs.txt` in the [coder-ddev repository](https://github.com/ddev/coder-ddev), and [Server setup](server-setup.md#access-policy-on-coderddevcom) explains how to change it.

`coder-ddev-com` is the access list for individuals. To let someone in:

1. On GitHub, open the [coder-ddev-com people page](https://github.com/orgs/coder-ddev-com/people) and click **Invite member**.
2. Enter their GitHub username and send the invitation.
3. Once they accept, they can sign in at coder.ddev.com with GitHub.

### Password accounts

For someone who can't sign in with GitHub, create a password account:

```bash
coder users create --username alice --email alice@example.com --login-type password
```

Without `--password`, the CLI generates a password and prints it for you to pass on. You can also create the account on the dashboard's **Users** page. The user then signs in with their email and password.

!!! warning
    Leave password sign-in enabled (don't set `CODER_DISABLE_PASSWORD_AUTH=true`) as long as you have password accounts, or those users can't sign in.

### When someone can't sign in with GitHub

- Check that they are a member of one of the allowed organizations, and that they accepted the invitation.
- If Coder says sign-ups are disabled, check `CODER_OAUTH2_GITHUB_ALLOW_SIGNUPS` and the sign-up setting in the dashboard's admin settings, then restart Coder.
- A GitHub organization can restrict third-party OAuth app access. Then Coder can't see membership of that organization until an organization owner approves your OAuth app.

## Templates, organizations and limits

- **Template access:** every user can create workspaces from every template. Restricting a template to some users or groups, multiple organizations and workspace quotas need a [Coder Premium](https://coder.com/pricing) license. The templates work in any organization; push them there with `coder templates push --org <name>`.
- **CPU and memory:** `cpu` and `memory` are template variables, so they apply to every workspace of a template and users can't change them. See [Template variables](overview.md#template-variables).
- **Disk:** the templates set no disk limit. All workspaces share the host's `/coder-workspaces` directory and Docker data disk, so one large workspace can fill it. [Idle workspace cleanup](operations-guide.md#automated-idle-workspace-cleanup) is the main control; [Disk space](operations-guide.md#disk-space) shows how to find large workspaces.

## Git SSH keys

Coder generates an SSH key pair for each user, and Git in every workspace uses it through Coder's GitSSH wrapper: the startup script sets `GIT_SSH_COMMAND` to `coder gitssh`. Users add the public key to GitHub, GitLab or drupal.org themselves; there is nothing to set up on the server. Users find the key on their account's **SSH keys** page or with `coder publickey`, and can regenerate it there. See [Git and SSH keys](../workspaces/editors-and-ssh.md#git-and-ssh-keys).

When someone leaves, their Coder public key stays on their Git hosts until they remove it there.

## API tokens

Tokens have the permissions of the user they belong to, so an Owner's token can do anything. Users create their own tokens for scripts (see [Tokens for scripts](../workspaces/coder-cli.md#tokens-for-scripts)). Owners can also create tokens for other users and see every token:

```bash
coder tokens create --user ci-bot --name staging-ci --lifetime 720h
coder tokens list -a
coder tokens remove <name-or-id>
```

- `CODER_MAX_TOKEN_LIFETIME` caps token lifetimes for ordinary users, and `CODER_MAX_ADMIN_TOKEN_LIFETIME` (one week by default) for Owners and other admin roles. A long-lived token for an admin account, such as the idle cleanup's, needs the second one raised; see [Idle workspace cleanup](operations-guide.md#automated-idle-workspace-cleanup).
- For automation, create a separate account rather than using a person's token, so its actions are attributed to it in the audit log and keep working when that person leaves. Coder has deprecated `--login-type none` in favour of `--service-account`, so give the account a random password that nobody keeps instead. See [Create the `workspace-janitor` account and token](server-setup.md#create-the-workspace-janitor-account-and-token) for the commands.
- Give automation the smallest role that works. The CI account on staging-coder.ddev.com has Template Admin; the idle cleanup account needs Owner, because no smaller built-in role can delete other users' workspaces.

## Workspace sharing

Users can share a workspace with other users with the **Share** button or `coder sharing add <workspace> --user <username>:<role>`. The templates also have a parameter that makes the workspace's DDEV sites public: **Public Sharing** in `freeform`, and the matching switch in `drupal-core` and `drupal-contrib`. See [Sharing your site](../freeform/sharing.md).

## Removing users

To keep someone's account and data but stop them signing in, suspend them. Suspending also stops their running workspaces:

```bash
coder users suspend alice
coder users activate alice      # undo; their workspaces don't start again by themselves
```

To remove them completely:

1. List their workspaces:

    ```bash
    coder list -a --search "owner:alice"
    ```

2. If anything needs keeping, copy it first (see [Workspace data](operations-guide.md#workspace-data)). Each workspace's home directory is `/coder-workspaces/alice-<workspace>` on the host.
3. Delete their workspaces. `coder delete` takes one workspace at a time:

    ```bash
    for ws in $(coder list -a --search "owner:alice" -o json | jq -r '.[] | "\(.owner_name)/\(.name)"'); do
      coder delete "$ws" --yes
    done
    ```

4. Delete the account:

    ```bash
    coder users delete alice
    ```

Deleting a workspace removes its home directory and Docker volumes for good.
