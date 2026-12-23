# redis

A Redis client for [Tandem](https://github.com/Unanimous-Inc/tandem), written
in Tandem and speaking RESP over a socket. No C client, no `hiredis`, nothing
linked: the frames are written by this package, the bytes go out with
`net.send`, and the replies are parsed here.

```tandem
import { connect } from "redis/src/main.tdm";

const client = connect("127.0.0.1", 6379);
client.set("greeting", "hello");
println(client.get("greeting"));   // hello
client.close();
```

## What it speaks

- **RESP2 and RESP3**, both directions: every reply type either protocol
  defines parses (`resp.tdm`), and a connection can upgrade to RESP3 with
  `HELLO 3` when the server has it.
- **Binary values**, both directions: a value is text or it is bytes, and both
  round-trip — including a NUL byte and a megabyte in one value.
- **Pipelining**: a batch of commands is written in one pass and read back in
  order, which is what makes ten thousand `SET`s one round trip.
- **Push messages** (RESP3) are delivered to their handler instead of being
  mistaken for the next command's reply.
- **Typed failures**: a server refusal, a timeout, a dead connection and a
  protocol error are four different exceptions, each carrying the command and
  whether the connection survived.

## Status

Built in units, each one a pull request. This table is the record of what has
landed.

| Unit | What it adds | State |
|---|---|---|
| 1 | the RESP codec: parse every reply type, write frames, UTF-8 and bytes | landed |
| 2 | the connection: connect, AUTH, HELLO 3, timeouts, pipelining, push | next |
| 3 | the pool: acquire, health check, reconnect that never loses a command silently | |
| 4 | strings and keys: get, set with expiry options, del, exists, expire, incr | |
| 5 | hashes, lists, sets, sorted sets | |
| 6 | SCAN with a cursor that terminates | |
| 7 | MULTI / EXEC / DISCARD and WATCH | |
| 8 | pub/sub on its own connection | |
| 9 | EVAL and EVALSHA | |
| 10 | documentation, examples, the proof run | |

## Use it

redis is a Tandem package: a directory with a `package.tdm` in it.

```
name  = "redis"
entry = "src/main.tdm"
deps  = []
```

```
tandem run examples/get-set.tdm
```

## Test it

```
./tests/run.sh                    # the cases that need no server
REDIS_HOST=127.0.0.1 ./tests/run.sh integration
```

The integration cases need a live Redis and are skipped without
`REDIS_HOST`. They are the ones that prove the client against a real server:
pipelined writes in the tens of thousands, a scan over a hundred thousand
keys, pub/sub while another connection runs commands, a transaction that fails
without rolling anything back, and a server killed mid-command.
