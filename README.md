# redis-tandem

A Redis client for [Tandem](https://github.com/Unanimous-Inc/tandem), written
in Tandem and speaking RESP over a socket. No C client, no `hiredis`, nothing
linked: the frames are written by this package, the bytes go out with
`net.send`, and the replies are parsed here.

```tandem
import { connect } from "redis-tandem";

const c = await connect("redis://127.0.0.1:6379");
```

Three entry points: `connect(url)` answers a client,
`connectSentinel(sentinels, masterName)` discovers the primary from a sentinel
set and answers a client for it, and `connectCluster(seeds)` routes commands
across a Redis Cluster. Every command is a method that answers a value. The URL takes credentials, a port and a database the way Redis URLs do
(`redis://user:secret@host:6380/2`), and `rediss://` is refused rather than
quietly downgraded because tandem's `net` has no TLS socket.

## Every operation

Each block below is a snippet from [`examples/tour.tdm`](examples/tour.tdm),
which CI compiles and runs against a Redis service. (The example files import
the module by relative path so they compile inside this repository; a program
with `redis-tandem` installed writes the import as `"redis-tandem"`.)

### get and set

```tandem
await c.set("greeting", "hello", { ex: 60 });
println(await c.get("greeting"));       // hello
```

`set` takes `ex` or `px` (seconds or milliseconds), `exat` or `pxat` (a Unix
deadline), `nx` or `xx` (only if absent, only if present) and `keepttl`. It
answers `true` or `false` — a refused NX is `false`, not an exception.
`getBytes` reads a value that is not text as bytes.

### a hash

```tandem
await c.hsetmap("ada", { name: "Ada", role: "engineer" });
println(await c.hget("ada", "name"));   // Ada
println(await c.hgetall("ada"));        // { name: "Ada", role: "engineer" }
```

### a list

```tandem
await c.rpush("queue", "first", "second");
println(await c.lrange("queue", 0, -1));  // ["first", "second"]
```

`lmove(source, destination, from, to)` and `blmove(...)` move one element
between lists (`"LEFT"` or `"RIGHT"` for each end); `lmpop(keys, direction,
count)` and `blmpop(keys, direction, timeout, count)` pop up to `count`
elements from the first list in `keys` that has any; `blpop(keys, timeout)`
and `brpop(keys, timeout)` pop one element from the head or tail of the first
non-empty list in `keys`. The blocking calls take the wait in seconds (`0`
waits forever) and wait as long as they ask: the read deadline is extended to
cover the block plus a second of slack and restored afterwards, so a client
connected with a short timeout does not abandon a long wait. A wait that ran
out with nothing to pop answers `null`; a pop answers a `ListPop` with the
`key` it took from and the `values` it took:

```tandem
const pop = await c.blpop(["queue", "queue:backup"], 1);
if (pop !== null) println(pop.key, pop.values[0]);
```

### sets: algebra and membership

```tandem
await c.sadd("tour:set:a", "x", "y");
await c.sadd("tour:set:b", "y", "z");
println((await c.sinter(["tour:set:a", "tour:set:b"])).join(","));
println((await c.sunion(["tour:set:a", "tour:set:b"])).join(","));
println((await c.sdiff(["tour:set:a", "tour:set:b"])).join(","));
println(await c.sismember("tour:set:a", "x"));
await c.smove("tour:set:a", "tour:set:b", "x");
println(await c.srandmember("tour:set:b"));
```

`sinter(keys)`, `sunion(keys)` and `sdiff(keys)` answer the members of the
intersection, the union, or the first set minus the rest;
`sinterstore(destination, keys)`, `sunionstore(...)` and `sdiffstore(...)` store
that result into `destination` (replacing what was there) and answer its size.
`smismember(key, members)` answers `true` or `false` for each member in order,
`smove(source, destination, member)` moves one member and answers whether it
moved, `srandmember(key)` answers one random member (or `null` on an empty
set), and `srandmembers(key, count)` answers up to `count` of them (a positive
count distinct, a negative one may repeat).

### a sorted set

```tandem
await c.zadd("scores", 10, "ada");
await c.zadd("scores", 20, "grace");
for (const m of await c.zrange("scores", 0, -1, true)) {
  println(m.member, m.score);
}
println(await c.zmscore("scores", ["ada", "nobody"]));  // [10, null]
for (const m of await c.zpopmax("scores")) {
  println("popped", m.member, m.score);
}
```

`zmscore(key, members)` answers one score per member in the order asked, with
`null` for a member that is not in the set, and `zrevrangebyscore(key, max,
min, withScores?)` walks a score range highest score first. `zremrangebyrank(key,
start, stop)` and `zremrangebyscore(key, min, max)` drop the members in that
range (scores inclusive unless parenthesised, as in `zrangebyscore`) and answer
how many went. `zpopmin(key, count?)` and `zpopmax(key, count?)` remove the
lowest or the highest scoring members and answer them as `ScoredMember` values
(`member`, `score`).

### a stream

```tandem
await c.xadd("events", { kind: "click", n: "1" }, { id: "1-0" });
await c.xadd("events", { kind: "view", n: "2" }, { id: "2-0" });
println(await c.xlen("events"));        // 2
for (const e of await c.xrange("events", "-", "+")) {
  println(e.id, e.fields.kind);
}
```

`xadd` takes the fields as an object and an optional id (`*` by default),
`nomkstream`, and `maxlen` or `minid` with `approximate` and `limit`.
`xrange` and `xrevrange` answer `StreamEntry` values (`id`, `fields`);
`xread` takes a map of stream to the id to start after, with `count` and
`block`, and answers `StreamRead` values. `block` (milliseconds) waits as long
as it asks: the read deadline covers the block, so a `block` longer than the
connection timeout still returns the entries that arrived. `xdel` and `xtrim`
remove entries.
Consumer groups: `xgroupCreate` (with `mkstream`), `xgroupDestroy`,
`xgroupCreateConsumer`, `xgroupDelConsumer`, `xreadgroup` (with `count`,
`block`, `noack`), `xack`, `xpending` (summary), `xpendingRange` (extended
rows) and `xclaim` (with `idle`, `time`, `retrycount`, `force`, `justid`).

### scan

```tandem
for (const key of await c.scanAll({ match: "greet*", count: 100 })) {
  println("scanned", key);
}
```

`scan(cursor, options)` answers one page (`cursor`, `keys`); `scanAll` follows
the cursor until it is back to `"0"` and answers each key once.

### scanning a collection

```tandem
for (const f of await c.hscanAll("ada", { count: 10 })) {
  println("field", f.field, f.value);
}
for (const m of await c.zscanAll("scores", { count: 10 })) {
  println("member", m.member, m.score);
}
```

A hash, a set and a sorted set walk the same way the keyspace does, without
reading the whole collection in one reply: `sscan(key, cursor, options)` answers
a `ScanPage` (`cursor`, `keys`), `hscan` answers a `ScanFieldPage` (`cursor`,
`entries` of `ScanField { field, value }`), and `zscan` answers a `ScoredPage`
(`cursor`, `members` of `ScoredMember`). The options are `match` and `count`
(these commands have no `TYPE`). The `hscanAll`, `sscanAll` and `zscanAll` walks
follow the cursor to `"0"` and count an element Redis hands back twice once (a
hash field or a member keeps the latest value).

### a pipeline

```tandem
const batch: any[][] = [];
for (let i = 0; i < 100; i++) batch.push(["SET", "n:" + String(i), String(i)]);
println((await c.pipeline(batch)).length, "writes");   // 100 writes
```

Every command is written before any reply is read: one round trip, not a
hundred.

### a transaction

```tandem
const tx = await c.multi();
await tx.set("account", "10");
await tx.incr("account");
const results = await tx.exec();        // ["OK", 11], or null when a watched key changed
```

A command Redis refuses while the transaction runs comes back as a
`RedisReplyError` at its own position in `results`; the commands that succeeded
stay applied. `await tx.discard()` throws the queue away.

### watch: optimistic locking

```tandem
await c.watch("account");
await c.set("account", "99");
const watched = await c.multi();
await watched.set("account", "100");
println((await watched.exec()) === null);   // true: the key changed after WATCH
```

`watch` marks keys; if any of them changes before EXEC, the transaction is
aborted and `exec()` answers `null` instead of the results. `unwatch()` clears
the marks, and EXEC or DISCARD clears them too. `watch` with no keys raises
`RedisError` with code `ARGS`, and a server that refuses WATCH raises
`RedisReplyError`.

### pub/sub

```tandem
const sub = await c.subscribe(["news"], (channel: string, message: string): void => {
  println(channel, message);
});
await c.publish("news", "hello");       // hello
sub.close();
```

A subscription is its own connection, so commands on `c` keep running while
messages arrive. `subscribe` returns once every channel is confirmed; the
confirmation is bounded by the client's timeout (`connect(url, timeout)`), and
once every channel is confirmed the subscription waits for messages with no
deadline. A server that refuses the SUBSCRIBE raises `RedisReplyError` and the
subscription's connection is closed. On a RESP3 connection
(`redis://127.0.0.1:6379?protocol=3`) the confirmation and the messages arrive
as pushes, and the subscription reads them the same way.

`c.psubscribe(patterns, handler)` subscribes to glob patterns on a connection
of its own; the handler is called with the pattern, the channel and the
message:

```tandem
const psub = await c.psubscribe(["news.*"], (pattern: string, channel: string, message: string): void => {
  println(pattern, channel, message);
});
await c.publish("news.one", "hello");   // news.* news.one hello
psub.close();
```

`sub.psubscribe(patterns)` and `sub.punsubscribe(patterns)` add and remove
patterns on an existing subscription, and `sub.unsubscribe(channels)` removes
channels; the confirmations arrive on the subscription's connection and are
not delivered as messages.

### client-side caching

```tandem
const cache = await c.cache();
println(await cache.get("greeting"));   // miss: read from the server
println(await cache.get("greeting"));   // hit: served from the local map
await cache.close();
```

`c.cache()` opens a second connection for invalidation pushes and turns on
Redis tracking (`CLIENT TRACKING ON REDIRECT <id>`) on the client's own
connection. `cache.get(key)` answers from the local map on a hit and reads
through the client on a miss; when another client changes the key, the
invalidation push evicts it, so the next read fetches the new value.
`cache.invalidate(key)` and `cache.clear()` drop entries locally, `cache.size()`
counts them, and `cache.stats` carries `hits`, `misses` and `invalidations`.
`cache.close()` turns tracking off and stops the listener; a closed cache
raises `RedisError` with code `CLOSED`. Options: `bcast` (broadcast mode),
`prefixes` (with `bcast`, only keys under a prefix are cached and invalidated),
`optin`, `optout` and `noloop`. Prefixes without `bcast` raise `RedisError` with
code `ARGS`.

### sentinel: discovery and failover

```tandem
const s = await connectSentinel(["redis://127.0.0.1:26379"], "mymaster");
println(s.master.host, s.master.port);   // the primary the sentinel named
await s.client.set("greeting", "hello");
await s.follow((next: Client): void => {
  println("now primary", s.master.host, s.master.port);
});
s.close();
```

`connectSentinel(sentinels, masterName, timeout?)` asks each sentinel in turn
for `SENTINEL get-master-addr-by-name <masterName>` until one answers, connects
to the address it named, and checks `ROLE`. A server that is not the primary
(a replica) is closed and refused with `RedisError` code `READONLY`, so a stale
sentinel answer never looks like a working primary. `s.master` is the address
in use and `s.client` is the client for it. `s.refresh()` asks the sentinels
again and reconnects when the address changed or the client is closed;
`s.follow(handler?)` subscribes to the sentinel's `+switch-master` channel and,
when a failover is announced, connects to the new primary, swaps `s.client` and
`s.master`, closes the old client and calls `handler` with the new client.
`s.close()` closes the client and the subscription; a closed sentinel client
raises `RedisError` code `CLOSED` from `refresh` and `follow`.

### cluster: routing by slot

```tandem
const cc = await connectCluster(["redis://127.0.0.1:7000"]);
println(cc.nodes.length, "nodes");
await cc.cmd("SET", "cluster:greeting", "hello");
println(asString(await cc.cmd("GET", "cluster:greeting"), "GET"));
await cc.cmd("DEL", "cluster:greeting");
cc.close();
```

`connectCluster(seeds, timeout?)` asks a seed for `CLUSTER SLOTS`, builds the
16384-slot map and keeps one connection per node. `cc.cmd(...args)` and
`cc.call(args)` route a command to the node that owns its key's slot (the first
key argument; `EVAL`/`EVALSHA` use the key after the script and key count; a
command with no key goes to the node that owns slot 0). A `-MOVED` reply moves
the slot to the node it names and the command is retried there; a `-ASK` reply
sends `ASKING` and the command to the named node without changing the map.
`cc.clientFor(key)` answers the `Client` for the node that owns the key's slot,
so the full command surface is available on the right node; `cc.slotOf(key)`
answers the slot, `cc.nodes` the known nodes, `cc.refresh()` re-reads
`CLUSTER SLOTS`, and `cc.close()` closes every node connection (a closed
cluster client raises `RedisError` code `CLOSED`). `keySlot(key)`, `hashTag(key)`
and `crc16(bytes)` are exported too: keys that share a hash tag
(`{user1000}.following`) hash the tag, so they land in the same slot.

### stats: what a connection and a pool have done

```tandem
const stats = c.stats();
println(stats.commands, "commands", stats.replies, "replies");
const pool = new Pool(url, 2);
await pool.withClient(async (conn): string => {
  const r = await conn.call(["PING"]);
  return r.kind;
});
const ps = pool.stats();
println(ps.acquired, "acquired", ps.reused, "reused", ps.opened, "opened");
pool.close();
```

`c.stats()` answers the connection's `ConnectionStats`: `commands` written
(including each command in a pipeline), `replies` read, `errors` (error replies),
`pushes` (RESP3 pushes), `bytesSent`, `bytesReceived` and `timeouts` (reads that
ran out of time). `pool.stats()` answers a `PoolStats` snapshot: `acquired`
(acquires that returned a connection), `reused` (served from the idle list),
`opened` (connections dialed), `closed` (connections the pool closed), `dropped`
(dead idle connections discarded), `waited` (acquires that had to wait for a
free slot), and `inUse`, `idle` and `size` for what the pool holds right now.

### eval

```tandem
println(await c.eval("return ARGV[1]", [], ["hi"]));   // hi
```

Keys go in `KEYS` and arguments in `ARGV`; `evalsha(sha, keys, args)` runs a
script the server already has, and `scriptLoad(script)` answers its sha.

### the server

```tandem
const version = await c.info("server");
println("redis", version.redis_version);
println("keys", await c.dbsize());
println("server time", (await c.time()).millis());
println("maxmemory", (await c.configGet("maxmemory")).maxmemory);
```

`info(section?)` answers the fields of one INFO section (or of every section
when none is named) as an object of field to text value, the `# Section`
headers and blank lines skipped and a value keeping any colon it holds.
`dbsize()` answers how many keys the selected database holds, and `time()`
answers the server's clock as a `ServerTime` (`seconds` and `microseconds`
since the epoch, and `millis()`). `configGet(pattern)` answers the server
parameters matching a glob pattern as an object, and
`configSet(parameter, value)` answers whether the server took the change.
`flushdb(asynchronous?)` empties the selected database and
`flushall(asynchronous?)` every database on the server; both answer `true` on
`OK`, and `asynchronous` frees the keys on a background thread.

### errors

```tandem
await c.set("not-a-number", "hello");
try {
  await c.incr("not-a-number");
} catch (e) {
  if (e is RedisReplyError) println(e.code, e.connectionUsable);
}
```

Four failures, each catchable on its own: `RedisReplyError` (a refusal, with
Redis's own code), `RedisTimeoutError` (no reply in time),
`RedisConnectionError` (the socket is gone) and `RedisProtocolError` (bytes that
are not RESP). Every one names the command and says whether the connection
survived it.

## Commands

| family | calls |
| --- | --- |
| strings | `get`, `getBytes`, `set`, `setnx`, `getset`, `append`, `strlen`, `incr`, `incrby`, `decr`, `decrby`, `mget`, `mset` |
| keys | `del`, `unlink`, `exists`, `expire`, `pexpire`, `ttl`, `pttl`, `expiretime`, `persist`, `type`, `keys`, `rename`, `renaming` |
| hashes | `hset`, `hsetmap`, `hget`, `hmget`, `hgetall`, `hdel`, `hexists`, `hincrby`, `hkeys`, `hvals`, `hlen` |
| lists | `lpush`, `rpush`, `lpop`, `rpop`, `lrange`, `llen`, `lindex`, `lset`, `lrem`, `ltrim`, `lmove`, `blmove`, `lmpop`, `blmpop`, `blpop`, `brpop` |
| sets | `sadd`, `srem`, `smembers`, `sismember`, `scard`, `spop`, `sinter`, `sunion`, `sdiff`, `sinterstore`, `sunionstore`, `sdiffstore`, `smismember`, `smove`, `srandmember`, `srandmembers` |
| sorted sets | `zadd`, `zrem`, `zscore`, `zmscore`, `zcard`, `zrank`, `zrevrank`, `zincrby`, `zrange`, `zrevrange`, `zrangebyscore`, `zrevrangebyscore`, `zcount`, `zremrangebyrank`, `zremrangebyscore`, `zpopmin`, `zpopmax` |
| streams | `xadd`, `xlen`, `xrange`, `xrevrange`, `xread`, `xdel`, `xtrim` |
| consumer groups | `xgroupCreate`, `xgroupDestroy`, `xgroupCreateConsumer`, `xgroupDelConsumer`, `xreadgroup`, `xack`, `xpending`, `xpendingRange`, `xclaim` |
| scanning | `scan`, `scanAll`, `hscan`, `hscanAll`, `sscan`, `sscanAll`, `zscan`, `zscanAll` |
| transactions | `multi`, `watch`, `unwatch`, `tx.set`, `tx.get`, `tx.incr`, `tx.hset`, `tx.del`, `tx.add`, `tx.exec`, `tx.discard` |
| pub/sub | `publish`, `subscribe`, `psubscribe`, `sub.unsubscribe`, `sub.psubscribe`, `sub.punsubscribe`, `sub.close` |
| client-side caching | `cache`, `cache.get`, `cache.invalidate`, `cache.clear`, `cache.close` |
| sentinel | `connectSentinel(sentinels, masterName, timeout?)`, `s.client`, `s.master`, `s.refresh()`, `s.follow(handler?)`, `s.close()` |
| cluster | `connectCluster(seeds, timeout?)`, `cc.cmd(...args)`, `cc.call(args)`, `cc.clientFor(key)`, `cc.slotOf(key)`, `cc.nodes`, `cc.refresh()`, `cc.close()`, `keySlot`, `hashTag`, `crc16` |
| scripting | `eval`, `evalsha`, `scriptLoad` |
| the server | `ping`, `echo`, `info`, `dbsize`, `time`, `configGet`, `configSet`, `flushdb`, `flushall` |
| anything else | `call(args)`, `cmd(...args)`, `pipeline([[...]])` |
| connections | `connect(url, timeout?)`, `new Pool(url, size, idleTimeout, timeout)`, `close`, `isClosed`, `driver` |
| stats | `c.stats()` (`commands`, `replies`, `errors`, `pushes`, `bytesSent`, `bytesReceived`, `timeouts`), `pool.stats()` (`acquired`, `reused`, `opened`, `closed`, `dropped`, `waited`, `inUse`, `idle`, `size`) |

## Connections

```tandem
const pool = new Pool("redis://127.0.0.1:6379", 4);
const value = await pool.withClient(async (conn) => conn.call(["GET", "k"]));
pool.close();
```

The pool reuses an idle connection, pings one that sat idle past `idleTimeout`
before handing it out again, and replaces a connection the server closed. A
command cut in flight raises `RedisConnectionError` to the caller and is never
retried behind its back.

### RESP3

A URL with `?protocol=3` sends `HELLO 3` and reads the RESP3 reply shapes:
`HGETALL` is a map, `SMEMBERS` is a set, a sorted-set range with scores is one
`[member, score]` pair per member, `XREAD` and `XREADGROUP` answer a map of
stream to entries, subscription messages and invalidations are pushes, and
`ZSCORE` is a double. Every method answers the same values on either protocol,
so `zrange(key, 0, -1, true)`, `xread(...)` and `xreadgroup(...)` return
`ScoredMember` and `StreamRead` values whichever protocol the connection
negotiated.

## Status

The client is in the tree: the RESP codec, the connection, the pool, the
command surface (including the set algebra, sorted-set trims and pops, and blocking list pops and moves),
SCAN and the collection scans (HSCAN, SSCAN, ZSCAN), transactions, pub/sub
(including pattern subscriptions), client-side caching, sentinel discovery and
failover, cluster routing and redirects, connection and pool stats, the server surface (INFO, TIME, DBSIZE, CONFIG, FLUSHDB and FLUSHALL), RESP3 reply
shapes, scripting, the package manifest (`package.tdm` and `loki.toon`), the
examples and the integration cases.
`./tests/run.sh` runs the cases that need no server;
`REDIS_HOST=127.0.0.1 ./tests/run.sh integration` runs the ones that need a
live Redis.

## Use it

redis-tandem is a Tandem package published in the
[`Unanimous-Inc/packages`](https://github.com/Unanimous-Inc/packages) catalog.
`package.tdm` holds the metadata and `loki.toon` beside it holds the entry, the
targets and the scripts:

```
# package.tdm
name     = "redis-tandem"
version  = "0.1.0"
compiler = "4.13.0"
source   = "Unanimous-Inc/redis-tandem"
loki     = "loki.toon"
```

```
entry: src/main.tdm
deps: []
targets[2]:
  - name: lib
    kind: library
    roots[1]: src
  - name: tests
    kind: test
    sources[31]: tests/cases/0001-resp-parses-every-type.tdm,...
    roots[2]: src,tests
scripts[1]:
  - name: cases
    run: "sh tests/run.sh"
```

```
loki add redis-tandem
```

A program with the package installed writes the import as `"redis-tandem"`:

```tandem
import { connect } from "redis-tandem";
```

The `lib` target typechecks every file under `src/`, the `tests` target
compiles one executable per unit case, and the `cases` script runs
`tests/run.sh`:

```
loki test                 # the unit cases
loki script cases         # ./tests/run.sh
```

```
tandem run examples/tour.tdm -- redis://127.0.0.1:6379
```

## Test it

```
loki test                         # the unit cases, one executable each
loki script cases                 # ./tests/run.sh
./tests/run.sh                    # the cases that need no server
REDIS_HOST=127.0.0.1 ./tests/run.sh integration
```

The `0032` case checks the manifest against the tree: `package.tdm` names the
package, its version, compiler and source, `loki.toon` lists every unit case
under `tests/cases/`, every listed source exists and every root is a directory.

The integration cases need a live Redis and are skipped without `REDIS_HOST`.
The sentinel case also needs a sentinel at `REDIS_SENTINEL_PORT` (default
`26379`) monitoring `mymaster`, and the cluster case needs a cluster node at
`REDIS_CLUSTER_PORT` (default `7000`); CI starts a sentinel with
`redis-server --sentinel` and a three-node cluster with `redis-server
--cluster-enabled yes` before the integration cases. CI runs the unit cases,
compiles the examples, runs the integration cases and every example against a
`redis:8-alpine` service, and runs a short benchmark comparison.

## Benchmark it

```
tandem run bench/bench.tdm -- redis://127.0.0.1:6379 10000 16
tandem run bench/compare.tdm -- redis://127.0.0.1:6379 10000 16
```

`bench/bench.tdm` runs SET and GET, one command per round trip and pipelined
(`pipeline` commands per round trip), and prints the server version from
`INFO server`, the box (CPU count, platform and architecture), each workload's
requests per second, the request count, the elapsed time and the load average.
`bench/compare.tdm` runs the same workloads and `redis-benchmark` on the same
box (`-c 1`, the same request count, `-P 1` and `-P <pipeline>`, `-d 5`) and
prints the two rates beside each other with their ratio, the server version,
the box, the request count and the load average:

```
server redis <version>
box <n> cpus <platform> <arch>
workload               | tandem ops/s   | redis-benchmark ops/s  | ratio
SET sequential         | <tandem>       | <redis-benchmark>      | <tandem / redis-benchmark>
GET sequential         | <tandem>       | <redis-benchmark>      | <tandem / redis-benchmark>
SET pipelined (16)     | <tandem>       | <redis-benchmark>      | <tandem / redis-benchmark>
GET pipelined (16)     | <tandem>       | <redis-benchmark>      | <tandem / redis-benchmark>
requests <n> pipeline <p> load <1m> <5m> <15m>
```

The numbers are only comparable at the same load and request count, which is
why the load average is printed with them. [`docs/benchmark.md`](docs/benchmark.md)
records a run against `redis:8-alpine` with the numbers and the load it saw.
`bench/compare.tdm` needs
`redis-benchmark` on `PATH` (the `redis-tools` package); without it, it prints
the client's own rates, says so, and exits non-zero. CI installs `redis-tools`
and runs a short comparison (`2000` requests, pipeline `16`) against the
service.
