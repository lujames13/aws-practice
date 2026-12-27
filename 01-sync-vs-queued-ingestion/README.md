# Lab 01: Synchronous vs. queued ingestion

> **Claim under test:** a queue keeps the API fast and loses no accepted requests when
> traffic exceeds backend capacity, but results arrive later.

**Result: supported, with two caveats.** At 4 times the sustainable load, the direct path rejected
66% of requests once its burst capacity ran out. The queued path rejected none and kept p99 latency
at 42 ms. The price was delay: the last items were stored about 16 minutes later. The caveats are
that neither path lost an *accepted* request, and that a low Lambda limit shaped the direct path's
failures.

## Problem

An API receives small writes, normally 10 per second. Campaigns push it to 100 per second for a
few minutes, while the database behind it can sustain only 25. The customer asks whether to put
a queue in front of the database, and what that costs them.

## Architecture

![Architecture](diagram/architecture.png)

| | Direct | Queued |
|---|---|---|
| Path | HTTP API → Lambda → DynamoDB | HTTP API → SQS → Lambda → DynamoDB |
| A 200 response means | The item is stored | The request is safely queued |
| When the database is full | The caller gets an error and must retry | The queue grows and the caller sees nothing |

Each path has its own identical table, so they never compete for write capacity. The small
provisioned table stands in for any backend with a hard limit, such as a relational database or
a third-party API.

## Design decisions

- **API Gateway writes to SQS directly.** With no Lambda on the accept path, there is less to
  throttle, pay for or cold start. The trade-off is that only basic validation is possible there.
- **The consumer is paced.** At most 2 consumers each write 12 items per second, which stays below
  the 25 the table allows. Without pacing, the consumer would move the overload from the API to
  the database, and throttled messages could end up in the dead-letter queue.
- **Writes are idempotent.** Standard SQS queues can deliver a message more than once, so each
  write is conditional on the ID not existing yet.
- **Partial batch responses.** One bad message is retried alone, not with its whole batch.
- **Dead-letter queue after 5 receives.** A malformed message cannot block or loop forever.
- **The direct path retries.** It makes up to 3 attempts inside the request, then returns 503.
  A version without retries would make the queue look better than it deserves.

## Pros and cons of the queued design

| Pros | Cons |
|---|---|
| Accepting requests does not depend on database capacity | The caller does not know when, or whether, processing succeeded |
| Accepted work survives a slow or unavailable database | Reads straight after a write can miss the new item |
| The database can be sized nearer average load than peak | More parts to monitor: queue age, dead-letter queue, consumer errors |
| Consumers can be paused or replaced without rejecting traffic | Duplicates and reordering must be handled |

A queue absorbs **temporary** overload. If average traffic exceeds consumer capacity, the backlog
grows without limit and the system needs more capacity instead.

## Alternatives and when to choose them

| Option | Choose it when | Why not here |
|---|---|---|
| Stay synchronous | The caller needs the outcome at once, such as a payment authorization | Peaks above capacity are rejected |
| DynamoDB on-demand | DynamoDB is the only bottleneck. Often the simplest answer, so ask this first | It does not help when the real limit is a relational database or an external API |
| Lambda provisioned concurrency | Cold starts are the problem | It adds compute capacity, not database capacity |
| Kinesis Data Streams | Several consumers need ordered, replayable events | One consumer and no replay need, so shards add cost and work |
| EventBridge | Events must be routed to many targets by content | It is a router. Buffering for a slow target would still use a queue |
| SQS FIFO | Order within a group matters | Order does not matter here, and FIFO costs more per request |

## Differences from production

- **No authentication.** The API has only a rate cap of 500 requests per second. Production needs
  authorization and usually AWS WAF. Destroy the lab when finished.
- **No status endpoint.** Real clients need a way to learn the outcome, such as polling by request
  ID or a callback.
- **No alarms.** Production should alarm on `ApproximateAgeOfOldestMessage` and any message in the
  dead-letter queue.
- **Logs are kept for 1 day**, tables have no point-in-time recovery, and Terraform state is local.
- **Capacity is far below real workloads.** The ratio of load to capacity matters, not the size.

## Estimated cost

Region `us-east-1`, checked 2026-12-27, before free tier and credits.

| Item | Estimate |
|---|---|
| Running, per hour: t3.small, public IPv4, disk, two provisioned tables | about $0.07 |
| Full experiment requests: API Gateway, Lambda, SQS | about $0.30 |
| **One full session, about 100 minutes** | **about $0.40** |

## Run it

```bash
make up     # build
make test   # full experiment, about 80 minutes
make down   # destroy, then check nothing is left
```

For a quick check that everything works: `ROUNDS=1 SCALE=0.05 make test`. Its numbers are not
meaningful.

## Experiment

**Method.** k6 runs on EC2 in the same region and sends 10 requests per second for 30 seconds, 100
for 3 minutes, then 10 for 30 seconds. The paths take turns, for 3 rounds.
The load is open-model: requests arrive on schedule even if responses slow down.

- **Lost requests** are counted by ID: every accepted ID must be in the table.
- **Banked capacity.** DynamoDB saves up to 300 seconds of unused capacity for bursts, about 7,500
  writes here. The direct table always rests for at least 5 minutes before its turn, so the direct path was expected to cope for
  roughly the first 90 seconds. Results are therefore split into halves of the spike.
- **Why 80 minutes.** The first rest, plus waiting for the queue to drain, takes most of the time.
- **Lambda concurrency.** The test account allows only 10 concurrent executions, far below the usual
  1,000. Running the paths together would let the consumers take slots from the direct path.
- **Limits.** The report includes DynamoDB and Lambda throttles, to show which limit was reached.

### Results

Measured on 2026-12-28. Values are the median of 3 rounds. The [full tables](experiment/results/results.md)
include ranges and all phases.

| | Direct | Queued |
|---|---|---|
| Rejected, first half of the spike | 0.1% | 0% |
| **Rejected, second half of the spike** | **66%** | **0%** |
| p50 / p99 latency of accepted requests, second half | 23 / 1,557 ms | 7 / 42 ms |
| Accepted requests never stored | 0 | 0 |
| **Time until stored, p99, second half** | **1.6 s** | **978 s** |
| Time to drain the queue after the spike | not applicable | 982 s |

![Round 1 timeline](experiment/results/timeline.png)

### What it shows

1. **The queue turned rejections into waiting.** Both paths stored every request they accepted. The
   difference is that the direct path turned away 5,950 of 18,599 requests per round, and those
   callers had to retry or lose their data.
2. **Burst capacity hid the problem for about 90 seconds.** A short load test would have passed the
   direct design. Capacity tests need to outlast the burst allowance.
3. **Two limits combined on the direct path.** DynamoDB most likely throttled first, as
   failures began when its burst capacity should have run out. Retries then kept functions busy
   longer, which used up the account's 10 concurrent executions, and Lambda refused most of the
   rest: 16,639 Lambda throttles against 4,075 DynamoDB write throttles.
   With the usual limit of 1,000, expect fewer instant rejections and more slow ones. The table would
   still sustain only 25 writes per second. This lab did not test that case.
4. **Fast failures make averages misleading.** During overload the direct path's overall p50 *fell*
   to 14 ms, because most rejections are instant. Always read latency together with the error rate.
5. **The consumer was slower than designed.** It drained 15.6 items per second, not 24. In a
   10-minute sample, each batch took about 0.76 s but the 2 consumers averaged only 1.2 busy at a
   time, with idle gaps between batches. Pacing sets a ceiling, not a rate, so size consumers from
   measured throughput.

### Limits of this experiment

- One region, one payload size and one load shape, with 3 rounds on the same day.
- The direct path always ran before the queued path in each round.
- Clients did not retry. Real clients often do, which would add load to the direct path.

## Cleanup

`make down` destroys everything, then queries each service for leftovers and fails if it finds any.

## References

- [DynamoDB burst capacity](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/burst-adaptive-capacity.html)
- [Using Lambda with Amazon SQS](https://docs.aws.amazon.com/lambda/latest/dg/with-sqs.html)
- [HTTP API integrations with AWS services](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-develop-integrations-aws-services.html)
