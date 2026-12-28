#!/usr/bin/env bash
# Run the experiment on the load generator, then analyse it locally.
# Full run: about 80 minutes. Smoke test: ROUNDS=1 SCALE=0.05 make test
set -euo pipefail
cd "$(dirname "$0")"
export AWS_PAGER=""
ROUNDS="${ROUNDS:-3}" SCALE="${SCALE:-1}" REGION="${AWS_REGION:-us-east-1}"
export AWS_REGION="$REGION"

config="$(terraform -chdir=../terraform output -json experiment)"
get() { python3 -c 'import json,sys; print(json.loads(sys.argv[1])[sys.argv[2]])' "$config" "$1"; }
API_URL="$(get api_url)" BUCKET="$(get bucket)" INSTANCE="$(get instance_id)" QUEUE_URL="$(get queue_url)"

echo "Waiting for the load generator"
for _ in $(seq 60); do
  state="$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$INSTANCE" \
    --query 'InstanceInformationList[0].PingStatus' --output text)"
  [ "$state" = Online ] && break
  sleep 5
done
[ "$state" = Online ] || { echo "load generator is not online" >&2; exit 1; }

params="$(python3 - "$BUCKET" "$API_URL" "$QUEUE_URL" "$ROUNDS" "$SCALE" "$REGION" <<'PY'
import json, shlex, sys
bucket, *rest = sys.argv[1:]
api, queue, rounds, scale, region = rest
args = " ".join(map(shlex.quote, [api, queue, bucket, rounds, scale, region]))
print(json.dumps({"executionTimeout": ["9000"], "commands": [
    "set -e", "cloud-init status --wait >/dev/null", "command -v /usr/local/bin/k6",
    f"for f in load.js remote.sh; do aws s3 cp --quiet s3://{bucket}/scripts/$f /tmp/$f --region {region}; done",
    f"PATH=/usr/local/bin:$PATH bash /tmp/remote.sh {args}",
]}))
PY
)"
command_id="$(aws ssm send-command --instance-ids "$INSTANCE" --document-name AWS-RunShellScript \
  --parameters "$params" --query Command.CommandId --output text)"
started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "Running $ROUNDS round(s)"
while :; do
  sleep 10
  [ "$SECONDS" -lt 9600 ] || { echo "timed out waiting for the load generator" >&2; exit 1; }
  status="$(aws ssm get-command-invocation --command-id "$command_id" --instance-id "$INSTANCE" \
    --query Status --output text 2>/dev/null || echo Pending)"
  case "$status" in
    Success) break ;;
    Pending | InProgress | Delayed) ;;
    *) aws ssm get-command-invocation --command-id "$command_id" --instance-id "$INSTANCE" \
         --query '[StandardOutputContent,StandardErrorContent]' --output text >&2; exit 1 ;;
  esac
done

mkdir -p raw && find raw -type f -delete
aws s3 cp --quiet --recursive "s3://$BUCKET/results/" raw/
uv run --script collect.py --start "$started"
uv run --script analyze.py
