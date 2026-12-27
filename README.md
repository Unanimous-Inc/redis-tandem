# redis

A Redis client for [Tandem](https://github.com/Unanimous-Inc/tandem), written
in Tandem and speaking RESP. No C client, no `hiredis`, nothing linked: the
frames are written by this package and the replies are parsed here.

The RESP codec is in the tree. The connection, pool and command layers are
not yet; the status table below records what has landed.

```tandem
import { Parser, encode, flatten } from "redis";
import { utf8Encode, utf8Decode } from "redis/src/values.tdm";

const parser = new Parser();
parser.feed(utf8Encode("+OK\r\n"));
const reply = parser.parse();
println(reply.text);   // OK

const chunks = encode(["SET", "greeting", "hello"]);
println(utf8Decode(flatten(chunks)));   // *3\r\n$3\r\nSET\r\n$8\r\ngreeting\r\n$5\r\nhello\r\n
```

## What it speaks

- **RESP2 and RESP3 replies**: every reply type either protocol defines parses
  into a `Reply` (`resp.tdm`): simple strings, errors, integers, bulk strings,
  arrays, nulls, maps, sets, doubles, booleans, big numbers, verbatim text,
  push messages, blob errors and attributes.
- **Command frames**: `encode` and `encodeInto` write a command as a RESP
  array. Text arguments stay text and are written as they are; byte-array
  arguments are copied.
- **Binary values**: a value is text or it is bytes (`number[]`), and both
  round-trip, including a NUL byte and a megabyte in one value.
- **Typed failures**: `RedisReplyError`, `RedisTimeoutError`,
  `RedisConnectionError` and `RedisProtocolError` are separate classes, each
  carrying the command and whether the connection survived. The parser raises
  the connection error on an early EOF and the protocol error on malformed
  bytes.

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

A consumer that has the package installed, or checked out beside it, imports
the entry module by package name:

```tandem
import { Parser, encode, flatten } from "redis";
```

## Test it

```
./tests/run.sh              # the three codec cases
./tests/run.sh 0002         # the cases whose name starts with 0002
```

`tests/run.sh` also looks for `tests/integration` and skips it when the
directory is absent. There is no integration directory yet; the cases that
need a live Redis arrive with the connection layer.
