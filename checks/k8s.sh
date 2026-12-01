# shellcheck shell=bash
# Phase 4-6 checks. Sourced by ./check (uses its ok/bad/warn/step/finish helpers).
# Contract (TASKS.md, Phase 4): namespace "shop"; StatefulSet "db"; Deployments
# "api" and "web"; Services "db", "api", "web"; Secret "db-credentials";
# manifests in k8s/.

NS=shop
K() { kubectl -n "$NS" "$@"; }

need_cluster() {
  if ! command -v kubectl >/dev/null; then bad "kubectl is not installed"; finish "$1"; fi
  if ! kubectl get nodes >/dev/null 2>&1; then
    bad "kubectl cannot reach a cluster (is it running? try: kubectl get nodes)"; finish "$1"
  fi
}

# Start a port-forward to svc/web on a free local port; sets PF_PID and PF_URL.
start_pf() {
  local port=18080
  K port-forward svc/web "$port":80 >/tmp/pf.log 2>&1 &
  PF_PID=$!
  PF_URL="http://127.0.0.1:$port"
  for _ in $(seq 1 20); do curl -s -o /dev/null --max-time 2 "$PF_URL/" && return 0; sleep 0.5; done
  return 1
}
stop_pf() { [[ -n "${PF_PID:-}" ]] && kill "$PF_PID" 2>/dev/null; PF_PID=""; }

jp() { K get "$1" -o jsonpath="$2" 2>/dev/null; }   # jp <kind/name> <jsonpath>

# ---------------------------------------------------------------------------
phase4() {
  need_cluster 4
  step "Manifests in Git"
  if [[ -d k8s ]] && ls k8s/*.y*ml >/dev/null 2>&1; then ok "k8s/ folder with manifests"
  else bad "no manifests in k8s/ (everything must be in code, not typed by hand)"; fi
  if git ls-files k8s 2>/dev/null | xargs -r grep -l -E '^kind: *Secret' 2>/dev/null | grep -q .; then
    bad "a Secret manifest is committed to Git (base64 is NOT encryption)"
  else ok "no Secret committed to Git"; fi
  grep -rqE 'image: .*:latest' k8s/ 2>/dev/null && bad "an image uses ':latest' in k8s/" || ok "no ':latest' images"

  step "Namespace and config"
  if kubectl get ns "$NS" >/dev/null 2>&1; then ok "namespace '$NS' exists"; else bad "namespace '$NS' missing"; finish 4; fi
  K get secret db-credentials >/dev/null 2>&1 && ok "secret 'db-credentials' exists" || bad "secret 'db-credentials' missing"
  [[ $(K get configmap -o name 2>/dev/null | wc -l) -ge 1 ]] && ok "ConfigMap(s) present" || bad "no ConfigMap in '$NS' (where does non-secret config live?)"

  step "Database (StatefulSet)"
  if K get statefulset db >/dev/null 2>&1; then
    [[ "$(jp statefulset/db '{.status.readyReplicas}')" == "1" ]] && ok "db-0 is ready" || bad "statefulset db is not ready"
    [[ -n "$(jp statefulset/db '{.spec.volumeClaimTemplates[0].metadata.name}')" ]] \
      && ok "uses volumeClaimTemplates" || bad "db has no volumeClaimTemplates (where does the data live?)"
    local pvc; pvc=$(K get pvc -o jsonpath='{range .items[*]}{.status.phase}{"\n"}{end}' | sort -u)
    [[ "$pvc" == "Bound" ]] && ok "PVC Bound" || bad "PVC status: ${pvc:-none}"
    [[ "$(jp service/db '{.spec.clusterIP}')" == "None" ]] && ok "service 'db' is headless" || warn "service 'db' is not headless (StatefulSets usually use a headless Service)"
  else
    bad "statefulset 'db' missing"
  fi

  step "API (Deployment)"
  if K get deploy api >/dev/null 2>&1; then
    local c='{.spec.template.spec.containers[0]'
    local avail; avail=$(jp deploy/api '{.status.availableReplicas}')
    (( ${avail:-0} >= 2 )) && ok "$avail api replicas available" || bad "api needs >= 2 available replicas (has ${avail:-0})"
    [[ "$(jp deploy/api "$c.livenessProbe.httpGet.path}")" == "/healthz" ]] && ok "livenessProbe on /healthz" || bad "livenessProbe should check /healthz"
    [[ "$(jp deploy/api "$c.readinessProbe.httpGet.path}")" == "/readyz" ]] && ok "readinessProbe on /readyz" || bad "readinessProbe should check /readyz"
    [[ -n "$(jp deploy/api "$c.resources.requests.memory}")" && -n "$(jp deploy/api "$c.resources.limits.memory}")" ]] \
      && ok "memory requests and limits set" || bad "set resources.requests AND resources.limits"
    local nonroot; nonroot=$(jp deploy/api '{.spec.template.spec.securityContext.runAsNonRoot}{.spec.template.spec.containers[0].securityContext.runAsNonRoot}')
    [[ "$nonroot" == *true* ]] && ok "runAsNonRoot: true" || bad "securityContext.runAsNonRoot is not set"
    jp deploy/api "$c.env}$c.envFrom}" | grep -q 'secretKeyRef\|secretRef' \
      && ok "DB password comes from the Secret" || bad "api does not read the DB password from a Secret"
    [[ -n "$(K get endpoints api -o jsonpath='{.subsets[*].addresses[*].ip}' 2>/dev/null)" ]] \
      && ok "service 'api' has endpoints (selector matches pods)" || bad "service 'api' has NO endpoints"
  else
    bad "deployment 'api' missing"
  fi

  step "Web (Deployment)"
  local wa; wa=$(jp deploy/web '{.status.availableReplicas}')
  (( ${wa:-0} >= 1 )) && ok "web available" || bad "deployment 'web' missing or not available"

  step "End to end (port-forward to svc/web)"
  if ! start_pf; then bad "port-forward to svc/web failed: $(tail -2 /tmp/pf.log)"; stop_pf; finish 4; fi
  curl -s "$PF_URL/" | grep -q "Shop is online" && ok "shop page served" || bad "shop page not served"
  [[ $(curl -s -o /dev/null -w '%{http_code}' "$PF_URL/api/readyz") == 200 ]] && ok "/api/readyz = 200 (web -> api -> db)" || bad "/api/readyz is not 200"

  step "Data survives losing the database pod"
  local marker="k8s-$RANDOM"
  curl -s -X POST -H 'Content-Type: application/json' -d "{\"item\":\"$marker\"}" "$PF_URL/api/orders" | grep -q "$marker" \
    && ok "created order $marker" || bad "POST /api/orders failed"
  K delete pod db-0 --wait=true >/dev/null 2>&1
  K wait --for=condition=Ready pod/db-0 --timeout=180s >/dev/null 2>&1
  local got=""
  for _ in $(seq 1 30); do got=$(curl -s "$PF_URL/api/orders"); [[ "$got" == *"$marker"* ]] && break; sleep 2; done
  [[ "$got" == *"$marker"* ]] && ok "order still there after db-0 was deleted" || bad "order lost after deleting db-0"

  step "Zero-downtime rollout of the api"
  K rollout restart deploy/api >/dev/null
  local total=0 errors=0 code
  K rollout status deploy/api --timeout=180s >/tmp/rollout.txt 2>&1 &
  local rpid=$!
  while kill -0 "$rpid" 2>/dev/null; do
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$PF_URL/api/healthz")
    total=$((total+1)); [[ "$code" == 200 ]] || errors=$((errors+1))
    sleep 0.2
  done
  wait "$rpid" && ok "rollout finished" || bad "rollout did not finish: $(tail -1 /tmp/rollout.txt)"
  if (( errors == 0 )); then ok "0 failed requests out of $total during the rollout"
  else bad "$errors of $total requests failed during the rollout (see TASKS.md: probes, replicas, preStop)"; fi
  stop_pf
  finish 4
}

# ---------------------------------------------------------------------------
phase5() {
  need_cluster 5
  step "Incident lab"
  local solved=0 n
  for d in k8slab/scenarios/*/; do
    n=$(basename "$d")
    if [[ -f "$HOME/.k8slab/$n.solved" ]]; then solved=$((solved+1)); ok "scenario $((10#$n)) solved"
    else bad "scenario $((10#$n)) not solved yet"; fi
  done
  local pm; pm=$(ls postmortems/k8s-*.md 2>/dev/null | wc -l)
  (( pm >= solved && solved > 0 )) && ok "$pm postmortem(s) in postmortems/" || bad "write a postmortem for every solved incident (postmortems/k8s-NN.md)"
  finish 5
}

# ---------------------------------------------------------------------------
phase6() {
  step "Helm chart"
  local chart; chart=$(dirname "$(ls charts/*/Chart.yaml 2>/dev/null | head -1)" 2>/dev/null)
  if [[ -n "$chart" && -f "$chart/Chart.yaml" ]]; then
    ok "chart: $chart"
    if command -v helm >/dev/null; then
      helm lint "$chart" >/tmp/helm.txt 2>&1 && ok "helm lint passes" || { bad "helm lint failed:"; tail -5 /tmp/helm.txt | sed 's/^/        /'; }
      helm template t "$chart" >/tmp/tpl.yaml 2>/dev/null && grep -q 'kind: Deployment' /tmp/tpl.yaml \
        && ok "chart renders Deployments" || bad "chart does not render"
    else warn "helm not installed in the devbox - lint skipped"; fi
  else
    bad "no Helm chart in charts/<name>/"
  fi

  step "Terraform"
  if ls infra/*.tf >/dev/null 2>&1; then
    ok "Terraform code in infra/"
    git ls-files infra 2>/dev/null | grep -qE '\.tfstate|\.tfvars$' && bad "state or tfvars committed to Git" || ok "no state/tfvars in Git"
    grep -rqE 'backend +"s3"' infra/ && ok "remote state (S3 backend)" || warn "local state only (fine for a lab; say why in NOTES.md)"
    if command -v terraform >/dev/null; then
      terraform -chdir=infra fmt -check -recursive >/dev/null 2>&1 && ok "terraform fmt clean" || bad "run: terraform fmt -recursive infra"
    fi
  else
    bad "no Terraform code in infra/"
  fi

  step "GitOps"
  grep -rlqE '^kind: *Application' argocd/ 2>/dev/null && ok "Argo CD Application manifest in argocd/" || bad "no Argo CD Application in argocd/"
  [[ -f docs/phase6-proof.md ]] && ok "docs/phase6-proof.md (evidence + destroy proof)" || bad "docs/phase6-proof.md missing"
  finish 6
}
