#!/usr/bin/env bash
# Runs on the load generator. The paths take turns, because they share the account's
# Lambda concurrency limit and would otherwise slow each other down.
# usage: remote.sh <api_url> <queue_url> <bucket> <rounds> <scale> <region>
set -euo pipefail
API_URL=$1 QUEUE_URL=$2 BUCKET=$3 ROUNDS=$4 SCALE=$5
export AWS_DEFAULT_REGION=$6
ulimit -n 65535
STAMP=$(date +%s) # keeps request IDs unique when the experiment is repeated
OUT=/tmp/results; rm -rf "$OUT"; mkdir -p "$OUT"; cd "$OUT"

depth() {
  aws sqs get-queue-attributes --queue-url "$QUEUE_URL" --output text \
    --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible \
    --query 'Attributes.[ApproximateNumberOfMessages,ApproximateNumberOfMessagesNotVisible]' |
    awk '{print $1 + $2}'
}

load() { # run name, target
  k6 run --quiet --no-usage-report --log-format raw --log-output "file=$OUT/$1.csv" \
    -e "API_URL=$API_URL" -e "TARGET=$2" -e "RUN=$STAMP-$1" -e "SCALE=$SCALE" \
    -e "SUMMARY=$OUT/$1.json" /tmp/load.js >"$OUT/$1.out" 2>&1
}

# DynamoDB banks up to 300 s of unused capacity, so start with it full. Later rounds
# need no extra rest: the direct table is idle for longer than that during the queued turn.
sleep "$(awk "BEGIN {print int(300 * $SCALE)}")"

for round in $(seq 1 "$ROUNDS"); do
  load "r$round-direct" direct

  load "r$round-queued" queued &
  pid=$!
  # The depth is approximate, so require several consecutive zeros.
  zeros=0 deadline=$((SECONDS + 2400))
  while [ "$zeros" -lt 6 ] && [ "$SECONDS" -lt "$deadline" ]; do
    n=$(depth); echo "$(date +%s%3N),$n" >>"$OUT/r$round-depth.csv"
    if [ "$n" -eq 0 ] && ! kill -0 "$pid" 2>/dev/null; then zeros=$((zeros + 1)); else zeros=0; fi
    sleep 5
  done
  wait "$pid"
  [ "$zeros" -ge 6 ] || { echo "queue did not drain in round $round" >&2; exit 1; }
  aws s3 cp --quiet --recursive "$OUT" "s3://$BUCKET/results/"
  echo "round $round done"
done
