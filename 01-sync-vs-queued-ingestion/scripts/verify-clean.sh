#!/usr/bin/env bash
# Look for anything left behind by a lab, by name prefix and by Lab tag.
# Queries each service directly because the tagging API lists deleted
# resources for a while. Extend the checks when a lab uses another service.
set -euo pipefail
LAB="${1:?usage: verify-clean.sh <lab>}"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
export AWS_PAGER=""
TAG="Name=tag:Lab,Values=$LAB"

check() { # name, then the command; expects one leftover per line
  local name="$1"; shift
  ( "$@" --output text >"$OUT/$name.out" 2>"$OUT/$name.err" || touch "$OUT/$name.failed" ) &
}

check instances aws ec2 describe-instances --filters "$TAG" \
  "Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down" \
  --query 'Reservations[].Instances[].[InstanceId]'
check volumes        aws ec2 describe-volumes --filters "$TAG" --query 'Volumes[].[VolumeId]'
check snapshots      aws ec2 describe-snapshots --owner-ids self --filters "$TAG" --query 'Snapshots[].[SnapshotId]'
check elastic-ips    aws ec2 describe-addresses --filters "$TAG" --query 'Addresses[].[AllocationId]'
check vpcs           aws ec2 describe-vpcs --filters "$TAG" --query 'Vpcs[].[VpcId]'
check nat-gateways   aws ec2 describe-nat-gateways --filter "$TAG" "Name=state,Values=pending,available,deleting" --query 'NatGateways[].[NatGatewayId]'
check lambda         aws lambda list-functions --query "Functions[?starts_with(FunctionName,'$LAB')].[FunctionName]"
check dynamodb       aws dynamodb list-tables --query "TableNames[?starts_with(@,'$LAB')].[@]"
check sqs            aws sqs list-queues --queue-name-prefix "$LAB" --query 'QueueUrls[].[@]'
check http-apis      aws apigatewayv2 get-apis --query "Items[?starts_with(Name,'$LAB')].[ApiId]"
check rest-apis      aws apigateway get-rest-apis --query "items[?starts_with(name,'$LAB')].[id]"
check iam-roles      aws iam list-roles --query "Roles[?starts_with(RoleName,'$LAB')].[RoleName]"
check iam-profiles   aws iam list-instance-profiles --query "InstanceProfiles[?starts_with(InstanceProfileName,'$LAB')].[InstanceProfileName]"
check s3             aws s3api list-buckets --query "Buckets[?starts_with(Name,'$LAB')].[Name]"
check logs-lambda    aws logs describe-log-groups --log-group-name-prefix "/aws/lambda/$LAB" --query 'logGroups[].[logGroupName]'
check logs-lab       aws logs describe-log-groups --log-group-name-prefix "/$LAB" --query 'logGroups[].[logGroupName]'
check alarms         aws cloudwatch describe-alarms --alarm-name-prefix "$LAB" --query 'MetricAlarms[].[AlarmName]'
wait

status=0
for file in "$OUT"/*.out; do
  name="$(basename "$file" .out)"
  if [ -e "$OUT/$name.failed" ]; then
    echo "ERROR     $name: $(tail -1 "$OUT/$name.err")"; status=1
  elif grep -qvE '^(None)?$' "$file"; then
    echo "LEFTOVER  $name: $(tr '\n' ' ' <"$file")"; status=1
  else
    echo "clean     $name"
  fi
done
exit "$status"
