# redis

A Redis client for [Tandem](https://github.com/Unanimous-Inc/tandem), written
in Tandem and speaking RESP over a socket. No C client, no `hiredis`, nothing
linked: the frames are written by this package, the bytes go out with
`net.send`, and the replies are parsed here.

```tandem
import { connect } from "redis/src/main.tdm";

const c = await connect("redis://127.0.0.1:6379");

await c.set("greeting", "hello", { ex: 60 });
println(await c.get("greeting"));          // hello

await c.hsetmap("ada", { name: "Ada", role: "engineer" });
println(await c.hget("ada", "name"));      // Ada

await c.del("greeting", "ada");
c.close();
```

One entry point: `connect(url)` answers a client, and every command is a
method on it that answers a value. The URL takes credentials, a port and a
database the way Redis URLs do (`redis://user:secret@host:6380/2`), and
`rediss://` is refused rather than quietly downgraded because tandem's `net`
has no TLS socket.

## What it speaks

- **RESP2 and RESP3**, both directions: every reply type either protocol
  defines parses, and `?protocol=3` on the URL runs the handshake with
  `HELLO 3`.
- **Binary values**: a value is text or bytes, and both round-trip — including
  a NUL byte and a megabyte in one value.
- **Pipelining**: `c.pipeline([...])` writes every command before reading any
  reply, which is what makes ten thousand `SET`s one round trip.
- **Push messages** (RESP3) go to the handler instead of being mistaken for the
  next command's answer.
- **Typed failures**: a server refusal (`RedisReplyError` carrying Redis's own
  code), a timeout (`RedisTimeoutError`), a dead connection
  (`RedisConnectionError`) and malformed bytes (`RedisProtocolError`), each
  naming the command and whether the connection survived it.

## Commands

| family | calls |
| --- | --- |
| strings | `get`, `getBytes`, `set` (`ex`, `px`, `exat`, `pxat`, `nx`, `xx`, `keepttl`), `setnx`, `getset`, `append`, `strlen`, `incr`, `incrby`, `decr`, `decrby`, `mget`, `mset` |
| keys | `del`, `unlink`, `exists`, `expire`, `pexpire` (`nx`, `xx`, `gt`, `lt`), `ttl`, `pttl`, `expiretime`, `persist`, `type`, `keys`, `rename` |
| hashes | `hset`, `hsetmap`, `hget`, `hmget`, `hgetall`, `hdel`, `hexists`, `hincrby`, `hkeys`, `hvals`, `hlen` |
| lists | `lpush`, `rpush`, `lpop`, `rpop`, `lrange`, `llen`, `lindex`, `lset`, `lrem`, `ltrim` |
| sets | `sadd`, `srem`, `smembers`, `sismember`, `scard`, `spop` |
| sorted sets | `zadd`, `zrem`, `zscore`, `zcard`, `zrank`, `zrevrank`, `zincrby`, `zrange`, `zrevrange`, `zrangebyscore`, `zcount` |
| scanning | `scan(cursor, { match, count, type })`, `scanAll(...)` |
| anything else | `call(args)`, `cmd(...args)`, `pipeline([[...]])` |
| connections | `connect(url, timeout?)`, `new Pool(url, size, idleTimeout, timeout)`, `close`, `isClosed`, `driver` |

A sorted-set range with scores answers `ScoredMember` values (`member`,
`score`); without, the member strings in rank order.

## Status

Built in units, each one a pull request. This table is the record of what has
landed.

| Unit | What it adds | State |
|---|---|---|
| 1 | the RESP codec: parse every reply type, write frames, UTF-8 and bytes | open |
| 2 | the connection: connect, AUTH, HELLO 3, deadlines, pipelining, push | open |
| 3 | the pool: acquire, health check, reconnect that never retries silently | open |
| 4 | the client: strings and keys | open |
| 5 | hashes, lists, sets, sorted sets | open |
| 6 | SCAN with a cursor that terminates | open |
| 7 | the surface pass: `connect(url)`, examples that compile | open |
| 8 | MULTI / EXEC / DISCARD | next |
| 9 | pub/sub on its own connection | |
| 10 | EVAL and EVALSHA | |
| 11 | documentation, examples, the proof run | |

## Use it

redis is a Tandem package: a directory with a `package.tdm` in it.

```
name  = "redis"
entry = "src/main.tdm"
deps  = []
```

```
tandem run examples/get-set.tdm -- redis://127.0.0.1:6379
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
