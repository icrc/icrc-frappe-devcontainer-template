# icrc-frappe-devcontainer-template

> Under construction: things can change without notice. Contributions go through pull requests, see [CONTRIBUTING.md](CONTRIBUTING.md).

A template for a Frappe dev container: MariaDB, Redis, a mail catcher, an S3 store, Keycloak and a LiteLLM proxy, with the bench and its apps built from a config file you edit. Based on the [frappe_docker devcontainer example](https://github.com/frappe/frappe_docker/tree/main/devcontainer-example), with the differences listed at the end.

It is made for working with an AI coding agent, [Claude Code](https://docs.anthropic.com/en/docs/claude-code), installed in the container, so the agent runs there rather than on your machine. A default-deny egress firewall decides which hosts the agent, and everything else in the container, can reach, and the agent cannot change it. [Claude Code and egress control](#claude-code-and-egress-control) says what that covers and what it does not.

## Quick start

1. Install Docker (or Podman) and the [Dev Containers extension](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-containers). Create your repository with **Use this template** on GitHub, then open it and **Reopen in Container**. Passwords are generated on first start, so there is nothing to copy or fill in. [Using this template](#using-this-template) lists what to adapt.
2. In the container terminal:

```bash
cd /workspace/development
./install-bench.sh          # bench + the apps in apps.json, a few minutes
./create-site.sh            # dev.localhost, every app installed
./start.sh                  # http://localhost:8000
```

`create-site.sh` prints the Administrator password. Recover it later with `bash .devcontainer/init-env.sh --print`.

| Service | Where |
|---|---|
| Frappe | http://localhost:8000 |
| Realtime | http://localhost:9000 |
| Mail catcher | http://localhost:8025 |
| S3 API | http://localhost:9100, `http://seaweedfs:8333` from inside |
| MariaDB | `localhost:3306`, host `mariadb` from inside |
| Keycloak | http://localhost:8080, `http://keycloak:8080` from inside. Admin `admin`, realm `frappe` with client `frappe` and user `dev` |
| LiteLLM | http://localhost:4000, `http://litellm:4000` from inside. OpenAI-compatible, key `LITELLM_MASTER_KEY` |

## Using this template

**Use this template** on GitHub gives your repository a copy of the files without this one's history. It works as it is, with a bench of Frappe alone; what makes it yours:

| Where | What |
|---|---|
| `development/apps.json` | Your apps. It ships empty; `apps-example.json` has entries to copy, and [Choosing the apps](#choosing-the-apps) the rest |
| `PROJECT_NAME` in `.devcontainer/.env` | The Compose project and the prefix of every volume, so two projects made from this template on one machine never share a database. Written on first start from your repository's name (`icrc-frappe-template` for this one), unless you choose it, see below |
| `.devcontainer/project.env`, from `project.env.example` | The release your production image runs, see [Frappe versions](#frappe-versions), and your internal domains, if you work behind a proxy |
| `.devcontainer/egress-allowlist` | The public hosts your apps reach that the list does not open yet |
| `.github/CODEOWNERS` | Your team, in place of this repository's |
| `README.md` | Your title and introduction. The rest describes the container and stays true |
| `PROJECT.md` | What your project is and its own rules, for coding agents. `AGENTS.md`, which stays as it is, imports it |

Every generated file, `.env` among them, is git-ignored, so none of it reaches your repository.

To choose the project name, export it in the host shell before the first **Reopen in Container**, as you would the proxy, or run `init-env.sh` once on the host:

```bash
export PROJECT_NAME=acme-crm
bash .devcontainer/init-env.sh --project-name acme-crm   # the same, without the export
```

Lower case, digits, `-` and `_`. It is written into `.env` once and read from there on every start. A `PROJECT_NAME` in the shell that contradicts `.env` stops the start with an error, because Compose would take the shell's and open another project's volumes. To rename, edit `.env`; the stack then starts on new, empty volumes and the old ones stay behind.

To keep up with the template, list in `.template-sync`, at your repository's root, every file you changed on purpose, one path or glob per line, and every template file you removed. `development/template-sync.sh` then compares your project with the template on GitHub. It prints the diff of each file that differs, and it checks that each file the two share and `.template-sync` does not list is still identical:

```bash
development/template-sync.sh            # the diffs, then the report
development/template-sync.sh --quiet    # the report only
```

## On the host

The container is the same on every OS. What runs before it is created, `.devcontainer/init-env.sh`, is a bash script that reads `$HOME`, and a proxy has to be set where the container is opened from.

### Windows

Keep the repository inside WSL2 and **Reopen in Container** from there, which is Microsoft's own Dev Containers workflow. Otherwise install [Git for Windows](https://git-scm.com/download/win) with `bash` on `PATH`, which also sets `HOME`. Without either, `init-env.sh` stops and says so.

`init-env.sh` writes the home folder bash sees into `.devcontainer/.env` as `HOST_HOME`, in the form Docker takes, `C:/Users/you` from Git Bash, and the container mounts `~/.config/gh` and `~/.claude` from there. How the editor was started does not matter. A WSL2 checkout uses the home folder of the distribution, and a Windows one `%USERPROFILE%`, so a `gh` login or a Claude Code login made in one is not seen from the other.

### A port already in use

The container publishes the bench's ports 8000-8005 and 9000-9005 as the same ports on the host. When a program on the host already holds one, the start fails with `bind: address already in use`. On Windows the holder can be a service behind the kernel's HTTP server, which `netstat` shows as the System process, PID 4, and only an administrator can stop.

Narrow the range in `.devcontainer/.env`, which `init-env.sh` leaves alone once written, then recreate the container:

```bash
FRAPPE_WEB_PORTS=8000-8004        # default 8000-8005
FRAPPE_REALTIME_PORTS=9000-9004   # default 9000-9005
```

A single port, `8000`, works too. The bench serves on 8000 and 9000, so keep those two in the ranges; the others are for a second bench or site served at the same time.

### Behind a proxy

Export the proxy in the host shell before opening the container:

```bash
export HTTP_PROXY=http://proxy.example.org:8080
export HTTPS_PROXY=http://proxy.example.org:8080
```

Compose passes them to the `frappe` and `litellm` containers, whose `NO_PROXY` is hardcoded to its own service names, so the bench reaches MariaDB, Keycloak or LiteLLM directly. The host's `NO_PROXY` is not copied: a launcher may set it to `*` so that it goes direct itself, which would send every request in the container past the proxy. A project made from this template sets its internal domains in `NO_PROXY_DOMAINS` in `.devcontainer/project.env`, and `init-env.sh` writes them into `.env` on every start, and Compose appends them to both lists. An editor started from a desktop menu may not see the shell's variables; the same two lines, without `export`, in `.devcontainer/.env` are read as a fallback.

The image build does not get the proxy that way. Its `RUN` steps see only the build args the Compose files pass: a launcher such as DevPod builds a Compose service from them alone, and `devcontainer.json` has no say. The proxy the containers use may not even be the right address for the build, as the end of this section says. Without a proxy, `apt-get update` only warns, so the build stops a step later on `E: Unable to locate package` and exit status 100. Give the build its proxy in your own `.devcontainer/docker-compose.local.yml`, which [Your own mounts](#your-own-mounts) describes:

```yaml
services:
  frappe:
    build:
      args:
        HTTP_PROXY: http://proxy.example.org:8080
        HTTPS_PROXY: http://proxy.example.org:8080
        http_proxy: http://proxy.example.org:8080
        https_proxy: http://proxy.example.org:8080
```

apt reads only the lowercase names. Rootless Podman runs the build's steps in the host's network, not in a container's, so the address is the one that works on the host: a proxy on the host's loopback is `http://127.0.0.1:3128` there, even where the containers reach it at `host.containers.internal`, which in the build points to another address of the host. Rebuild the container after a change.

Pulling the base images goes through the Docker daemon, which has its own proxy setting: Docker Desktop's *Resources, Proxies*, or the daemon's `proxies` in `/etc/docker/daemon.json`.

With no proxy, set nothing: every value is empty and every tool connects directly.

### Your own mounts

`.devcontainer/docker-compose.local.yml` is yours: devcontainer.json lists it after `docker-compose.yml`, `init-env.sh` creates it empty when it is missing, and git ignores it. A host folder the container should use without a copy, such as a wiki or another repository, is mounted there under `/workspace/development/mnt`, below the folder the terminal and Claude Code start in, which the sandbox can read and write. The engine creates the empty mount points in your checkout's `development/mnt/`, which git ignores. Add `read_only: true` to a mount the container should only read:

```yaml
services:
  frappe:
    volumes:
      - type: bind
        source: ${HOST_HOME}/projects/my-project.wiki
        target: /workspace/development/mnt/my-project.wiki
```

`HOST_HOME` is the one `init-env.sh` writes into `.env`. Recreate the container after a change.

## Claude Code and egress control

Claude Code is installed when the container is created and runs as the `frappe` user, like the bench. What it can use is what the container holds:

- the repository, mounted at `/workspace`, and the bench and app checkouts under it;
- the host's `~/.claude`, so the login and settings are the ones you have on the host. Plugins are the exception: a volume of this project's own, which `.devcontainer/install-plugins.sh` fills on every start from the marketplaces and plugins your settings declare;
- the credentials the container is given for git: the forwarded ssh agent, the `gh` token in the mounted `~/.config/gh`, and the copies of `~/.gitconfig` and `~/.npmrc`. Wherever those authenticate, the agent can authenticate too. No private ssh key and no other host file enters the container.

What it can reach on the network is decided by the firewall below, and not by the agent. Root applies the rules on every start. The `frappe` user's sudo is cut down to the one script that applies them, so neither the agent nor any other process in the container can flush them. That script reads the proxy and `EGRESS_ALLOW` from the environment the container was started with, never from its caller's, so an agent cannot open a host by setting a variable first. A host the agent needs and the list lacks is a change to a tracked file, `egress-allowlist`, which goes through review, or a decision you take on the host with `EGRESS_ALLOW`.

The firewall limits where traffic goes, not what is sent there. It does not cover:

- **What an allowed host accepts.** GitHub's ranges, PyPI and npm are open for anything, so an agent can push, open a gist or publish a package wherever the credentials above allow. Keep the `gh` token and the registry tokens scoped to what the work needs.
- **DNS.** Port 53 is open to any resolver, which is a channel out for a small amount of data.
- **The proxy.** When one is set it is opened, and what it lets through is its own policy, not this list.
- **What the agent does inside.** It can change any file in the repository and the bench, and run anything the `frappe` user can. Review its changes as you would anyone's; the signed commits and the secret scan below apply to them too.

### Claude Code's sandbox

When your organisation's policy requires it, Claude Code runs each Bash command in a sandbox. The sandbox's network carries only web traffic, through a proxy, so a sandboxed command cannot reach MariaDB or Redis: a bench command fails with `Unknown server host 'mariadb'`.

`.devcontainer/claude-settings.json` holds the settings this container adds to yours, and the `claude` alias in `custom.zsh` loads it with `--settings`. They are not in `~/.claude/settings.json`, because that file is the host's and every container shares it. The file:

- runs `bench` outside the sandbox, so that it reaches the database and Redis. Claude Code still asks before each bench command, unless you allow it in your own settings. Only a bare `bench` command matches: a `bench` chained with `cd`, `&&`, `;` or a pipe stays in the sandbox;
- runs `gh` outside the sandbox too, so that it finds your GitHub login in `~/.config/gh`, which the sandbox cannot read. It acts with that login wherever it allows, and Claude Code asks before each `gh` command as for bench;
- runs `git fetch`, `git pull` and `git commit` outside the sandbox: fetch and pull reach the container's git credential helper on localhost, which the sandbox's private network cannot, and the pre-commit hooks reach GitHub, which pre-commit cannot through the sandbox's proxy. `git push` stays sandboxed. Only a bare command matches;
- lets the sandbox read `~/.bench` and `~/.local/lib`, where bench is installed;
- makes `/workspace`, the whole repository, a working directory. The terminal opens in `development/`, and a policy that blocks reads outside the working directories would otherwise keep Claude from `PROJECT.md`, `AGENTS.md`, `README.md` and `.devcontainer/`. A working directory is writable from the sandbox too;
- denies the sandbox any write to `claude-bash-guard.sh`, so a command Claude runs cannot change the hook that checks it, as Claude Code already denies it its own settings files. A project made from the template changes the guard here, and brings it in with `template-sync.sh`;
- declares a hook, `claude-bash-guard.sh`, which refuses a `cd` or a `bench` chained with other commands, and tells Claude how to run it instead. A `cd` on its own is let through: it is how a session started outside the bench gets into it.

A script in `development/` is not excluded, so one that reaches the database fails when Claude runs it. For `migrate-site.sh`, which only runs `bench migrate`, Claude runs the bench command itself. Run the others yourself, with `!` in Claude Code. A session that is not started from the container's shell, such as one from an IDE extension, does not load the file.

**Your own secrets**, such as the PAT an MCP server reads, go in `~/.claude/.env` on the host, as `export NAME=value` lines, with `chmod 600`, and not in the `env` of `~/.claude/settings.json`, which Claude reads like any other file. `custom.zsh` sources it when it is present, and the shared `~/.claude` brings it into every container. The sandbox refuses to read a `.env` file, so a command Claude runs cannot print it. A variable stays in the environment of every command, though, where `env` shows it. On the host, source the file from your own shell profile.


### Egress firewall

Every start applies a default-deny outbound firewall, `.devcontainer/init-firewall.sh`. It opens the Compose network, GitHub, PyPI, npm and yarn, Claude Code and the VS Code marketplace, which `.devcontainer/egress-allowlist` lists, and the proxy when one is set. It works with a proxy and without one. `init-firewall.sh --help` has the detail.

An internal host, such as a registry named in `~/.npmrc`, is opened with `EGRESS_ALLOW` on the host, set as the proxy is and never in a tracked file:

```bash
export EGRESS_ALLOW=git.example.org,registry.example.org:8443
```

A public host the whole team needs goes in `egress-allowlist`, and takes a rebuild. Names are resolved once, at start, so if a host behind a CDN stops answering after a while, run `sudo /usr/local/bin/init-firewall.sh` again.

`./net-check.sh` checks it all in a few seconds: the proxy, the Compose services, a few allowed hosts, and that anything else is still blocked.

## Agent skills and tools

**Skills.** `development/skills.json` pins each skill repository to a commit, and `get-skills.sh` copies its skills into `.claude/skills` at the repository root on every start, where Claude Code finds them from `development/`. That folder is git-ignored: a skill is installed, never committed, so a repository without a licence can be used but is never shipped. Pinned today:

- [frappe/skills](https://github.com/frappe/skills): Frappe best practices for DocTypes, controllers, APIs, tests and the bench CLI. It has no licence yet. `/deep-app-audit` and `/draft-security-advisory` run only when called.
- [agent-browser](https://github.com/vercel-labs/agent-browser)'s skill, which teaches the agent the tool below.

To move a pin, set its `ref` to a newer commit sha and run `./get-skills.sh`.

**AGENTS.md.** `get-apps.sh` writes one at the bench root, saying what a bench is, and `new-app.sh` writes one into each new app from `development/templates/app-AGENTS.md`. Both end with the [ponytail-lite](https://github.com/ilindaniel/ponytail-lite) rules: the smallest change that works. An existing file is never overwritten, so an app's AGENTS.md is the project's to edit.

**Tools**, in the image:

| Tool | For | Set up |
|---|---|---|
| `gh` | GitHub from the command line | `./gh-login.sh`, once per host |
| `agent-browser` | Browser automation, to test a UI flow | Drives the image's Chromium, through `AGENT_BROWSER_EXECUTABLE_PATH` |
| `frappectl` | Listing, reading and changing documents on a live Frappe site, v16 and later | `FRAPPE_SITE`, `FRAPPE_API_KEY` and `FRAPPE_API_SECRET` exported in the shell, from an API key of a site user: there is no keyring in a container. The agent can do whatever that user can, so give it the roles the work needs |
| `semgrep` | Static analysis, with local rules or a registry ruleset such as `semgrep --config p/python` | Nothing. Metrics are off, so `--config auto`, which needs them, is refused: name the ruleset |

## Frappe versions

Three pins in `.devcontainer/.env`, written once by `init-env.sh`, from `.devcontainer/project.env` when the project has one, else from the template's defaults:

- `FRAPPE_VERSION` (`v16.35.0`), the exact Frappe release `install-bench.sh` installs. Set it to the release your production image uses. Avoid a floating tag such as `v16`, which resolves to the newest v16 at install time.
- `FRAPPE_PYTHON` (`3.14.7`) and `FRAPPE_NODE` (`24.21.0`), the Python and Node [frappe/base](https://hub.docker.com/r/frappe/base/tags) carries at that tag, so the bench runs on the production toolchain: frappe/base is the image a production image runs on, and frappe/build only its build stage, which Frappe publishes for fewer releases. Read them with `docker run --rm --entrypoint sh frappe/base:v16.35.0 -c 'python --version; node --version'`.

The container is [frappe/bench](https://hub.docker.com/r/frappe/bench/tags) at a pinned release, `v5.31.1`, so a rebuild is the same container. Dependabot opens a pull request when Frappe publishes a newer one. Its pyenv must know `FRAPPE_PYTHON`: a release older than that Python fails the build at `pyenv install`. The Dockerfile installs the pinned Python and Node with its pyenv and nvm and makes them the default, so a rebuild never moves the interpreter the bench runs on. The Python and Node frappe/bench ships stay installed next to them.

After changing `FRAPPE_PYTHON`, rebuild the container and recreate the bench's virtualenv on it with `./update-python.sh`. The rebuild removes the Python the virtualenv was made on, so until then every script stops and says so. `update-python.sh` keeps the previous virtualenv in `frappe-bench/archived/envs/` and puts it back if the update fails.

### Moving to another release on the same line

```bash
./switch-version.sh frappe v16.36.0   # checks out, migrates every site, rewrites FRAPPE_VERSION
```

If frappe/base at the new tag has another Python or Node, set `FRAPPE_PYTHON` and `FRAPPE_NODE` to match, rebuild, and run `./update-python.sh`. frappe/base is published a day or so after the release: until it has the tag, keep the pins of its latest tag and check again.

### Testing the next major line

Do it on a second bench next to the first, so the current one stays usable. Every script takes the bench from `BENCH_NAME`, default `frappe-bench`, and `BENCH_PYTHON` picks the Python `install-bench.sh` creates it on.

```bash
BENCH_NAME=frappe-bench-v17 ./install-bench.sh version-17
```

If `frappe/base:version-17` has another Python or Node than the pins, add them for that bench first, until the next rebuild: `pyenv install 3.X.Y`, `nvm install N && nvm use N`, and `BENCH_PYTHON="$(pyenv root)/versions/3.X.Y/bin/python"`. Restore a backup into a site on the new bench, then run `BENCH_NAME=frappe-bench-v17 ./migrate-site.sh`. To move for good, set the three pins to the v17 release, rebuild, and run `./update-python.sh`.

### A bench on the previous major line

frappe/bench also ships the previous Python and Node (3.12 and 22 today):

```bash
nvm use 22
BENCH_NAME=frappe-bench-v15 BENCH_PYTHON=python3.12 ./install-bench.sh version-15
```

Only one bench can serve on port 8000 at a time: `./stop-bench.sh` one before `./start.sh` on the other.

### Checking a bench against a production image

`bench version -f table` lists each app with its version, branch and commit. In a production image only the version is left, because the image build removes every `.git`. The version comes from `__version__` in the app, so it tells two builds apart only when the app bumps it on every release. An app followed at a branch head, such as frappe/telephony at `0.0.1`, reads the same in every build.

The fix belongs in the production image build, not here: stamp the commit into `__version__` before installing the app, as a PEP 440 local label, `0.0.1+g0123abc`. The `-` form (`0.0.1-0123abc`) is not valid PEP 440 and flit, the build backend Frappe apps use, refuses it. Parity is then the version in the image against the version and commit `bench version` shows here.

## Choosing the apps

`development/apps.json` is the list, in the shape `bench` itself uses. The template ships it empty, so the bench holds Frappe alone until you add an entry:

```json
[
  { "url": "https://github.com/frappe/erpnext.git", "branch": "version-16" }
]
```

Add an entry, run `./get-apps.sh`, and only the new app is fetched. `apps-example.json` holds a longer list to copy from.

bench clones one commit deep, which is all a dependency needs. For an app you develop on, add `"history": true` to its entry and the full history is fetched right after the clone, so `git log`, `blame` and a rebase work in `frappe-bench/apps/<name>`. That checkout is a normal git repository on the declared branch: work from there, and `repo-status.sh` shows where each one stands.

To start a new app in a repository that already exists, with at least a first commit:

```bash
./new-app.sh my_app https://github.com/your-org/my_app.git          # commit only
./new-app.sh --push my_app https://tfs.example.org/Coll/Proj/_git/my_app
```

It runs `bench new-app --no-git`, puts the scaffold on `feat/init-my_app` cut from the remote's default branch, keeps any file the repository has that the scaffold does not, and asks before replacing one both have. The result is one commit to merge through a pull request. Then declare the app in `apps.json`, or `apps.local.json` for an internal host.

Nothing in this repository authenticates to a git host, which is what lets the same file reach any of them:

```jsonc
// public, over https
{ "url": "https://github.com/frappe/helpdesk.git", "branch": "v1.22.1" }

// private, authenticated by the gh token; a git@github.com: URL works too
{ "url": "https://github.com/your-org/your_app.git", "branch": "main" }

// an on-premises Azure DevOps collection, using the credentials already in
// the ~/.gitconfig mounted from your host
{ "url": "https://tfs.example.org/YourCollection/Your%20Project/_git/your_app",
  "branch": "main" }
```

A private repository on a public host can go in `apps.json`, provided everyone using this repository can reach it (a clone that fails stops `install-bench.sh`). Keep in `development/apps.local.json`, which `get-apps.sh` reads too and git ignores, what must not be published: an internal host such as an on-premises Azure DevOps, and your personal additions. It is read first, so an entry there for an app `apps.json` also declares, by the same repository name, replaces the shared one: that is how you take an app from your fork or another branch without touching the team's list. Both files matter only when an app is first fetched; `switch-version.sh` moves one already in the bench.

## The scripts

All in `development/`, all with `--help`, all aliased in the shell.

| Script | Alias | Does |
|---|---|---|
| `install-bench.sh` | | Create the bench and install the apps. Run once |
| `get-apps.sh` | `frapps` | Install any app in `apps.json` not yet in the bench, and the pre-commit hooks of every app declared there |
| `new-app.sh` | `frnewapp` | Scaffold an app with `bench new-app` on a feature branch of an existing repository |
| `create-site.sh` | | Create a site and install apps into it |
| `delete-site.sh` | | Drop a site, its database and its files |
| `start.sh` | `frstart` | Run the development server |
| `stop-bench.sh` | `frstop` | Kill every bench process and free the ports |
| `migrate-site.sh` | `frmigrate` | Apply schema changes. Needed after any DocType edit |
| `build.sh` / `watch.sh` | `frbuild` / `frwatch` | Build assets once, or on change |
| `clear-cache.sh` | `frcache` | Clear the cache when the browser shows an old build |
| `console.sh` / `db-console.sh` | `frconsole` / `frdb` | A Python console, or a database shell |
| `switch-version.sh` | `frswitch` | Move an app, frappe included, to another tag or branch and migrate every site |
| `serve-gunicorn.sh` | `frserve` | Serve the bench with gunicorn on port 8001, as a production image does, for a load test |
| `load-test.sh` | `frload` | Run a Locust scenario against the bench and report each request's time and the slow queries. See [Load testing](#load-testing) |
| `update-python.sh` | | Recreate the bench's virtualenv on `FRAPPE_PYTHON`, or another Python, with every app. Needed after a rebuild on another `FRAPPE_PYTHON` |
| `s3-create-buckets.sh`, `s3-list-buckets.sh`, `s3-list-files.sh` | | The local object store |
| `repo-status.sh` | `frstatus`, `git repo-status` | The git state of every app checkout, in one table. `--pull`, or `frpull`, fast-forwards this repository and every app, and says when the dev container has to be rebuilt |
| `pr-sync.sh` | `git pr-sync` | Return an app to its default branch once its PR is merged |
| `gh-login.sh` | | Authenticate `gh`, once per host, with the device flow |
| `get-skills.sh` | | Install the agent skills `skills.json` pins. Runs on every start |
| `template-sync.sh` | | Show how a project made from this template differs from the template on GitHub, and check that every file the two share is identical, unless `.template-sync` lists it as the project's own |

Navigation: `godev`, `gobench`, `goapps`, `gosites`. Log tail: `logs`.

The two git ones are git subcommands as well, completed by `git <TAB>`, so neither has to be remembered as a file name. Under that form the help is `-h`: git answers `--help` with a man page before the script runs.

## Load testing

A load test here cannot tell how many users production holds: Locust, MariaDB, Redis and the bench share one machine. It does two things well. It finds the expensive requests, and it shows whether a branch is slower than the one it leaves, measured on the same data on the same machine.

```bash
./serve-gunicorn.sh                                    # in one terminal: port 8001, 2 workers of 4 threads
./load-test.sh                                         # in another: the default scenario, one user, 2 minutes
./load-test.sh -n develop -u 10 my_scenario            # a baseline, on develop
./load-test.sh -n my-branch -u 10 -b develop my_scenario   # the branch, against it: exit 1 when a request is 20% slower
./load-test.sh -u 1,5,10,20 -t 3m my_scenario          # one run per number of users: where the throughput stops rising
```

Each run prints, for each request, the count, the error rate, p50, p95 and p99 in milliseconds, the requests per second and the response size, then the run's queries over half a second, from MariaDB's slow query log. Each is kept in `development/load-test-results/`, with Locust's HTML report and the commit of every app. What to read:

- **p95 per request**, rather than the average, which hides the slow tail users notice. Look first at what is slow with one user: a load only makes it worse.
- **Errors**, including an answer a scenario rejects although it came with HTTP 200, such as a count that gave up.
- **Throughput against users**: where requests per second stop rising, the server is saturated, and p95 climbs from there.
- **The slow queries**, with the rows each examined: a missing index shows here before it shows anywhere else.

Locust is installed on first use, into a virtualenv on the `~/.cache` volume, from `development/load-test/requirements.txt`, which pins every package with its hashes. A scenario is a locustfile in `development/load-test/` whose users derive from `FrappeUser`, in `frappe_user.py`: it logs in, keeps the CSRF token, and calls a whitelisted method with `self.call()`. `default.py` is the example, on DocTypes every site has. A project adds its own scenarios next to it.

Scenarios log in as Administrator, with `ADMIN_PASSWORD`, unless `LOAD_TEST_USERS` names a file of logins, which share `LOAD_TEST_PASSWORD`. A login that fails stops the run, before the retries lock the account. For a site whose Administrator password is another one, give it without echoing it or keeping it in the history:

```bash
read -rsp 'Password: ' LOAD_TEST_PASSWORD && echo && export LOAD_TEST_PASSWORD
```

Administrator skips every permission check, and so every permission query: for a realistic load, use the users your apps are for. Keep every app on one commit during a run, and restart `serve-gunicorn.sh` after a change, since it loads the code once. Under Claude Code's sandbox, which refuses `localhost`, run `load-test.sh` yourself with `!`.

## Adding a tool

A tool goes in the apt list in `.devcontainer/Dockerfile`, and arrives with the next rebuild. There is no `sudo apt-get` in the container: the `frappe` user's sudo is cut down to the firewall script, so that nothing in the container can take the firewall down.

## Secrets

`.devcontainer/init-env.sh` runs before the container starts and writes `.devcontainer/.env` with a random 32-character value per secret: the database root password, the Frappe Administrator password, the object store keys, the Keycloak admin and test-user password, the Keycloak client secret and the LiteLLM master key. The file is git-ignored, it is never regenerated behind your back, and no default password exists anywhere in this repository.

The model-provider keys LiteLLM needs (`ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, the `AZURE_*` three) are yours: `init-env.sh` leaves them empty in `.env`, and `litellm-config.yaml` says which model uses which. Fill in the ones you use and restart the `litellm` service.

```bash
bash .devcontainer/init-env.sh --print   # show the current values
bash .devcontainer/init-env.sh --force   # rotate them
```

Rotating invalidates the database the old password created. `init-env.sh --help` has the rest.

### Secret scanning

[betterleaks](https://github.com/betterleaks/betterleaks), the successor to gitleaks by the same author, checks every commit twice. In the container, a pre-commit hook scans what is staged and refuses the commit on a finding. On GitHub, the `betterleaks` workflow scans the commits a pull request adds, so a commit made with `--no-verify` or outside the container is still caught. Both cover this repository only, not the app checkouts under `frappe-bench/apps/`. An app that ships its own `.pre-commit-config.yaml`, with betterleaks in it or not, gets those hooks installed by `get-apps.sh`, which also wires them into an app cloned before.

The hook is installed when the container is created. In a container created before it existed, run `pre-commit install` once. A false positive is silenced with a `betterleaks:allow` comment on the line, which a reviewer then sees; `gitleaks:allow` is still honoured. A false positive already committed, which no comment can reach, is listed by fingerprint in `.betterleaksignore`.

The workflow blocks a merge only once `betterleaks` is a required status check in the branch ruleset of `main`.

## Git and GitHub

- **gh** and **git to GitHub** share one OAuth token. Run `./gh-login.sh` once and approve the code in a browser; the token lands in the host's mounted `~/.config/gh`, so it survives every rebuild.
- **git to GitHub** goes over https, through the proxy, with gh as its credential helper, since a corporate proxy does not relay ssh on port 22. `git@github.com:` and `ssh://git@github.com/` remotes are rewritten to `https://github.com/`, so existing clones keep working.
- **git to any other host** over ssh, and commit signing, use the key from your host's agent, which the editor forwards in. No private key is copied in and only the public `allowed_signers` list reaches `~/.ssh`. The only prerequisite is on the host: an agent running with your key loaded (`ssh-add`) before you reopen in the container.
- **git config** is the host's `~/.gitconfig`, copied into `.devcontainer/` by `init-env.sh` on every start and included by the container's own `~/.gitconfig`. A change made on the host arrives at the next start. `git config --global` inside the container writes the container's file and never touches the host's. The copy is git-ignored, and can hold whatever credential your host config holds.
- **npm config** is the host's `~/.npmrc`, copied the same way and mounted read-only as the container's `~/.npmrc`, so a private registry and its token work for npm and yarn in the bench. Any `prefix` line is left out, since nvm refuses to run under one. Change it on the host; it arrives at the next start. With no host `~/.npmrc`, npm uses the public registry.

At start, `post-start.sh` clones plugins and skills with gh as the only credential helper, since the helper an editor forwards can fail, hang or abort the start when asked before the editor is attached. A marketplace on another host that needs your host's credential helper is skipped with a warning: run `bash /workspace/.devcontainer/install-plugins.sh` from a terminal once attached, where the editor forwards that helper.

A host `~/.gitconfig` rule that rewrites `https://github.com/` to ssh, as `insteadOf` or `pushInsteadOf`, wins over the container's rewrite and sends git back to port 22. Remove it, or the clone or push fails in the container.

Check with `gh auth status` and `git ls-remote https://github.com/cli/cli HEAD`. If git asks for a password, gh is not logged in. For signing, confirm the agent arrived: `SSH_AUTH_SOCK` must be set and `ssh-add -L` must list your key.

## Commits must be signed

Every commit here carries a verified signature. An unsigned commit is rejected at review, because a signature ties a change to a person rather than to a `user.email` string anyone can set.

We sign with SSH, so the key you push with is the key you sign with.

```bash
ssh-keygen -t ed25519 -a 100 -C "you@yourmail.com"      # if you have no key
git config --global gpg.format ssh
git config --global user.signingkey ~/.ssh/id_ed25519.pub
git config --global commit.gpgsign true
```

Then add the **public** key at [Settings, SSH and GPG keys](https://github.com/settings/keys) **twice**: once as an *Authentication Key*, once as a *Signing Key*. They are separate entries, and only the second produces the Verified badge.

In a dev container, forward the agent rather than mounting `~/.ssh`, and point at the key itself so no file is needed:

```bash
git config user.signingkey "key::$(ssh-add -L | head -1)"
```

To check signatures locally, as `git log --show-signature` does, git needs the list of keys you trust. On the host:

```bash
echo "you@yourmail.com $(cat ~/.ssh/id_ed25519.pub)" >>~/.ssh/allowed_signers
git config --global gpg.ssh.allowedSignersFile '~/.ssh/allowed_signers'
```

Keep the single quotes: git expands the `~` on each machine, so the same setting finds the file on the host and in the container, where `init-env.sh` copies it on every start. It changes nothing about signing or about GitHub's Verified badge, only what a local check reports.

### Documentation

- [About commit signature verification](https://docs.github.com/en/authentication/managing-commit-signature-verification/about-commit-signature-verification)
- [Telling Git about your signing key](https://docs.github.com/en/authentication/managing-commit-signature-verification/telling-git-about-your-signing-key#telling-git-about-your-ssh-key)
- [Adding a new SSH key to your GitHub account](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/adding-a-new-ssh-key-to-your-github-account)

## herdr (optional)

[herdr](https://herdr.dev) shows whether the agent in each pane is working or waiting by watching the pane, which needs nothing from the container. Its Claude Code hook also reports the session id to herdr over a control socket, which the container reaches through the host's `~/.config/herdr`, mounted at `~/.herdr-host`. A host without that folder gets an empty one in its place, `.devcontainer/.herdr.host`, and nothing is created in its home folder. If you install herdr after the container was created, rebuild it so the real folder is mounted.

To opt in, run `herdr integration install claude` on the host, then open a shell in the container from a herdr pane with these three variables set, for instance with `docker exec` (`podman exec` takes the same flags):

```bash
docker exec -it -u frappe -w /workspace/development \
  -e HERDR_ENV=1 \
  -e HERDR_SOCKET_PATH=/home/frappe/.herdr-host/herdr.sock \
  -e HERDR_PANE_ID="$HERDR_PANE_ID" \
  <frappe container> zsh
```

Without those variables the hook exits and nothing changes. `herdr integration install` writes the hook's absolute host path into `~/.claude/settings.json`, which does not exist in the container: change it to `bash "$HOME/.claude/hooks/herdr-agent-state.sh" session`, and again after a herdr update.

Linux hosts only: a unix socket does not cross the VM of Docker Desktop on macOS or Windows.

## Divergence from upstream

Kept from [frappe_docker](https://github.com/frappe/frappe_docker/tree/main/devcontainer-example): the Compose-backed container, the `frappe` service and user, the workspace mounted with the bench one level inside it, and the port ranges.

| | Upstream | Here |
|---|---|---|
| Distribution | A folder inside frappe_docker, copied by hand | A GitHub template repository; `PROJECT_NAME` keeps each copy's containers and volumes apart |
| Image | `frappe/bench:latest`, used as is | `frappe/bench` pinned to a release, plus GitHub's host keys, zsh, `micro`, `gh`, `lazygit`, `jq`, `bat`, `fzf`, `rg`, `fd`, `tree`, `ast-grep`, `chromium`, `agent-browser`, `frappectl`, `semgrep`, and `bubblewrap` and `socat` for the Claude Code sandbox. Every other image pinned to a release too |
| Passwords | `123`, hardcoded in three places | Generated per install into `.env` |
| Apps | `installer.py`, honoured only at `bench init` | `apps.json` + `get-apps.sh`, which works on an existing bench |
| Site | `installer.py` | `create-site.sh`, with an explicit app list |
| Bench lifecycle | Nothing | The table above |
| Services | MariaDB, Redis. Mailpit and Postgres commented out | MariaDB, Redis, Mailpit, S3, Keycloak with a dev realm imported, LiteLLM. Postgres dropped |
| Credentials | Host `~/.ssh` bind-mounted | Host `~/.gitconfig`, `~/.ssh/allowed_signers` and `~/.npmrc` copied in on every start, `~/.config/gh` mounted and serving git to GitHub over https, ssh to other hosts through the forwarded agent |
| Proxy | Nothing | Host `HTTP_PROXY` and `HTTPS_PROXY` passed to the containers, `NO_PROXY` hardcoded to the services, empty when unset; the build's proxy comes from `devcontainer.json` |
| Egress | Open, and the `frappe` user has full sudo | Default-deny firewall at every start, with or without a proxy; sudo cut down to the firewall script |
| Windows | Nothing | `init-env.sh` runs under WSL2 or Git Bash and writes the host's home folder into `.env`, so no mount depends on the editor's environment |
| Repository work | Nothing | `gh`, `repo-status.sh`, `pr-sync.sh` |
| Load testing | Nothing | `serve-gunicorn.sh` and `load-test.sh`, Locust installed on first use with hashes, and MariaDB's slow query log on, into a table |
| Claude Code | Nothing | Installed, with the host `~/.claude` shared, and behind the egress firewall. Skills pinned in `skills.json`, and an AGENTS.md written into the bench and each new app |

## Licence

Copyright (c) 2026 International Committee of the Red Cross (ICRC), portions Copyright (c) 2017 Frappe Technologies Pvt. Ltd.

BSD 3-Clause License. See [LICENSE](LICENSE). A project made from this template may license its copy as it chooses, provided it keeps both notices.

Portions derived from [frappe_docker](https://github.com/frappe/frappe_docker), Copyright (c) 2017 Frappe Technologies Pvt. Ltd., under the MIT licence. See [LICENSES/MIT-frappe_docker.txt](LICENSES/MIT-frappe_docker.txt).

`development/templates/ponytail-lite.md` is [ponytail-lite](https://github.com/ilindaniel/ponytail-lite), Copyright (c) 2026 DietrichGebert and Daniel Ilin, under the MIT licence. See [LICENSES/MIT-ponytail-lite.txt](LICENSES/MIT-ponytail-lite.txt). Every AGENTS.md written from it carries that notice.
