#!/bin/sh
# Installs the gitleaks-pre-commit hook into the current git repository.
#
#   curl -sSfL https://raw.githubusercontent.com/vystepanenko/gitleaks-pre-commit/main/install.sh | sh
#   curl -sSfL .../install.sh | sh -s -- --force       replace an existing pre-commit hook
#   curl -sSfL .../install.sh | sh -s -- --uninstall   remove the hook
#
# Run from a clone (sh install.sh) it installs the pre-commit file next to it.

set -u

DEFAULT_BASE_URL=https://raw.githubusercontent.com/vystepanenko/gitleaks-pre-commit/main
MARKER='# gitleaks-pre-commit'
TMP_FILE=

say() {
	printf 'gitleaks-pre-commit: %s\n' "$*" >&2
}

die() {
	say "error: $*"
	exit 1
}

usage() {
	cat >&2 <<'EOF'
usage: install.sh [--force | --uninstall]

  (no option)   install or update the hook in the current git repository
  --force       move an existing, different pre-commit hook to pre-commit.bak
  --uninstall   remove the hook (restores pre-commit.bak if there is one)
EOF
}

cleanup() {
	if [ -n "$TMP_FILE" ]; then
		rm -f "$TMP_FILE"
	fi
}

# Also true for a dangling symlink, which `[ -e ]` alone misses.
path_exists() {
	[ -e "$1" ] || [ -L "$1" ]
}

# Our hook: "#!/bin/sh" followed by the marker line.
is_our_hook() {
	[ -f "$1" ] &&
		[ "$(sed -n 1p "$1")" = '#!/bin/sh' ] &&
		[ "$(sed -n 2p "$1")" = "$MARKER" ]
}

fetch() {
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL --connect-timeout 10 --max-time 120 --retry 2 -o "$2" "$1"
	elif command -v wget >/dev/null 2>&1; then
		wget -q -T 30 -O "$2" "$1"
	else
		die "neither curl nor wget found"
	fi
}

locate_hooks_dir() {
	command -v git >/dev/null 2>&1 || die "git not found"
	inside=$(git rev-parse --is-inside-work-tree 2>/dev/null)
	[ "$inside" = true ] || die "run this inside a git work tree"

	# Honours core.hooksPath and worktrees; may be relative to the cwd.
	HOOKS_DIR=$(git rev-parse --git-path hooks) || die "cannot locate the hooks directory"
	case $HOOKS_DIR in
	/* | [A-Za-z]:*) ;;
	*) HOOKS_DIR="$(pwd)/$HOOKS_DIR" ;;
	esac
	HOOK="$HOOKS_DIR/pre-commit"

	if git config --global --get core.hooksPath >/dev/null 2>&1 &&
		! git config --local --get core.hooksPath >/dev/null 2>&1; then
		say "warning: core.hooksPath is set globally, so the hook goes to $HOOKS_DIR"
		say "         and runs for every repository that uses that directory"
	fi
}

install_hook() {
	force=$1

	if path_exists "$HOOK" && ! is_our_hook "$HOOK"; then
		if [ "$force" != yes ]; then
			die "a different pre-commit hook already exists: $HOOK
  rerun with --force to move it to pre-commit.bak"
		fi
		! path_exists "$HOOK.bak" || die "$HOOK.bak already exists, move it away first"
	fi

	mkdir -p "$HOOKS_DIR" || die "cannot create $HOOKS_DIR"
	TMP_FILE="$HOOKS_DIR/.pre-commit.tmp.$$"

	# `curl | sh` gives $0 = "sh"; only a real install.sh in a clone counts.
	script_dir=
	case $0 in
	install.sh | */install.sh) [ -f "$0" ] && script_dir=$(dirname "$0") ;;
	esac

	if [ -n "$script_dir" ] && is_our_hook "$script_dir/pre-commit"; then
		cp "$script_dir/pre-commit" "$TMP_FILE" || die "cannot copy $script_dir/pre-commit"
		source="$script_dir/pre-commit"
	else
		source="${GITLEAKS_HOOK_BASE_URL:-$DEFAULT_BASE_URL}/pre-commit"
		fetch "$source" "$TMP_FILE" </dev/null || die "download failed: $source"
		is_our_hook "$TMP_FILE" || die "$source is not the gitleaks-pre-commit hook"
	fi

	if path_exists "$HOOK" && ! is_our_hook "$HOOK"; then
		mv "$HOOK" "$HOOK.bak" || die "cannot move $HOOK to $HOOK.bak"
		say "existing hook moved to $HOOK.bak"
	fi

	chmod +x "$TMP_FILE" || die "cannot make the hook executable"
	mv -f "$TMP_FILE" "$HOOK" || die "cannot write $HOOK"
	TMP_FILE=
	say "hook installed: $HOOK (from $source)"

	git config gitleaks.enable true || die "cannot set git config gitleaks.enable"
	say "enabled: git config gitleaks.enable true"

	if ! bin=$(sh "$HOOK" --install-gitleaks </dev/null); then
		say "error: gitleaks could not be installed (see above)."
		say "The hook stays installed and enabled, so commits are rejected until"
		say "gitleaks installs. Rerun this installer, or disable the check with:"
		say "  git config gitleaks.enable false"
		exit 1
	fi
	say "gitleaks ready: $bin"
	say "done. Disable with: git config gitleaks.enable false"
}

uninstall_hook() {
	if path_exists "$HOOK"; then
		is_our_hook "$HOOK" || die "$HOOK is not the gitleaks-pre-commit hook, leaving it as is"
		rm -f "$HOOK" || die "cannot remove $HOOK"
		say "hook removed: $HOOK"
	else
		say "no pre-commit hook in $HOOKS_DIR"
	fi

	if path_exists "$HOOK.bak"; then
		mv "$HOOK.bak" "$HOOK" || die "cannot restore $HOOK.bak"
		say "previous hook restored: $HOOK"
	fi

	git config --unset gitleaks.enable
	case $? in
	0 | 5) ;;
	*) die "cannot unset git config gitleaks.enable" ;;
	esac

	say "gitleaks binaries are kept (shared by all repositories) in"
	say "  ${XDG_DATA_HOME:-$HOME/.local/share}/gitleaks-pre-commit"
}

main() {
	action=install
	force=no
	for arg in "$@"; do
		case $arg in
		--force) force=yes ;;
		--uninstall) action=uninstall ;;
		-h | --help)
			usage
			exit 0
			;;
		*)
			usage
			exit 2
			;;
		esac
	done

	trap cleanup EXIT
	trap 'cleanup; exit 130' INT
	trap 'cleanup; exit 143' TERM

	locate_hooks_dir
	if [ "$action" = uninstall ]; then
		uninstall_hook
	else
		install_hook "$force"
	fi
}

# Last line on purpose: a truncated `curl | sh` download defines functions
# but runs nothing.
main "$@"
