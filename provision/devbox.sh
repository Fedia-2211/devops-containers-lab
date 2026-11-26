#!/usr/bin/env bash
# devbox provisioning - resilient version.
# Every tool is installed independently: if one download fails, the others
# still install, and a summary at the end lists what is missing.
# Official sources are tried first; mirrors that work from mainland China are
# the fallback (download.docker.com / GitHub / dl.k8s.io are often reset there).
set -uo pipefail
export DEBIAN_FRONTEND=noninteractive

KIND_VERSION="v0.29.0"
HADOLINT_VERSION="v2.12.0"
HELM_VERSION="v3.16.4"
K8S_MINOR="v1.33"

CURL=(curl -fsSL --connect-timeout 10 --max-time 300 --retry 2)
FAILED=()
ok()   { echo "  [ok]   $*"; }
fail() { echo "  [FAIL] $*"; FAILED+=("$1"); }
have() { command -v "$1" >/dev/null 2>&1; }

# Land in the project folder on every login (set first, so it exists even if
# something below fails).
grep -q "cd /vagrant" /home/vagrant/.bashrc || cat >> /home/vagrant/.bashrc <<'EOF'
alias k=kubectl
command -v kubectl >/dev/null && source <(kubectl completion bash) && complete -o default -F __start_kubectl k
cd /vagrant
EOF

install -m 0755 -d /etc/apt/keyrings
echo "== base packages"
apt-get update -qq
apt-get install -y -qq ca-certificates curl gnupg jq git make unzip python3-venv python3-pip tree >/dev/null \
  && ok "base packages" || fail "base-packages"

# ---------------------------------------------------------------------------
echo "== docker"
docker_from_repo() {   # $1 = repo base URL
  install -m 0755 -d /etc/apt/keyrings
  "${CURL[@]}" "$1/gpg" -o /etc/apt/keyrings/docker.asc || return 1
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] $1 $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
    > /etc/apt/sources.list.d/docker.list
  apt-get update -qq || return 1
  apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin >/dev/null
}
if have docker && docker compose version >/dev/null 2>&1; then
  ok "docker already installed"
elif docker_from_repo https://download.docker.com/linux/ubuntu; then
  ok "docker (download.docker.com)"
elif docker_from_repo https://mirrors.aliyun.com/docker-ce/linux/ubuntu; then
  ok "docker (Aliyun mirror)"
else
  rm -f /etc/apt/sources.list.d/docker.list; apt-get update -qq
  if apt-get install -y -qq docker.io docker-compose-v2 >/dev/null; then
    apt-get install -y -qq docker-buildx >/dev/null 2>&1 || true
    ok "docker (Ubuntu packages)"
  else
    fail "docker"
  fi
fi
if have docker; then
  usermod -aG docker vagrant
  # Docker Hub pull mirrors for mainland China. Docker tries them in order and
  # falls back to Docker Hub itself. Remove this file if you use a VPN.
  if [[ ! -f /etc/docker/daemon.json ]]; then
    mkdir -p /etc/docker
    cat > /etc/docker/daemon.json <<'EOF'
{
  "registry-mirrors": [
    "https://docker.m.daocloud.io",
    "https://docker.1ms.run"
  ]
}
EOF
  fi
  systemctl enable docker >/dev/null 2>&1
  systemctl restart docker && ok "docker daemon running" || fail "docker-daemon"
fi

# ---------------------------------------------------------------------------
echo "== kubectl"
if have kubectl; then ok "kubectl already installed"
else
  KVER=$("${CURL[@]}" https://dl.k8s.io/release/stable.txt 2>/dev/null) \
    && "${CURL[@]}" -o /usr/local/bin/kubectl "https://dl.k8s.io/release/${KVER}/bin/linux/amd64/kubectl" \
    && chmod +x /usr/local/bin/kubectl && ok "kubectl ${KVER} (dl.k8s.io)"
  if ! have kubectl; then
    M="https://mirrors.aliyun.com/kubernetes-new/core/stable/${K8S_MINOR}/deb"
    "${CURL[@]}" "$M/Release.key" | gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes.gpg \
      && echo "deb [signed-by=/etc/apt/keyrings/kubernetes.gpg] $M/ /" > /etc/apt/sources.list.d/kubernetes.list \
      && apt-get update -qq && apt-get install -y -qq kubectl >/dev/null \
      && ok "kubectl (Aliyun mirror)" || fail "kubectl"
  fi
fi

# ---------------------------------------------------------------------------
echo "== kind (needed in Phase 4)"
if have kind; then ok "kind already installed"
else
  "${CURL[@]}" -o /usr/local/bin/kind "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-linux-amd64" \
    && chmod +x /usr/local/bin/kind && ok "kind ${KIND_VERSION}" \
    || { rm -f /usr/local/bin/kind; fail "kind"; }
fi

# ---------------------------------------------------------------------------
echo "== helm (needed in Phase 6)"
if have helm; then ok "helm already installed"
else
  for url in "https://get.helm.sh/helm-${HELM_VERSION}-linux-amd64.tar.gz" \
             "https://mirrors.huaweicloud.com/helm/${HELM_VERSION}/helm-${HELM_VERSION}-linux-amd64.tar.gz"; do
    "${CURL[@]}" "$url" | tar -xz -C /tmp linux-amd64/helm 2>/dev/null \
      && install -m 0755 /tmp/linux-amd64/helm /usr/local/bin/helm && break
  done
  have helm && ok "helm ${HELM_VERSION}" || fail "helm"
fi

# ---------------------------------------------------------------------------
echo "== hadolint (Phase 1)"
if have hadolint; then ok "hadolint already installed"
else
  "${CURL[@]}" -o /usr/local/bin/hadolint \
    "https://github.com/hadolint/hadolint/releases/download/${HADOLINT_VERSION}/hadolint-Linux-x86_64" \
    && chmod +x /usr/local/bin/hadolint && ok "hadolint" \
    || { rm -f /usr/local/bin/hadolint; fail "hadolint"; }
fi

# ---------------------------------------------------------------------------
echo "== trivy (Phase 1, optional locally - CI runs it too)"
if have trivy; then ok "trivy already installed"
else
  "${CURL[@]}" https://aquasecurity.github.io/trivy-repo/deb/public.key | gpg --dearmor --yes -o /usr/share/keyrings/trivy.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/trivy.gpg] https://aquasecurity.github.io/trivy-repo/deb generic main" \
       > /etc/apt/sources.list.d/trivy.list \
    && apt-get update -qq && apt-get install -y -qq trivy >/dev/null && ok "trivy" \
    || { rm -f /etc/apt/sources.list.d/trivy.list; fail "trivy"; }
fi

# ---------------------------------------------------------------------------
echo "== GitHub CLI (Phase 3)"
if have gh; then ok "gh already installed"
else
  "${CURL[@]}" https://cli.github.com/packages/githubcli-archive-keyring.gpg -o /usr/share/keyrings/githubcli.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli.gpg] https://cli.github.com/packages stable main" \
       > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update -qq && apt-get install -y -qq gh >/dev/null && ok "gh" \
    || { rm -f /etc/apt/sources.list.d/github-cli.list; fail "gh"; }
fi
apt-get update -qq >/dev/null 2>&1   # leave apt in a clean state

# ---------------------------------------------------------------------------
echo
echo "================================================================"
for t in docker kubectl kind helm hadolint trivy gh; do
  printf "  %-9s %s\n" "$t" "$(have $t && echo installed || echo MISSING)"
done
if (( ${#FAILED[@]} )); then
  echo
  echo "Some downloads failed: ${FAILED[*]}"
  echo "Usually the network (blocked or reset site). Fix the network, then run:"
  echo "    vagrant provision"
  echo "Only the missing tools will be installed again."
fi
echo "Next: vagrant ssh   (you land in /vagrant)"
# Never fail the whole provision for an optional tool: docker is the only must-have.
have docker
