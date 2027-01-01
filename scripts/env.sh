# Sourced by the other scripts: the published Eider toolchain and access to the private
# library repositories.
#
# - `eider` from ~/.eider/bin (eider-lang's install.sh); the toolchain is the one
#   eider.toml's `eider = "0.14"` asks for (`eider toolchain show`).
# - The private repositories: eider downloads toolchains, and eider-pkg fetches the git
#   dependencies, with a token of their own finding (GH_TOKEN, else GITHUB_TOKEN, else
#   `gh auth token`; eider-lang#142), so nothing is set up here.

ROOT=$(cd "$(dirname "$0")/.." && pwd)
export PATH="$HOME/.eider/bin:$PATH"

# Against unreleased work (eider-lang's scripts/check-tools.sh): EIDER_TOOLCHAIN is an eider-lang checkout, whose own
# `eider` runs then, and EIDER_JSON, EIDER_HTTP, ... are checkouts of the libraries to build with.
if [ -x "${EIDER_TOOLCHAIN:-}/scripts/eider" ]; then PATH="$EIDER_TOOLCHAIN/scripts:$PATH"; fi
DEPS="json http logging openapi rpc proto compression tls"
for d in $DEPS; do
    eval "dir=\${EIDER_$(echo "$d" | tr 'a-z' 'A-Z'):-}"
    case "$dir,${EIDER_PKG_OVERRIDE:-}," in ,* | *",$d="*) continue ;; esac
    export EIDER_PKG_OVERRIDE="${EIDER_PKG_OVERRIDE:+$EIDER_PKG_OVERRIDE,}$d=$dir"
done

if ! command -v eider >/dev/null 2>&1; then
    echo "eider is not installed: download install.sh from the latest eider-lang/eider-lang release and run \`sh install.sh --toolchain\`" >&2
    exit 2
fi

step() { printf '\n== %s\n' "$*"; }
