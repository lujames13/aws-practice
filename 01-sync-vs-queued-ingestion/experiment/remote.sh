#!/usr/bin/env bash
# Runs on the load generator. Both paths get the same load at the same time.
# usage: remote.sh <api_url> <queue_url> <bucket> <rounds> <scale> <region>
set -euo pipefail
API_URL=$1 QUEUE_URL=$2 BUCKET=$3 ROUNDS=$4 SCALE=$5
export AWS_DEFAULT_REGION=$6
ulimit -n 65535
OUT=/tmp/results; rm -rf "$OUT"; mkdir -p "$OUT"; cd "$OUT"

depth() {
  aws sqs get-queue-attributes --queue-url "$QUEUE_URL" --output text \
    --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible \
    --query 'Attributes.[ApproximateNumberOfMessages,ApproximateNumberOfMessagesNotVisible]' |
    awk '{print $1 + $2}'
}

for round in $(seq 1 "$ROUNDS"); do
  # DynamoDB banks up to 300 s of unused capacity. Start every round with it full.
  sleep "$(awk "BEGIN {print int(300 * $SCALE)}")"
  pids=()
  for target in direct queued; do
    run="r$round-$target"
    k6 run --quiet --no-usage-report --log-format raw --log-output "file=$OUT/$run.csv" \
      -e "API_URL=$API_URL" -e "TARGET=$target" -e "RUN=$run" -e "SCALE=$SCALE" \
      -e "SUMMARY=$OUT/$run.json" /tmp/load.js >"$OUT/$run.out" 2>&1 &
    pids+=($!)
  done
  # The depth is approximate, so require several consecutive zeros.
  zeros=0 deadline=$((SECONDS + 2400))
  while [ "$zeros" -lt 6 ] && [ "$SECONDS" -lt "$deadline" ]; do
    n=$(depth); echo "$(date +%s%3N),$n" >>"$OUT/r$round-depth.csv"
    if [ "$n" -eq 0 ] && ! kill -0 "${pids[1]}" 2>/dev/null; then zeros=$((zeros + 1)); else zeros=0; fi
    sleep 5
  done
  for pid in "${pids[@]}"; do wait "$pid"; done
  [ "$zeros" -ge 6 ] || { echo "queue did not drain in round $round" >&2; exit 1; }
  aws s3 cp --quiet --recursive "$OUT" "s3://$BUCKET/results/"
  echo "round $round done"
done
