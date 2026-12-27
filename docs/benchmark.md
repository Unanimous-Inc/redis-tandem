# A benchmark run against redis-benchmark

`bench/compare.tdm` runs the client's SET and GET workloads beside
`redis-benchmark` on the same box and prints both rates, their ratio, the
server version, the box and the load average the run saw. This page records
one run so the numbers are written down with the load that produced them.

## The run

```
tandem run bench/compare.tdm -- redis://127.0.0.1:16379 10000 16
```

- **Client**: redis-tandem 0.1.0 at `76780dc`, Tandem 4.13.0.
- **Server**: Redis 8.12.2 (`redis:8-alpine`), loopback on the same box.
- **Box**: Intel Core i7-7600U, 4 threads, 15 GB, Linux 7.3.9-1-cachyos x86_64.
- **redis-benchmark**: the one in the same `redis:8-alpine` image, `-c 1 -d 5 --csv`, the same request count and pipeline as the client.
- **Load**: 22.5 22.8 13.7 (1m 5m 15m) at the end of the run. The run held the crew's compile lock, so no crew compile ran beside it, but other work on the box was running; the absolute rates are lower than an idle box gives. Both sides ran in the same minute on the same box, so the ratio compares like with like.

## The output

```
server redis 8.12.2
box 4 cpus linux x64
workload               | tandem ops/s   | redis-benchmark ops/s  | ratio
SET sequential         | 5917.2         | 4931                   | 1.2
GET sequential         | 5646.5         | 6464.1                 | 0.9
SET pipelined (16)     | 23980.8        | 53763.4                | 0.4
GET pipelined (16)     | 26178          | 45454.6                | 0.6
requests 10000 pipeline 16 load 22.5 22.8 13.7
```

## Reading it

- **One command per round trip** (SET 5917 ops/s, GET 5646 ops/s) is at parity
  with `redis-benchmark` (4931 and 6464 ops/s): the ratio is 1.2 for SET and
  0.9 for GET. At this rate the round trip dominates, and both programs are
  waiting on the same loopback socket.
- **Pipelined** (`pipeline` 16), the client reaches 23981 SET/s and 26178
  GET/s, 4.1x and 4.6x its own sequential rates; `redis-benchmark` reaches
  53763 and 45455 ops/s, 10.9x and 7.0x its sequential rates. The ratio drops
  to 0.4 and 0.6: with the round trip amortised, the per-command cost in the
  Tandem runtime (encoding the frame, parsing the reply, allocating the reply
  objects) is what the comparison now measures.
- The run is one connection (`-c 1`), 10000 requests per workload, 5-byte
  values (`-d 5`), loopback. It says nothing about concurrency across
  connections or about a remote server.

## Reproduce it

Start a Redis on the box (the run above used the `redis:8-alpine` image on
port 16379), put `redis-benchmark` on `PATH` (the `redis-tools` package, or
the same image), and run:

```
tandem run bench/compare.tdm -- redis://127.0.0.1:16379 10000 16
```

`bench/bench.tdm` runs the client's own workloads without `redis-benchmark`:

```
tandem run bench/bench.tdm -- redis://127.0.0.1:16379 10000 16
```

The load average is printed with the numbers because they are only comparable
at the same load and request count; record it with any run you compare.
