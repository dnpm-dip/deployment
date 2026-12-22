#!/bin/bash
# End-to-end check of the client certificate check by Authup.
#
# Starts the real compose setup from a copy of the repository, under a project
# name, on ports and in a network of its own, with certificates of a CA created
# here. Everything it starts is removed at the end, volumes included.
#
# Needs docker (compose), openssl, curl and python3. KEEP_STACK=1 leaves the
# setup running for a look at it.
set -euo pipefail

repository=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
workDirectory=$(mktemp -d)
project="dnpm-certificate-check-$$"
pki="$workDirectory/test-pki"
started=0
failed=0
passed=0

compose() {
  (cd "$workDirectory" && docker compose --project-name "$project" "$@")
}

cleanup() {
  status=$?
  trap - EXIT
  if [ "${KEEP_STACK:-0}" = 1 ]; then
    echo "The setup was kept: project $project in $workDirectory"
    exit "$status"
  fi
  if [ "$started" = 1 ]; then
    if [ "$status" != 0 ]; then
      compose logs --tail 40 authup nginx 2>&1 || true
    fi
    # Only what this project started
    compose --profile polling down --volumes --remove-orphans > /dev/null 2>&1 || true
  fi
  rm -rf "$workDirectory"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

freePort() {
  local port=$1
  while (exec 3<> "/dev/tcp/127.0.0.1/$port") 2> /dev/null; do port=$((port + 1)); done
  echo "$port"
}

expect() {
  local label=$1 expected=$2 actual=$3
  if [ "$expected" = "$actual" ]; then
    passed=$((passed + 1))
    printf 'ok    %-88s expected %s, got %s\n' "$label" "$expected" "$actual"
  else
    failed=$((failed + 1))
    printf 'FAIL  %-88s expected %s, got %s\n' "$label" "$expected" "$actual"
  fi
}

expectNot() {
  local label=$1 unexpected=$2 actual=$3
  case " $unexpected " in
    *" $actual "*)
      failed=$((failed + 1))
      printf 'FAIL  %-88s expected none of %s, got %s\n' "$label" "$unexpected" "$actual"
      ;;
    *)
      passed=$((passed + 1))
      printf 'ok    %-88s expected none of %s, got %s\n' "$label" "$unexpected" "$actual"
      ;;
  esac
}

# status <certificate name or "none"> <path> [curl arguments]: the status of a call on the HTTPS port
status() {
  local certificate=$1 path=$2
  shift 2
  local arguments=()
  if [ "$certificate" != none ]; then
    arguments=(--cert "$pki/$certificate.crt" --key "$pki/$certificate.key")
  fi
  curl --silent --insecure --path-as-is --max-time 120 --output /dev/null --write-out '%{http_code}' \
    ${arguments[@]+"${arguments[@]}"} "$@" "https://localhost:$httpsPort$path" || true
}

# The status of a call from inside the compose network
statusInside() {
  compose exec -T nginx curl --silent --max-time 60 --output /dev/null --write-out '%{http_code}' "$1" || true
}

waitFor() {
  local label=$1 seconds=$2
  shift 2
  local end=$((SECONDS + seconds))
  until "$@"; do
    if [ "$SECONDS" -ge "$end" ]; then
      echo "Gave up waiting for $label after $seconds seconds"
      return 1
    fi
    sleep 3
  done
}

openRoutesAnswer() {
  local path code
  for path in "${openPaths[@]}"; do
    code=$(status none "$path")
    case "$code" in 000 | 5*) return 1 ;; esac
  done
}

authupUrl() { echo "https://localhost:$httpsPort/auth"; }
readJson() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)" 2> /dev/null || echo '?'; }
# A call of Authup's API as the administrator
api() {
  local token
  token=$(curl --silent --insecure --max-time 60 "$(authupUrl)/token" \
    --data grant_type=password --data username=admin --data password=start123 | readJson "d['access_token']")
  curl --silent --insecure --max-time 60 --header "Authorization: Bearer $token" "$@"
}

subjectOf() {
  # As Authup's provisioning guide prints it
  openssl x509 -in "$1" -noout -subject \
    -nameopt esc_2253,esc_ctrl,utf8,sep_comma_plus_space,oid | sed 's/^subject= *//'
}

# --- A copy of the repository, as a site has it after init.sh ----------------------

(cd "$repository" && git ls-files -z --cached --others --exclude-standard) |
  (cd "$repository" && tar --null --files-from - -cf -) | tar -C "$workDirectory" -xf -

cd "$workDirectory"
./init.sh

# --- Certificates ------------------------------------------------------------

mkdir -p "$pki/ca-db"

authority() {
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 2 \
    -subj "$2" -addext 'basicConstraints=critical,CA:TRUE' \
    -keyout "$pki/$1.key" -out "$pki/$1.crt" 2> /dev/null
}

leaf() {
  local name=$1 issuer=$2 subject=$3
  openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
    -subj "$subject" -keyout "$pki/$name.key" -out "$pki/$name.csr" 2> /dev/null
  openssl x509 -req -in "$pki/$name.csr" -CA "$pki/$issuer.crt" -CAkey "$pki/$issuer.key" \
    -CAcreateserial -days 2 -out "$pki/$name.crt" 2> /dev/null
}

authority site-ca '/C=DE/O=Test Site/CN=Test Site CA'
authority other-ca '/C=DE/O=Somebody Else/CN=Other CA'

leaf etl site-ca '/C=DE/O=Test Site/CN=etl'
leaf broker site-ca '/C=DE/O=Test Broker/CN=broker'
leaf unknown site-ca '/C=DE/O=Test Site/CN=unknown'
leaf etl-other-ca other-ca '/C=DE/O=Test Site/CN=etl'

# The subject of the ETL certificate again, valid until 2021
cat > "$pki/ca.cnf" << EOF
[ca]
default_ca = site
[site]
database = $pki/ca-db/index.txt
new_certs_dir = $pki/ca-db
serial = $pki/ca-db/serial
certificate = $pki/site-ca.crt
private_key = $pki/site-ca.key
default_md = sha256
policy = any
preserve = yes
unique_subject = no
[any]
countryName = optional
organizationName = optional
commonName = supplied
EOF
: > "$pki/ca-db/index.txt"
echo 1000 > "$pki/ca-db/serial"
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -subj '/C=DE/O=Test Site/CN=etl' -keyout "$pki/expired.key" -out "$pki/expired.csr" 2> /dev/null
openssl ca -batch -config "$pki/ca.cnf" -notext -startdate 20200101000000Z -enddate 20210101000000Z \
  -in "$pki/expired.csr" -out "$pki/expired.crt" 2> /dev/null

# The CA of the site is named to callers, the other CA is not
cat "$pki/site-ca.crt" >> certs/client-ca-hints.pem

# --- Provisioning of the test: the versioned dnpm.yaml stays as it is ---------

indent() { sed 's/^/              /' "$1"; }

cat > "$pki/site.yaml" << EOF
realms:
  - attributes:
      name: master
    relations:
      trustAnchors:
        - attributes:
            name: site-ca
            certificate: |
$(indent "$pki/site-ca.crt")
        - attributes:
            name: other-ca
            certificate: |
$(indent "$pki/other-ca.crt")
      clients:
        - strategy: { type: createOnly }
          attributes: { name: dnpm-broker, authMethod: tls }
          relations:
            globalPermissions: [dnpm_peer2peer]
            certificateIdentities:
              # dnpm-ca comes from dnpm.yaml: an anchor of another file
              - attributes: { trustAnchor: dnpm-ca, type: subject, value: "C=DE, O=Not The Broker, CN=placeholder" }
              - attributes: { trustAnchor: site-ca, type: subject, value: "$(subjectOf "$pki/broker.crt")" }
        - strategy: { type: createOnly }
          attributes: { name: etl, authMethod: tls }
          relations:
            globalPermissions: [dnpm_etl]
            certificateIdentities:
              - attributes: { trustAnchor: site-ca, type: subject, value: "$(subjectOf "$pki/etl.crt")" }
EOF

# The site expects uploads of 5 MB: the gateway's own limit is raised as the
# README describes ("Payload size"); the template ships 2MB
sed -i.bak 's/^\( *http.parser.maxMemoryBuffer=\).*/\110MB/' backend-config/production.conf
rm backend-config/production.conf.bak
grep -q 'maxMemoryBuffer=10MB' backend-config/production.conf

# --- Start without the switch --------------------------------------------------

httpsPort=$(freePort 20443)
httpPort=$(freePort 20080)

cat > .env << EOF
BACKEND_LOCAL_SITE=UKx:SiteName
BASE_URL=https://localhost:$httpsPort
HTTPS_PORT=$httpsPort
HTTP_PORT=$httpPort
PULL_POLICY=${PULL_POLICY:-missing}
NETWORK_NAME=dnpmtest$$
NETWORK_SUBNET=${TEST_NETWORK_SUBNET:-172.31.253.0/24}
BACKEND_MTB_RANDOM_DATA=5
BACKEND_RD_RANDOM_DATA=5
EOF

openPaths=(/api/ /api/coding/codesystems /api/mtb/sites / /auth/)
machinePaths=(/api/peer2peer/status /api/mtb/peer2peer/status /api/rd/peer2peer/status
  /api/mtb/etl/mvh/submissions /api/rd/etl/mvh/submissions
  /api/mtb/controlling/x /api/rd/controlling/x)

echo "Starting the setup without the switch (project $project, HTTPS port $httpsPort) ..."
started=1
# MySQL answers its health check on the socket while it still initialises a
# fresh volume, and restarts afterwards. Wait for the server that listens on
# the network, or Authup may connect in between and fail its first start.
compose up --detach --wait --wait-timeout 300 mysql > "$workDirectory/up.log" 2>&1 || { cat "$workDirectory/up.log"; exit 1; }
for _ in $(seq 1 120); do
  if compose exec -T mysql mysqladmin ping -h 127.0.0.1 --silent > /dev/null 2>&1; then break; fi
  sleep 1
done

compose up --detach --wait --wait-timeout 900 > "$workDirectory/up.log" 2>&1 || { cat "$workDirectory/up.log"; exit 1; }
waitFor 'the open routes' 300 openRoutesAnswer

openBefore=()
for path in "${openPaths[@]}"; do openBefore+=("$(status none "$path")"); done

# --- Switch on -----------------------------------------------------------------

echo 'COMPOSE_FILE=docker-compose.yml:docker-compose.authup-certificates.yml' >> .env

echo 'Starting the setup with the switch ...'
compose up --detach --wait --wait-timeout 900 > "$workDirectory/up.log" 2>&1 || { cat "$workDirectory/up.log"; exit 1; }
waitFor 'the open routes' 300 openRoutesAnswer

echo
echo '== The files as init.sh leaves them: Authup starts, nobody is let in yet'
expect 'trust anchor dnpm-ca of dnpm.yaml exists' 1 \
  "$(api "$(authupUrl)/trust-anchors?filter%5Bname%5D=dnpm-ca" | readJson "len(d['data'])")"
expect 'broker certificate, no client yet: GET /api/peer2peer/status' 401 "$(status broker /api/peer2peer/status)"
expect 'ETL certificate, no client yet: GET /api/mtb/etl/mvh/submissions' 401 "$(status etl /api/mtb/etl/mvh/submissions)"

cp "$pki/site.yaml" authup/provisioning/site.yaml
compose restart authup > /dev/null 2>&1
compose up --detach --wait --wait-timeout 300 authup > /dev/null 2>&1
waitFor 'the open routes' 300 openRoutesAnswer

echo
echo '== Provisioning: dnpm.yaml and the site.yaml of the test are both loaded'
expect 'permission dnpm_etl carries system.default' system.default \
  "$(api "$(authupUrl)/permission-policies?filter%5BpermissionId%5D=$(api "$(authupUrl)/permissions/dnpm_etl" | readJson "d['data']['id']")&include=policy" |
    readJson "','.join(p['policy']['name'] for p in d['data'])")"
brokerId=$(api "$(authupUrl)/clients/dnpm-broker" | readJson "d['data']['id']")
expect 'client dnpm-broker of site.yaml has its identity below dnpm-ca and the one below site-ca' 2 \
  "$(api "$(authupUrl)/client-certificate-identities?filter%5BclientId%5D=$brokerId" | readJson "len(d['data'])")"

echo
echo '== The ETL certificate'
expect 'ETL certificate: GET /api/mtb/etl/mvh/submissions' 200 "$(status etl /api/mtb/etl/mvh/submissions)"
expect 'ETL certificate: GET /api/peer2peer/status' 403 "$(status etl /api/peer2peer/status)"
expect 'ETL certificate: GET /api/mtb/peer2peer/status' 403 "$(status etl /api/mtb/peer2peer/status)"
expect 'ETL certificate: GET /api/mtb/controlling/x' 403 "$(status etl /api/mtb/controlling/x)"
expect 'ETL certificate: GET /api/rd/controlling/x' 403 "$(status etl /api/rd/controlling/x)"

echo
echo '== The broker certificate'
expect 'broker certificate: GET /api/peer2peer/status' 200 "$(status broker /api/peer2peer/status)"
expect 'broker certificate: GET /api/rd/peer2peer/mvh/submissions' 200 "$(status broker /api/rd/peer2peer/mvh/submissions)"
expect 'broker certificate: GET /api/mtb/etl/mvh/submissions' 403 "$(status broker /api/mtb/etl/mvh/submissions)"
expect 'broker certificate: GET /api/rd/etl/mvh/submissions' 403 "$(status broker /api/rd/etl/mvh/submissions)"

echo
echo '== No certificate, an unknown subject, the same subject from another CA'
for path in "${machinePaths[@]}"; do
  expect "no certificate: GET $path" 401 "$(status none "$path")"
  expect "unknown subject: GET $path" 401 "$(status unknown "$path")"
  expect "ETL subject from another CA: GET $path" 401 "$(status etl-other-ca "$path")"
done

echo
echo '== An expired certificate'
expect 'expired ETL certificate: GET /api/mtb/etl/mvh/submissions' 400 "$(status expired /api/mtb/etl/mvh/submissions)"

echo
echo '== A forged certificate header'
forged="X-Forwarded-Tls-Client-Cert: $(python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(open(sys.argv[1]).read(), safe=""))' "$pki/etl.crt")"
for path in "${machinePaths[@]}"; do
  expect "forged header, no certificate: GET $path" 401 "$(status none "$path" --header "$forged")"
done
expect 'forged header, no certificate: GET /auth/forward-auth?permission=dnpm_etl' 401 \
  "$(status none '/auth/forward-auth?permission=dnpm_etl' --header "$forged")"
expect 'forged header on the broker certificate: GET /api/mtb/etl/mvh/submissions' 403 \
  "$(status broker /api/mtb/etl/mvh/submissions --header "$forged")"
expect 'forged header on plain HTTP: GET /api/mtb/etl/mvh/submissions is not served' 301 \
  "$(curl --silent --max-time 60 --output /dev/null --write-out '%{http_code}' --header "$forged" \
    "http://localhost:$httpPort/api/mtb/etl/mvh/submissions" || true)"

echo
echo '== Other spellings of a path'
expect 'no certificate: GET /api/mtb/queries/..%2fetl/mvh/submissions' 401 "$(status none '/api/mtb/queries/..%2fetl/mvh/submissions')"
expect 'no certificate: GET /api/x%0A/../mtb/etl/mvh/submissions' 401 "$(status none '/api/x%0A/../mtb/etl/mvh/submissions')"

echo
echo '== Routes that are not listed'
expect 'ETL certificate: GET /api/new/etl/x' 404 "$(status etl /api/new/etl/x)"
expect 'ETL certificate: GET /_authup/etl' 404 "$(status etl /_authup/etl)"

echo
echo '== Open routes answer as without the switch'
for index in "${!openPaths[@]}"; do
  expect "GET ${openPaths[$index]}" "${openBefore[$index]}" "$(status none "${openPaths[$index]}")"
done

echo
echo '== A large upload'
head -c 5242880 /dev/zero | tr '\0' ' ' > "$pki/upload.json"
expectNot 'ETL certificate: POST 5 MB to /api/mtb/etl/patient-record:validate reaches the gateway' '000 401 403 404 413 500 502 504' \
  "$(status etl '/api/mtb/etl/patient-record:validate' --request POST --header 'Content-Type: application/json' --data-binary "@$pki/upload.json")"
expect 'no certificate: POST 5 MB to /api/mtb/etl/patient-record:validate' 401 \
  "$(status none '/api/mtb/etl/patient-record:validate' --request POST --header 'Content-Type: application/json' --data-binary "@$pki/upload.json")"

echo
echo '== The internal listener'
expect 'inside the network: GET http://nginx:8080/api/peer2peer/status' 200 "$(statusInside http://nginx:8080/api/peer2peer/status)"
expect 'inside the network: GET http://nginx:8080/api/mtb/etl/mvh/submissions' 404 "$(statusInside http://nginx:8080/api/mtb/etl/mvh/submissions)"
expect 'port 8080 is not published' '' "$(compose port nginx 8080 2> /dev/null || true)"

echo
echo '== The ETL client is deactivated'
etlId=$(api "$(authupUrl)/clients/etl" | readJson "d['data']['id']")
expect 'deactivating the client etl' False \
  "$(api --request POST --header 'Content-Type: application/json' --data '{"active":false}' "$(authupUrl)/clients/$etlId" | readJson "d['data']['active']")"
expect 'ETL certificate, client deactivated: GET /api/mtb/etl/mvh/submissions' 401 "$(status etl /api/mtb/etl/mvh/submissions)"
expect 'broker certificate, meanwhile: GET /api/peer2peer/status' 200 "$(status broker /api/peer2peer/status)"
compose restart authup > /dev/null 2>&1
compose up --detach --wait --wait-timeout 300 authup > /dev/null 2>&1
brokerAnswers() { [ "$(status broker /api/peer2peer/status)" = 200 ]; }
waitFor 'Authup after its restart' 120 brokerAnswers
expect 'ETL certificate, after a restart of Authup: GET /api/mtb/etl/mvh/submissions' 401 "$(status etl /api/mtb/etl/mvh/submissions)"

echo
echo '== Authup is stopped'
portalBefore=$(status none /)
compose stop authup > /dev/null 2>&1
for path in /api/peer2peer/status /api/rd/peer2peer/mvh/submissions /api/mtb/controlling/x; do
  expect "broker certificate, Authup stopped: GET $path" 500 "$(status broker "$path")"
done
expect 'ETL certificate, Authup stopped: GET /api/mtb/etl/mvh/submissions' 500 "$(status etl /api/mtb/etl/mvh/submissions)"
expect 'no certificate, Authup stopped: GET /api/mtb/etl/mvh/submissions' 500 "$(status none /api/mtb/etl/mvh/submissions)"
expect 'Authup stopped: GET / (portal)' "$portalBefore" "$(status none /)"

echo
echo "$passed passed, $failed failed"
[ "$failed" = 0 ]
