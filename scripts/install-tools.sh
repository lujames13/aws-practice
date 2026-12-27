#!/usr/bin/env bash
# Install the pinned lab toolchain for Linux x86_64 into $HOME. No sudo.
# Tools install in parallel; one failure fails the script.
# Python packages are not installed here: each lab runs them through uv.
set -euo pipefail

TERRAFORM_VERSION=1.17.3
GITLEAKS_VERSION=8.30.1
MARP_VERSION=4.5.1

BIN="$HOME/.local/bin"
SHARE="$HOME/.local/share/aws-practice"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$BIN" "$SHARE"
cd "$WORK"

install_terraform() {
  local file="terraform_${TERRAFORM_VERSION}_linux_amd64.zip"
  local base="https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}"
  curl -fsSLO "$base/$file"
  curl -fsSL "$base/terraform_${TERRAFORM_VERSION}_SHA256SUMS" | grep " $file\$" | sha256sum -c -
  unzip -qo "$file" terraform -d "$BIN"
}

install_gitleaks() {
  local file="gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz"
  local base="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}"
  curl -fsSLO "$base/$file"
  curl -fsSL "$base/gitleaks_${GITLEAKS_VERSION}_checksums.txt" | grep " $file\$" | sha256sum -c -
  tar -xzf "$file" -C "$BIN" gitleaks
}

# Latest v2: 'aws login' needs 2.32.0 or newer.
install_awscli() {
  curl -fsSL https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip -o awscli.zip
  unzip -q awscli.zip
  ./aws/install --install-dir "$SHARE/aws-cli" --bin-dir "$BIN" --update
}

install_graphviz() {
  if [ ! -x "$SHARE/graphviz/bin/dot" ]; then
    "${CONDA_EXE:-$HOME/miniconda3/bin/conda}" create -y -q -p "$SHARE/graphviz" \
      --override-channels -c conda-forge graphviz
  fi
  ln -sf "$SHARE/graphviz/bin/dot" "$BIN/dot"
}

install_marp() {
  npm install --silent --prefix "$SHARE/marp" "@marp-team/marp-cli@$MARP_VERSION"
  ln -sf "$SHARE/marp/node_modules/.bin/marp" "$BIN/marp"
}

declare -A pids
for tool in terraform gitleaks awscli graphviz marp; do
  # Each tool gets its own subshell and log.
  (set -e; "install_$tool") >"$tool.log" 2>&1 &
  pids[$tool]=$!
done

failed=0
for tool in "${!pids[@]}"; do
  if wait "${pids[$tool]}"; then
    echo "ok      $tool"
  else
    echo "FAILED  $tool"; tail -20 "$tool.log"; failed=1
  fi
done
[ "$failed" -eq 0 ] || exit 1

"$BIN/terraform" version | head -1
"$BIN/gitleaks" version
"$BIN/aws" --version
"$BIN/dot" -V
"$BIN/marp" --version
