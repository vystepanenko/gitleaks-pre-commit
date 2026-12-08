# gitleaks-pre-commit

A git `pre-commit` hook that scans the staged changes for secrets with
[gitleaks](https://github.com/gitleaks/gitleaks) and rejects the commit when a secret is found.

- one-line install: `curl ... | sh`
- gitleaks is downloaded automatically for your OS and CPU on first use (no sudo, checksum
  verified)
- switched on and off with `git config gitleaks.enable`
- catches Telegram bot tokens even without the word "telegram" next to them
  (`TELE_TOKEN=...`, `NewBot("...")`, `https://api.telegram.org/bot<token>/...`)

Written in POSIX `sh`: works on Linux, macOS and Windows (Git for Windows / Git Bash).

## Requirements

- `git` 2.18 or newer
- `curl` or `wget`
- `tar` (Linux, macOS) or `unzip` (Windows; ships with Git for Windows)
- `sha256sum` or `shasum`

## Install

Run inside the git repository you want to protect:

```sh
curl -sSfL https://raw.githubusercontent.com/vystepanenko/gitleaks-pre-commit/main/install.sh | sh
```

With `wget`:

```sh
wget -qO- https://raw.githubusercontent.com/vystepanenko/gitleaks-pre-commit/main/install.sh | sh
```

The installer:

1. puts the hook into the repository's hooks directory (`.git/hooks/pre-commit`, or the
   directory set in `core.hooksPath`);
2. enables it: `git config gitleaks.enable true`;
3. downloads gitleaks right away, so the first commit does not wait for it.

If the repository already has a different `pre-commit` hook, the installer stops and changes
nothing. To replace it (the old hook is kept as `pre-commit.bak`):

```sh
curl -sSfL https://raw.githubusercontent.com/vystepanenko/gitleaks-pre-commit/main/install.sh | sh -s -- --force
```

From a clone of this repository:

```sh
git clone https://github.com/vystepanenko/gitleaks-pre-commit.git
cd /path/to/your/repo
sh /path/to/gitleaks-pre-commit/install.sh
```

Piping a script from the internet into `sh` runs it with your user's rights: read
[`install.sh`](install.sh) first if you have not seen it.

## Enable / disable

The hook only scans when `gitleaks.enable` is `true`:

```sh
git config gitleaks.enable true      # this repository (the installer does this)
git config gitleaks.enable false     # switch the check off in this repository
git config --global gitleaks.enable true   # default for all your repositories
```

A repository setting overrides the global one. When the check is off the hook prints one
line and lets the commit through.

## Example: Telegram bot token

```sh
$ echo "TELE_TOKEN=1234567890:A$(head -c 64 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 34)" > .env
$ git add .env
$ git commit -m "add bot config"
Finding:     =REDACTED
Secret:      REDACTED
RuleID:      telegram-bot-token-bare
Entropy:     5.028891
File:        .env
Line:        1
Fingerprint: .env:telegram-bot-token-bare:1

8:07PM INF 0 commits scanned.
8:07PM INF scanned ~58 bytes (58 bytes) in 73.1ms
8:07PM WRN leaks found: 1
gitleaks-pre-commit: secrets found in the staged changes, commit rejected.
gitleaks-pre-commit:   remove the secret and stage the file again, or unstage it:  git reset -- <file>
gitleaks-pre-commit:   false positive: add a 'gitleaks:allow' comment to the line, or the
gitleaks-pre-commit:                   finding's fingerprint to .gitleaksignore
gitleaks-pre-commit:   bypass (not recommended):  git commit --no-verify
$ echo $?
1
```

The commit is not created. Secrets are redacted in the output.

## What is detected

All [default gitleaks rules](https://github.com/gitleaks/gitleaks/tree/master/cmd/generate/config/rules)
(cloud keys, private keys, API tokens, ...), plus one extra rule from this hook:
`telegram-bot-token-bare`. The default Telegram rule only fires when the word "telegram"
stands next to the token; the extra rule catches the token on its own.

If the repository has its own `.gitleaks.toml` (or `GITLEAKS_CONFIG` /
`GITLEAKS_CONFIG_TOML` is set), that configuration is used instead and the extra rule is not
added. To keep it, copy the rule from the [`pre-commit`](pre-commit) script into your config.

Only the staged changes are scanned, not the history. gitleaks reads them through
`git diff`, so it sees what `git diff --staged` shows:

- binary files and archives are not scanned;
- neither are files that `.gitattributes` (or `.git/info/attributes`) marks as `binary` or
  `-diff`; for files with a `diff=<driver>` that has a `textconv`, the converted text is
  scanned, not the file itself.

## False positives and bypass

- add a `gitleaks:allow` comment to the line:
  `example_key = "not-a-secret" # gitleaks:allow`
- or add the finding's `Fingerprint` (from the output) to a `.gitleaksignore` file in the
  repository root
- skip the hook for one commit (not recommended): `git commit --no-verify`

## Where gitleaks is installed

gitleaks (pinned version, currently 8.30.1) is downloaded from its
[GitHub releases](https://github.com/gitleaks/gitleaks/releases), checked against the
release's sha256 checksums and stored per user, shared by all repositories:

```
${XDG_DATA_HOME:-~/.local/share}/gitleaks-pre-commit/<version>/<os>_<arch>/gitleaks
```

A gitleaks already on your `PATH` is not used: everybody gets the same version and rules.

If the check is enabled but gitleaks cannot be downloaded (no network, checksum mismatch,
unsupported platform), the commit is rejected with the reason: a secret check that silently
does not run is worse than a blocked commit. Disable the check or use `--no-verify` to get
past it.

## Supported platforms

| OS | CPU | Tested |
|---|---|---|
| Linux (glibc and musl/Alpine) | x86_64, arm64 | yes |
| macOS | Apple Silicon (arm64), Intel (x86_64) | yes |
| Windows (Git for Windows) | x86_64, arm64 | yes |
| Linux | armv6, armv7, x86 (32-bit) | best effort |
| Windows | x86 (32-bit) | best effort |

## Update

Run the installer again: it replaces its own hook without asking.

## Uninstall

```sh
curl -sSfL https://raw.githubusercontent.com/vystepanenko/gitleaks-pre-commit/main/install.sh | sh -s -- --uninstall
```

This removes the hook (restoring `pre-commit.bak` if there is one) and unsets
`gitleaks.enable`. The downloaded gitleaks stays in
`${XDG_DATA_HOME:-~/.local/share}/gitleaks-pre-commit`; delete that directory if no
repository uses it any more.
