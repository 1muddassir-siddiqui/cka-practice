#!/bin/bash

# ============================================================
#  CKA MOCK EXAM — KillerCoda Edition
#  Usage:
#    bash cka-exam.sh setup         → prepare exam environment
#    bash cka-exam.sh check <1-16>  → check your answer
#    bash cka-exam.sh hint  <1-16>  → get a hint
#    bash cka-exam.sh score         → see your total score
# ============================================================

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'
BOLD='\033[1m'

SCORE_FILE="/tmp/cka_score.txt"

_pass() { echo -e "  ${GREEN}✅ PASS — $1${NC}"; echo "PASS" >> /tmp/cka_check_result; }
_fail() { echo -e "  ${RED}❌ FAIL — $1${NC}"; echo "FAIL" >> /tmp/cka_check_result; }
_info() { echo -e "  ${BLUE}ℹ  $1${NC}"; }
_warn() { echo -e "  ${YELLOW}⚠  $1${NC}"; }
_header() {
  echo -e "\n${CYAN}${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo -e "${CYAN}${BOLD}  $1${NC}"
  echo -e "${CYAN}${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}\n"
}

_result() {
  local p=$(grep -c "PASS" /tmp/cka_check_result 2>/dev/null || echo 0)
  local f=$(grep -c "FAIL" /tmp/cka_check_result 2>/dev/null || echo 0)
  echo ""
  if [ "$f" -eq 0 ] && [ "$p" -gt 0 ]; then
    echo -e "${GREEN}${BOLD}  🎉 ALL CHECKS PASSED! Question complete.${NC}"
    echo "$1:PASS" >> $SCORE_FILE
  else
    echo -e "${RED}${BOLD}  ✗  $f check(s) failed. Review and retry.${NC}"
    echo "$1:FAIL" >> $SCORE_FILE
  fi
  rm -f /tmp/cka_check_result
  echo ""
}

# ============================================================
# SETUP
# ============================================================
setup_environment() {
  _header "CKA Mock Exam — Environment Setup"

  # ── Contexts ──────────────────────────────────────────────
  _info "Creating exam contexts..."
  CLUSTER=$(kubectl config view -o jsonpath='{.clusters[0].name}')
  AUTH_USER=$(kubectl config view -o jsonpath='{.users[0].name}')
  for ctx in k8s mk8s ok8s hk8s wk8s ek8s bk8s; do
    kubectl config set-context "$ctx" --cluster="$CLUSTER" --user="$AUTH_USER" &>/dev/null
  done
  _pass "Contexts created: k8s mk8s ok8s hk8s wk8s ek8s bk8s"

  # ── Namespaces ────────────────────────────────────────────
  _info "Creating namespaces..."
  for ns in staging dev app-team1 app backend; do
    kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f - &>/dev/null
  done
  _pass "Namespaces: staging, dev, app-team1, app, backend"

  # ── Q4: NetworkPolicy test Pods ───────────────────────────
  _info "Q4 — Creating NetworkPolicy test pods..."
  kubectl run np-test-1 --image=nginx --labels="run=np-test-1" -n default \
    --dry-run=client -o yaml | kubectl apply -f - &>/dev/null
  kubectl run np-test-2 --image=nginx --labels="run=np-test-2" -n default \
    --dry-run=client -o yaml | kubectl apply -f - &>/dev/null
  _pass "Q4 ready"

  # ── Q5: Pod stuck Pending (PVC uses non-existent StorageClass) ──
  _info "Q5 — Creating pending pod with broken PVC..."
  cat <<EOF | kubectl apply -f - &>/dev/null
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: app-pvc
  namespace: default
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: broken-storage-class
  resources:
    requests:
      storage: 1Gi
EOF
  cat <<EOF | kubectl apply -f - &>/dev/null
apiVersion: v1
kind: Pod
metadata:
  name: app
  namespace: default
spec:
  containers:
  - name: app
    image: nginx
    volumeMounts:
    - name: data
      mountPath: /data
  volumes:
  - name: data
    persistentVolumeClaim:
      claimName: app-pvc
EOF
  _pass "Q5 ready — pod 'app' is Pending"

  # ── Q8: Break node01 kubelet ──────────────────────────────
  _info "Q8 — Stopping kubelet on node01 (node will go NotReady)..."
  ssh -o StrictHostKeyChecking=no node01 "sudo systemctl stop kubelet" &>/dev/null \
    && _pass "Q8 ready — node01 kubelet stopped" \
    || _warn "Q8 — Could not SSH to node01. Skip if single-node cluster."

  # ── Q10: guestbook Deployment ─────────────────────────────
  _info "Q10 — Creating guestbook deployment..."
  kubectl create deployment guestbook --image=nginx --replicas=2 -n default \
    --dry-run=client -o yaml | kubectl apply -f - &>/dev/null
  _pass "Q10 ready — guestbook at 2 replicas"

  # ── Q15: Break kube-proxy ConfigMap ───────────────────────
  _info "Q15 — Injecting bug into kube-proxy ConfigMap..."
  kubectl get configmap kube-proxy -n kube-system -o yaml > /tmp/kube-proxy-orig.yaml 2>/dev/null
  cp /tmp/kube-proxy-orig.yaml /tmp/kube-proxy-broken.yaml
  # Introduce an invalid mode value
  sed -i 's/mode: ""/mode: "brokenmode"/' /tmp/kube-proxy-broken.yaml
  sed -i 's/mode: iptables/mode: "brokenmode"/' /tmp/kube-proxy-broken.yaml
  sed -i 's/mode: ipvs/mode: "brokenmode"/' /tmp/kube-proxy-broken.yaml
  kubectl apply -f /tmp/kube-proxy-broken.yaml &>/dev/null
  kubectl rollout restart daemonset/kube-proxy -n kube-system &>/dev/null
  _pass "Q15 ready — kube-proxy ConfigMap has bad mode value"

  # ── Q16: Ingress backend service ─────────────────────────
  _info "Q16 — Creating wear-service backend for ingress..."
  kubectl create deployment wear --image=nginx -n default \
    --dry-run=client -o yaml | kubectl apply -f - &>/dev/null
  kubectl expose deployment wear --name=wear-service --port=8080 \
    --target-port=80 -n default --dry-run=client -o yaml | kubectl apply -f - &>/dev/null
  _pass "Q16 ready — wear-service created"

  # ── Score file reset ──────────────────────────────────────
  > $SCORE_FILE

  echo ""
  echo -e "${GREEN}${BOLD}✅  Environment ready! Start with Q1.${NC}"
  echo -e "${YELLOW}  Run: ${BOLD}bash cka-exam.sh check 1${NC}"
  echo ""
}

# ============================================================
# CHECKS
# ============================================================

check_q1() {
  _header "Q1 Checker — RBAC: ServiceAccount + Role + RoleBinding"

  # ServiceAccount
  if kubectl get sa pvviewer -n default &>/dev/null; then
    _pass "ServiceAccount 'pvviewer' exists in namespace 'default'"
  else
    _fail "ServiceAccount 'pvviewer' not found in namespace 'default'"
  fi

  # ClusterRole exists
  if kubectl get clusterrole pvviewer-role &>/dev/null; then
    _pass "ClusterRole 'pvviewer-role' exists"
  else
    _fail "ClusterRole 'pvviewer-role' not found"
  fi

  # ClusterRole has list on persistentvolumes
  RULES=$(kubectl get clusterrole pvviewer-role -o jsonpath='{.rules}' 2>/dev/null)
  if echo "$RULES" | grep -q "persistentvolumes" && echo "$RULES" | grep -q "list"; then
    _pass "ClusterRole allows 'list' on 'persistentvolumes'"
  else
    _fail "ClusterRole does not allow 'list' on 'persistentvolumes' — check your rules"
  fi

  # ClusterRoleBinding exists
  if kubectl get clusterrolebinding pvviewer-role-binding &>/dev/null; then
    _pass "ClusterRoleBinding 'pvviewer-role-binding' exists"
  else
    _fail "ClusterRoleBinding 'pvviewer-role-binding' not found"
  fi

  # Binding references correct SA
  SUBJECT=$(kubectl get clusterrolebinding pvviewer-role-binding \
    -o jsonpath='{.subjects[0].name}' 2>/dev/null)
  if [ "$SUBJECT" = "pvviewer" ]; then
    _pass "Binding correctly references ServiceAccount 'pvviewer'"
  else
    _fail "Binding subject is '$SUBJECT', expected 'pvviewer'"
  fi

  _result "Q1"
}

check_q2() {
  _header "Q2 Checker — Security Context: runAsUser + fsGroup"

  if kubectl get pod non-root-pod -n default &>/dev/null; then
    _pass "Pod 'non-root-pod' exists"
  else
    _fail "Pod 'non-root-pod' not found in namespace 'default'"
    _result "Q2"; return
  fi

  RUN_AS=$(kubectl get pod non-root-pod -n default \
    -o jsonpath='{.spec.securityContext.runAsUser}' 2>/dev/null)
  FS_GROUP=$(kubectl get pod non-root-pod -n default \
    -o jsonpath='{.spec.securityContext.fsGroup}' 2>/dev/null)
  IMAGE=$(kubectl get pod non-root-pod -n default \
    -o jsonpath='{.spec.containers[0].image}' 2>/dev/null)
  STATUS=$(kubectl get pod non-root-pod -n default \
    -o jsonpath='{.status.phase}' 2>/dev/null)

  [ "$RUN_AS" = "1000" ] \
    && _pass "runAsUser is 1000" \
    || _fail "runAsUser is '$RUN_AS', expected 1000"

  [ "$FS_GROUP" = "2000" ] \
    && _pass "fsGroup is 2000" \
    || _fail "fsGroup is '$FS_GROUP', expected 2000"

  [[ "$IMAGE" == *"nginx:alpine"* ]] \
    && _pass "Image is nginx:alpine" \
    || _fail "Image is '$IMAGE', expected nginx:alpine"

  [ "$STATUS" = "Running" ] \
    && _pass "Pod is Running" \
    || _warn "Pod status is '$STATUS' (may still be pulling image)"

  _result "Q2"
}

check_q3() {
  _header "Q3 Checker — etcd Backup"

  if [ -f /opt/etcd-backup.db ]; then
    _pass "Snapshot file exists at /opt/etcd-backup.db"
  else
    _fail "File /opt/etcd-backup.db not found"
    _result "Q3"; return
  fi

  SIZE=$(stat -c%s /opt/etcd-backup.db 2>/dev/null)
  if [ "$SIZE" -gt 10000 ]; then
    _pass "Snapshot file size looks valid (${SIZE} bytes)"
  else
    _fail "Snapshot file is too small (${SIZE} bytes) — backup may have failed"
  fi

  # Verify it's a valid etcd snapshot
  if ETCDCTL_API=3 etcdctl snapshot status /opt/etcd-backup.db \
    --write-out=table &>/dev/null; then
    _pass "Snapshot integrity verified by etcdctl"
  else
    _fail "etcdctl could not verify snapshot — file may be corrupt"
  fi

  _result "Q3"
}

check_q4() {
  _header "Q4 Checker — NetworkPolicy"

  if kubectl get networkpolicy ingress-to-nptest -n default &>/dev/null; then
    _pass "NetworkPolicy 'ingress-to-nptest' exists in namespace 'default'"
  else
    _fail "NetworkPolicy 'ingress-to-nptest' not found"
    _result "Q4"; return
  fi

  NP=$(kubectl get networkpolicy ingress-to-nptest -n default -o json 2>/dev/null)

  # Check podSelector targets run=np-test-1
  POD_SEL=$(echo "$NP" | python3 -c \
    "import sys,json; d=json.load(sys.stdin); print(d['spec']['podSelector']['matchLabels'])" 2>/dev/null)
  echo "$POD_SEL" | grep -q "np-test-1" \
    && _pass "podSelector targets 'run=np-test-1'" \
    || _fail "podSelector does not target 'run=np-test-1' — got: $POD_SEL"

  # Check ingress from run=np-test-2
  FROM=$(echo "$NP" | python3 -c \
    "import sys,json; d=json.load(sys.stdin); print(d['spec']['ingress'])" 2>/dev/null)
  echo "$FROM" | grep -q "np-test-2" \
    && _pass "Ingress rule allows from 'run=np-test-2'" \
    || _fail "Ingress rule does not restrict to 'run=np-test-2'"

  # Check port 80
  echo "$FROM" | grep -q "80" \
    && _pass "Ingress rule allows port 80" \
    || _fail "Port 80 not found in ingress rules"

  _result "Q4"
}

check_q5() {
  _header "Q5 Checker — Fix Pending Pod"

  STATUS=$(kubectl get pod app -n default -o jsonpath='{.status.phase}' 2>/dev/null)
  if [ "$STATUS" = "Running" ]; then
    _pass "Pod 'app' is now Running"
  else
    _fail "Pod 'app' is '$STATUS', expected Running"
    _info "Check: kubectl describe pod app — look at Events"
    _info "The PVC uses storageClassName: broken-storage-class — fix the PVC or create a matching PV"
  fi

  # Check PVC is bound
  PVC_STATUS=$(kubectl get pvc app-pvc -n default \
    -o jsonpath='{.status.phase}' 2>/dev/null)
  [ "$PVC_STATUS" = "Bound" ] \
    && _pass "PVC 'app-pvc' is Bound" \
    || _fail "PVC 'app-pvc' is '$PVC_STATUS', expected Bound"

  _result "Q5"
}

check_q6() {
  _header "Q6 Checker — Deployment + NodePort Service"

  # Deployment
  if kubectl get deployment hr-web-app -n default &>/dev/null; then
    _pass "Deployment 'hr-web-app' exists"
  else
    _fail "Deployment 'hr-web-app' not found"
  fi

  REPLICAS=$(kubectl get deployment hr-web-app -n default \
    -o jsonpath='{.spec.replicas}' 2>/dev/null)
  [ "$REPLICAS" = "2" ] \
    && _pass "Deployment has 2 replicas" \
    || _fail "Deployment has $REPLICAS replicas, expected 2"

  # Service
  if kubectl get svc hr-web-app-service -n default &>/dev/null; then
    _pass "Service 'hr-web-app-service' exists"
  else
    _fail "Service 'hr-web-app-service' not found"
    _result "Q6"; return
  fi

  SVC_TYPE=$(kubectl get svc hr-web-app-service -n default \
    -o jsonpath='{.spec.type}' 2>/dev/null)
  [ "$SVC_TYPE" = "NodePort" ] \
    && _pass "Service type is NodePort" \
    || _fail "Service type is '$SVC_TYPE', expected NodePort"

  PORT=$(kubectl get svc hr-web-app-service -n default \
    -o jsonpath='{.spec.ports[0].port}' 2>/dev/null)
  [ "$PORT" = "8080" ] \
    && _pass "Service port is 8080" \
    || _fail "Service port is '$PORT', expected 8080"

  NODEPORT=$(kubectl get svc hr-web-app-service -n default \
    -o jsonpath='{.spec.ports[0].nodePort}' 2>/dev/null)
  [ "$NODEPORT" = "30082" ] \
    && _pass "NodePort is 30082" \
    || _fail "NodePort is '$NODEPORT', expected 30082"

  _result "Q6"
}

check_q7() {
  _header "Q7 Checker — ClusterRole: deployment-clusterrole"

  if kubectl get clusterrole deployment-clusterrole &>/dev/null; then
    _pass "ClusterRole 'deployment-clusterrole' exists"
  else
    _fail "ClusterRole 'deployment-clusterrole' not found"
  fi

  RULES=$(kubectl get clusterrole deployment-clusterrole -o json 2>/dev/null)
  for res in deployments daemonsets statefulsets; do
    echo "$RULES" | grep -q "$res" \
      && _pass "ClusterRole includes resource: $res" \
      || _fail "ClusterRole missing resource: $res"
  done

  echo "$RULES" | grep -q "create" \
    && _pass "ClusterRole includes verb: create" \
    || _fail "ClusterRole missing verb: create"

  # ServiceAccount
  if kubectl get sa cicd-token -n app-team1 &>/dev/null; then
    _pass "ServiceAccount 'cicd-token' exists in namespace 'app-team1'"
  else
    _fail "ServiceAccount 'cicd-token' not found in namespace 'app-team1'"
  fi

  # ClusterRoleBinding
  CRB=$(kubectl get clusterrolebinding -o json 2>/dev/null | \
    python3 -c "
import sys, json
data = json.load(sys.stdin)
for item in data['items']:
  try:
    role = item['roleRef']['name']
    subjects = item.get('subjects', [])
    for s in subjects:
      if s.get('name') == 'cicd-token' and s.get('namespace') == 'app-team1':
        print('FOUND:' + item['metadata']['name'])
  except: pass
" 2>/dev/null)

  if echo "$CRB" | grep -q "FOUND"; then
    _pass "ClusterRoleBinding binds 'deployment-clusterrole' to 'cicd-token'"
  else
    _fail "No ClusterRoleBinding found linking 'deployment-clusterrole' to SA 'cicd-token'"
  fi

  _result "Q7"
}

check_q8() {
  _header "Q8 Checker — Node Troubleshooting (node01 NotReady → Ready)"

  STATUS=$(kubectl get node node01 -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
  if [ "$STATUS" = "True" ]; then
    _pass "node01 is Ready ✓"
  else
    _fail "node01 status is '$STATUS', expected Ready"
    _info "SSH into node01: ssh node01"
    _info "Check: systemctl status kubelet"
    _info "Fix:   systemctl start kubelet && systemctl enable kubelet"
  fi

  _result "Q8"
}

check_q9() {
  _header "Q9 Checker — etcd Restore"

  # Check backup file exists
  if [ ! -f /opt/etcd-backup.db ]; then
    _fail "Backup file /opt/etcd-backup.db not found — complete Q3 first"
    _result "Q9"; return
  fi
  _pass "Backup file /opt/etcd-backup.db exists"

  # Check etcd manifest uses new data dir
  MANIFEST="/etc/kubernetes/manifests/etcd.yaml"
  if grep -q "etcd-from-backup" "$MANIFEST" 2>/dev/null; then
    _pass "etcd manifest references /var/lib/etcd-from-backup"
  else
    _fail "etcd manifest does not reference /var/lib/etcd-from-backup"
    _info "Edit: $MANIFEST — update --data-dir and volumeMounts/volumes"
  fi

  # Check restore directory exists
  if [ -d /var/lib/etcd-from-backup ]; then
    _pass "Restore directory /var/lib/etcd-from-backup exists"
  else
    _fail "Directory /var/lib/etcd-from-backup not found"
  fi

  # Check etcd pod is running
  sleep 5
  ETCD_STATUS=$(kubectl get pod -n kube-system -l component=etcd \
    -o jsonpath='{.items[0].status.phase}' 2>/dev/null)
  [ "$ETCD_STATUS" = "Running" ] \
    && _pass "etcd pod is Running after restore" \
    || _fail "etcd pod status: '$ETCD_STATUS' — check manifest syntax"

  _result "Q9"
}

check_q10() {
  _header "Q10 Checker — Scale Deployment to 5 Replicas"

  if kubectl get deployment guestbook -n default &>/dev/null; then
    _pass "Deployment 'guestbook' exists"
  else
    _fail "Deployment 'guestbook' not found"
    _result "Q10"; return
  fi

  DESIRED=$(kubectl get deployment guestbook -n default \
    -o jsonpath='{.spec.replicas}' 2>/dev/null)
  READY=$(kubectl get deployment guestbook -n default \
    -o jsonpath='{.status.readyReplicas}' 2>/dev/null)

  [ "$DESIRED" = "5" ] \
    && _pass "Desired replicas is 5" \
    || _fail "Desired replicas is '$DESIRED', expected 5"

  [ "$READY" = "5" ] \
    && _pass "All 5 replicas are Ready" \
    || _warn "Ready replicas: $READY/5 (may still be scaling)"

  _result "Q10"
}

check_q11() {
  _header "Q11 Checker — PV + PVC + Pod"

  # PV
  if kubectl get pv pv-analytics &>/dev/null; then
    _pass "PersistentVolume 'pv-analytics' exists"
  else
    _fail "PersistentVolume 'pv-analytics' not found"
  fi

  PV_CAP=$(kubectl get pv pv-analytics -o jsonpath='{.spec.capacity.storage}' 2>/dev/null)
  [[ "$PV_CAP" == "100Mi" ]] \
    && _pass "PV capacity is 100Mi" \
    || _fail "PV capacity is '$PV_CAP', expected 100Mi"

  PV_MODE=$(kubectl get pv pv-analytics -o jsonpath='{.spec.accessModes[0]}' 2>/dev/null)
  [ "$PV_MODE" = "ReadWriteMany" ] \
    && _pass "PV accessMode is ReadWriteMany" \
    || _fail "PV accessMode is '$PV_MODE', expected ReadWriteMany"

  PV_PATH=$(kubectl get pv pv-analytics -o jsonpath='{.spec.hostPath.path}' 2>/dev/null)
  [ "$PV_PATH" = "/pv/data-analytics" ] \
    && _pass "PV hostPath is /pv/data-analytics" \
    || _fail "PV hostPath is '$PV_PATH', expected /pv/data-analytics"

  # PVC
  PVC_STATUS=$(kubectl get pvc pvc-analytics -n default \
    -o jsonpath='{.status.phase}' 2>/dev/null)
  [ "$PVC_STATUS" = "Bound" ] \
    && _pass "PVC 'pvc-analytics' is Bound" \
    || _fail "PVC 'pvc-analytics' is '$PVC_STATUS', expected Bound"

  # Pod
  POD_STATUS=$(kubectl get pod analytics-pod -n default \
    -o jsonpath='{.status.phase}' 2>/dev/null)
  [ "$POD_STATUS" = "Running" ] \
    && _pass "Pod 'analytics-pod' is Running" \
    || _fail "Pod 'analytics-pod' is '$POD_STATUS'"

  MOUNT=$(kubectl get pod analytics-pod -n default \
    -o jsonpath='{.spec.volumes[0].persistentVolumeClaim.claimName}' 2>/dev/null)
  [ "$MOUNT" = "pvc-analytics" ] \
    && _pass "Pod uses PVC 'pvc-analytics'" \
    || _fail "Pod PVC is '$MOUNT', expected 'pvc-analytics'"

  _result "Q11"
}

check_q12() {
  _header "Q12 Checker — Pod on Controlplane Node"

  if kubectl get pod nginx-critical -n default &>/dev/null; then
    _pass "Pod 'nginx-critical' exists"
  else
    _fail "Pod 'nginx-critical' not found"
    _result "Q12"; return
  fi

  NODE=$(kubectl get pod nginx-critical -n default \
    -o jsonpath='{.spec.nodeName}' 2>/dev/null)
  CONTROL=$(kubectl get nodes --no-headers | grep "control-plane\|master" \
    | awk '{print $1}' | head -1)

  [ "$NODE" = "$CONTROL" ] \
    && _pass "Pod is scheduled on controlplane node ($CONTROL)" \
    || _fail "Pod is on '$NODE', expected controlplane '$CONTROL'"

  STATUS=$(kubectl get pod nginx-critical -n default \
    -o jsonpath='{.status.phase}' 2>/dev/null)
  [ "$STATUS" = "Running" ] \
    && _pass "Pod is Running" \
    || _fail "Pod is '$STATUS' — check toleration and nodeSelector"

  _result "Q12"
}

check_q13() {
  _header "Q13 Checker — Secret + Pod Environment Variables"

  # Secret
  if kubectl get secret db-secret-xxdf -n default &>/dev/null; then
    _pass "Secret 'db-secret-xxdf' exists"
  else
    _fail "Secret 'db-secret-xxdf' not found"
  fi

  for key in DB_Host DB_User DB_Password; do
    VAL=$(kubectl get secret db-secret-xxdf -n default \
      -o jsonpath="{.data.$key}" 2>/dev/null | base64 -d 2>/dev/null)
    if [ -n "$VAL" ]; then
      _pass "Secret key '$key' exists"
    else
      _fail "Secret key '$key' not found"
    fi
  done

  # Pod
  POD_STATUS=$(kubectl get pod db-pod -n default \
    -o jsonpath='{.status.phase}' 2>/dev/null)
  [ "$POD_STATUS" = "Running" ] \
    && _pass "Pod 'db-pod' is Running" \
    || _fail "Pod 'db-pod' is '$POD_STATUS'"

  # Check env from secret
  ENV_REF=$(kubectl get pod db-pod -n default -o json 2>/dev/null | \
    python3 -c "
import sys,json
d=json.load(sys.stdin)
envs=d['spec']['containers'][0].get('envFrom',[])
env=d['spec']['containers'][0].get('env',[])
refs=[e.get('valueFrom',{}).get('secretKeyRef',{}).get('name','') for e in env]
froms=[e.get('secretRef',{}).get('name','') for e in envs]
print('|'.join(refs+froms))
" 2>/dev/null)
  echo "$ENV_REF" | grep -q "db-secret-xxdf" \
    && _pass "Pod references secret 'db-secret-xxdf' for env vars" \
    || _fail "Pod does not reference 'db-secret-xxdf' — check envFrom or env[].valueFrom"

  _result "Q13"
}

check_q14() {
  _header "Q14 Checker — Cluster Upgrade to 1.30"

  SERVER_VER=$(kubectl version -o json 2>/dev/null | \
    python3 -c "import sys,json; d=json.load(sys.stdin); print(d['serverVersion']['gitVersion'])" 2>/dev/null)
  echo "$SERVER_VER" | grep -q "v1.30" \
    && _pass "API Server is running v1.30 ($SERVER_VER)" \
    || _fail "API Server version is '$SERVER_VER', expected v1.30.x"

  # Check all nodes are on 1.30
  NODES=$(kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}={.status.nodeInfo.kubeletVersion}{"\n"}{end}' 2>/dev/null)
  while IFS= read -r line; do
    NODE_NAME=$(echo "$line" | cut -d= -f1)
    NODE_VER=$(echo "$line" | cut -d= -f2)
    echo "$NODE_VER" | grep -q "v1.30" \
      && _pass "Node '$NODE_NAME' kubelet is $NODE_VER" \
      || _fail "Node '$NODE_NAME' kubelet is '$NODE_VER', expected v1.30.x"
  done <<< "$NODES"

  # Check all nodes are Ready
  NOT_READY=$(kubectl get nodes --no-headers | grep -v "Ready" | grep "NotReady" | wc -l)
  [ "$NOT_READY" -eq 0 ] \
    && _pass "All nodes are Ready after upgrade" \
    || _fail "$NOT_READY node(s) are NotReady — check kubelet status"

  _result "Q14"
}

check_q15() {
  _header "Q15 Checker — kube-proxy ConfigMap Fix"

  # Check configmap mode is valid
  MODE=$(kubectl get configmap kube-proxy -n kube-system \
    -o jsonpath='{.data.config\.conf}' 2>/dev/null | grep "^mode:" | awk '{print $2}' | tr -d '"')
  VALID_MODES=("" "iptables" "ipvs" "nftables")
  IS_VALID=false
  for m in "${VALID_MODES[@]}"; do
    [ "$MODE" = "$m" ] && IS_VALID=true
  done

  $IS_VALID \
    && _pass "kube-proxy ConfigMap mode is valid: '$MODE'" \
    || _fail "kube-proxy ConfigMap mode is '$MODE' — invalid value, fix it to '' or 'iptables'"

  # Check kube-proxy pods are running
  RUNNING=$(kubectl get pods -n kube-system -l k8s-app=kube-proxy \
    --no-headers 2>/dev/null | grep -c "Running")
  TOTAL=$(kubectl get pods -n kube-system -l k8s-app=kube-proxy \
    --no-headers 2>/dev/null | wc -l)

  [ "$RUNNING" -eq "$TOTAL" ] && [ "$TOTAL" -gt 0 ] \
    && _pass "All $TOTAL kube-proxy pod(s) are Running" \
    || _fail "kube-proxy pods Running: $RUNNING/$TOTAL — restart after fixing ConfigMap"

  _info "After editing ConfigMap: kubectl rollout restart daemonset/kube-proxy -n kube-system"

  _result "Q15"
}

check_q16() {
  _header "Q16 Checker — Ingress Resource"

  if kubectl get ingress minimal-ingress -n default &>/dev/null; then
    _pass "Ingress 'minimal-ingress' exists"
  else
    _fail "Ingress 'minimal-ingress' not found in namespace 'default'"
    _result "Q16"; return
  fi

  ING=$(kubectl get ingress minimal-ingress -n default -o json 2>/dev/null)

  CLASS=$(echo "$ING" | python3 -c \
    "import sys,json; d=json.load(sys.stdin); print(d['spec'].get('ingressClassName',''))" 2>/dev/null)
  [ "$CLASS" = "nginx" ] \
    && _pass "ingressClassName is 'nginx'" \
    || _fail "ingressClassName is '$CLASS', expected 'nginx'"

  PATH_VAL=$(echo "$ING" | python3 -c \
    "import sys,json; d=json.load(sys.stdin)
rules=d['spec'].get('rules',[{}])
paths=rules[0].get('http',{}).get('paths',[{}])
print(paths[0].get('path',''))" 2>/dev/null)
  [ "$PATH_VAL" = "/wear" ] \
    && _pass "Path is '/wear'" \
    || _fail "Path is '$PATH_VAL', expected '/wear'"

  PATH_TYPE=$(echo "$ING" | python3 -c \
    "import sys,json; d=json.load(sys.stdin)
rules=d['spec'].get('rules',[{}])
paths=rules[0].get('http',{}).get('paths',[{}])
print(paths[0].get('pathType',''))" 2>/dev/null)
  [ "$PATH_TYPE" = "Prefix" ] \
    && _pass "PathType is 'Prefix'" \
    || _fail "PathType is '$PATH_TYPE', expected 'Prefix'"

  SVC=$(echo "$ING" | python3 -c \
    "import sys,json; d=json.load(sys.stdin)
rules=d['spec'].get('rules',[{}])
paths=rules[0].get('http',{}).get('paths',[{}])
b=paths[0].get('backend',{}).get('service',{})
print(b.get('name','') + ':' + str(b.get('port',{}).get('number','')))" 2>/dev/null)
  [ "$SVC" = "wear-service:8080" ] \
    && _pass "Backend service is 'wear-service:8080'" \
    || _fail "Backend is '$SVC', expected 'wear-service:8080'"

  _result "Q16"
}

# ============================================================
# HINTS
# ============================================================
hints() {
  case $1 in
    1)  echo -e "\n${YELLOW}Q1 Hint:${NC}
  kubectl create serviceaccount pvviewer -n default
  kubectl create clusterrole pvviewer-role --verb=list --resource=persistentvolumes
  kubectl create clusterrolebinding pvviewer-role-binding --clusterrole=pvviewer-role --serviceaccount=default:pvviewer" ;;
    2)  echo -e "\n${YELLOW}Q2 Hint:${NC}
  kubectl run non-root-pod --image=nginx:alpine --dry-run=client -o yaml > pod.yaml
  Add securityContext.runAsUser=1000 and securityContext.fsGroup=2000 under spec:" ;;
    3)  echo -e "\n${YELLOW}Q3 Hint:${NC}
  ETCDCTL_API=3 etcdctl snapshot save /opt/etcd-backup.db \\
    --endpoints=https://127.0.0.1:2379 \\
    --cacert=/etc/kubernetes/pki/etcd/ca.crt \\
    --cert=/etc/kubernetes/pki/etcd/server.crt \\
    --key=/etc/kubernetes/pki/etcd/server.key" ;;
    4)  echo -e "\n${YELLOW}Q4 Hint:${NC}
  Use podSelector matchLabels run=np-test-1
  Add ingress from podSelector run=np-test-2 on port 80" ;;
    5)  echo -e "\n${YELLOW}Q5 Hint:${NC}
  kubectl describe pod app → PVC not bound
  kubectl describe pvc app-pvc → storageClass broken-storage-class
  Fix: Create a PV with storageClassName=broken-storage-class
  OR: patch PVC to use a valid storageClass (delete and recreate)" ;;
    6)  echo -e "\n${YELLOW}Q6 Hint:${NC}
  kubectl create deployment hr-web-app --image=kodekloud/webapp-color --replicas=2
  kubectl expose deployment hr-web-app --name=hr-web-app-service --type=NodePort --port=8080 --dry-run=client -o yaml
  Then manually set nodePort: 30082 in the YAML" ;;
    7)  echo -e "\n${YELLOW}Q7 Hint:${NC}
  kubectl create clusterrole deployment-clusterrole --verb=create --resource=deployments,daemonsets,statefulsets
  kubectl create sa cicd-token -n app-team1
  kubectl create clusterrolebinding --clusterrole=deployment-clusterrole --serviceaccount=app-team1:cicd-token" ;;
    8)  echo -e "\n${YELLOW}Q8 Hint:${NC}
  ssh node01
  systemctl status kubelet
  systemctl start kubelet && systemctl enable kubelet
  journalctl -u kubelet -n 30 (if it fails to start)" ;;
    9)  echo -e "\n${YELLOW}Q9 Hint:${NC}
  ETCDCTL_API=3 etcdctl snapshot restore /opt/etcd-backup.db --data-dir=/var/lib/etcd-from-backup
  Edit /etc/kubernetes/manifests/etcd.yaml:
    --data-dir=/var/lib/etcd-from-backup
    volumes hostPath path: /var/lib/etcd-from-backup
    volumeMounts mountPath: /var/lib/etcd-from-backup" ;;
    10) echo -e "\n${YELLOW}Q10 Hint:${NC}
  kubectl scale deployment guestbook --replicas=5" ;;
    11) echo -e "\n${YELLOW}Q11 Hint:${NC}
  Create PV with hostPath /pv/data-analytics, 100Mi, ReadWriteMany
  Create PVC requesting 100Mi, ReadWriteMany
  Create Pod with volume using pvc-analytics, mountPath /var/analytics" ;;
    12) echo -e "\n${YELLOW}Q12 Hint:${NC}
  kubectl describe node controlplane → look for Taints
  Add tolerations matching the taint
  Add nodeSelector: kubernetes.io/hostname: controlplane" ;;
    13) echo -e "\n${YELLOW}Q13 Hint:${NC}
  kubectl create secret generic db-secret-xxdf \\
    --from-literal=DB_Host=sql01 --from-literal=DB_User=root --from-literal=DB_Password=password123
  In Pod spec use envFrom: - secretRef: name: db-secret-xxdf" ;;
    14) echo -e "\n${YELLOW}Q14 Hint:${NC}
  apt-get update && apt-get install -y kubeadm=1.30.0-00
  kubeadm upgrade apply v1.30.0
  apt-get install -y kubelet=1.30.0-00 kubectl=1.30.0-00
  systemctl daemon-reload && systemctl restart kubelet
  Then repeat for node01 after drain/uncordon" ;;
    15) echo -e "\n${YELLOW}Q15 Hint:${NC}
  kubectl edit configmap kube-proxy -n kube-system
  Find mode: brokenmode → change to mode: \"\"
  kubectl rollout restart daemonset/kube-proxy -n kube-system" ;;
    16) echo -e "\n${YELLOW}Q16 Hint:${NC}
  apiVersion: networking.k8s.io/v1
  kind: Ingress
  metadata:
    name: minimal-ingress
  spec:
    ingressClassName: nginx
    rules:
    - http:
        paths:
        - path: /wear
          pathType: Prefix
          backend:
            service:
              name: wear-service
              port:
                number: 8080" ;;
    *) echo "Usage: bash cka-exam.sh hint <1-16>" ;;
  esac
  echo ""
}

# ============================================================
# SCORE BOARD
# ============================================================
show_score() {
  _header "CKA Mock Exam — Score Board"
  if [ ! -f $SCORE_FILE ]; then
    echo -e "  No answers checked yet. Run: bash cka-exam.sh check <1-16>"
    echo ""
    return
  fi

  TOTAL_PASS=0
  TOTAL_FAIL=0
  TOTAL_SKIP=0

  for i in $(seq 1 16); do
    RESULT=$(grep "^Q$i:" $SCORE_FILE | tail -1 | cut -d: -f2)
    case $RESULT in
      PASS) echo -e "  Q$i  ${GREEN}✅ PASS${NC}"; ((TOTAL_PASS++)) ;;
      FAIL) echo -e "  Q$i  ${RED}❌ FAIL${NC}"; ((TOTAL_FAIL++)) ;;
      *)    echo -e "  Q$i  ${YELLOW}⬜ NOT CHECKED${NC}"; ((TOTAL_SKIP++)) ;;
    esac
  done

  echo ""
  echo -e "  ${BOLD}Result: $TOTAL_PASS/16 passed | $TOTAL_FAIL failed | $TOTAL_SKIP not attempted${NC}"
  PERCENT=$(( TOTAL_PASS * 100 / 16 ))
  if [ "$PERCENT" -ge 66 ]; then
    echo -e "  ${GREEN}${BOLD}  Score: $PERCENT% — PASS threshold met 🎉${NC}"
  else
    echo -e "  ${RED}${BOLD}  Score: $PERCENT% — Need 66% to pass. Keep going!${NC}"
  fi
  echo ""
}

# ============================================================
# ENTRYPOINT
# ============================================================
case $1 in
  setup) setup_environment ;;
  check)
    case $2 in
      1)  check_q1  ;;
      2)  check_q2  ;;
      3)  check_q3  ;;
      4)  check_q4  ;;
      5)  check_q5  ;;
      6)  check_q6  ;;
      7)  check_q7  ;;
      8)  check_q8  ;;
      9)  check_q9  ;;
      10) check_q10 ;;
      11) check_q11 ;;
      12) check_q12 ;;
      13) check_q13 ;;
      14) check_q14 ;;
      15) check_q15 ;;
      16) check_q16 ;;
      *)  echo "Usage: bash cka-exam.sh check <1-16>" ;;
    esac ;;
  hint)  hints "$2" ;;
  score) show_score ;;
  *)
    echo ""
    echo -e "${CYAN}${BOLD}  CKA Mock Exam — KillerCoda Edition${NC}"
    echo ""
    echo -e "  ${BOLD}Commands:${NC}"
    echo "    bash cka-exam.sh setup          → prepare environment (run once)"
    echo "    bash cka-exam.sh check <1-16>   → check your answer"
    echo "    bash cka-exam.sh hint  <1-16>   → get a hint"
    echo "    bash cka-exam.sh score          → see your total score"
    echo ""
    ;;
esac
