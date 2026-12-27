Each cell is the median of the rounds, with the range in brackets.

| Phase | Path | Error rate % | p50 ms | p95 ms | p99 ms | Stored after, p99 s |
|---|---|---|---|---|---|---|
| baseline | direct | 0.0 | 30 (27 to 33) | 41 (37 to 43) | 662 (52 to 697) | 0.7 (0.1 to 0.7) |
| baseline | queued | 0.0 | 21 (17 to 27) | 41 (27 to 50) | 64 (48 to 88) | 0.1 (0.1 to 2.0) |
| spike 1st half | direct | 0.1 | 24 (24 to 27) | 31 (31 to 36) | 36 (36 to 44) | 0.0 |
| spike 1st half | queued | 0.0 | 7 | 19 | 42 (42 to 43) | 521.2 (512.7 to 531.6) |
| spike 2nd half | direct | 65.9 (65.1 to 66.4) | 14 (13 to 14) | 337 (269 to 436) | 2,124 (2,124 to 2,154) | 1.6 (1.6 to 1.7) |
| spike 2nd half | queued | 0.0 | 7 | 19 (18 to 21) | 42 (40 to 49) | 978.3 (970.0 to 985.5) |
| recovery | direct | 3.3 (0.0 to 23.0) | 24 (23 to 26) | 37 (34 to 2,105) | 1,718 (43 to 2,481) | 2.1 (0.0 to 2.4) |
| recovery | queued | 0.0 | 13 (8 to 14) | 21 (20 to 22) | 54 (24 to 59) | 977.0 (967.7 to 987.3) |

Accepted requests only, spike 2nd half:

| Path | p50 ms | p95 ms | p99 ms |
|---|---|---|---|
| direct | 23 (23 to 26) | 31 (31 to 37) | 1,557 (1,553 to 1,745) |
| queued | 7 | 19 (18 to 21) | 42 (40 to 49) |

| Per round | direct | queued |
|---|---|---|
| Requests sent | 18,599 | 18,599 |
| Rejected | 5,950 (5,937 to 5,986) | 0 |
| Accepted | 12,649 (12,613 to 12,662) | 18,599 |
| Accepted but never stored | 0 | 0 |
| Queue drain time after the spike, s | n/a | 982 (974 to 994) |
| Items stored per second while draining | n/a | 15.6 (15.6 to 15.8) |
| Not sent by the load generator | 0 | 0 |

| Limits over the whole experiment | direct | queued |
|---|---|---|
| DynamoDB write throttle events | 4,075 | 0 |
| Lambda throttles | 16,639 | 0 |
| Lambda errors | 0 | 0 |
| Peak Lambda concurrency | 10 | 2 |

Account Lambda concurrency limit: 10. Messages in the dead-letter queue: 0.
