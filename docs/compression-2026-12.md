# Compression and transfer: measurements and options (December 2026)

Status: **option A implemented in 0.1.8** (zstd-1 per blob, stored
compressed on the hub), together with the push memory fix (see "Found on
the way"). Option B is still open. Measured results are in "Result in
0.1.8" at the end.

## What was measured

Four benchmarks on read-only copies of real worlds, never the originals:

| World | Size | Notes |
|---|---|---|
| small-prism | 1.4 GB | vanilla, with a 1.2 GB DistantHorizons `.sqlite` |
| medium-bwaa | 2.1 GB | vanilla |
| large-newworld | 4.5 GB | vanilla |
| modpack-cobbleverse | 7.7 GB | Cobblemon modpack |
| cobbleverse, older save | 5.2 GB | the same world 4 days earlier, used for successive saves |

Machine: Ryzen 7 5800X, btrfs on NVMe, loopback network. Every blob of the
four worlds (16.7 GB, 33,973 blobs) was cut with the product's own chunker
and skip rules. Byte counts, CPU time and memory are reliable. Wall times
vary by up to ±40 %, because the four benchmarks ran at the same time.

The raw results, scripts and logs are outside the repo in
`~/minesync-bench/results/` (`algorithms.md`, `chunking.md`, `region.md`,
`e2e.md`).

## Today (0.1.7)

- FastCDC 256 KiB / 512 KiB / 2 MiB on files of 2 MiB or more.
- gzip level 1 per blob, kept only if it saves at least 5 %. Blobs under
  1 KiB and already compressed formats are skipped.
- The hub stores blobs raw. On download it gzips a blob again, but only
  when one of its two gzip slots is free; otherwise it sends the blob raw.

| | small | medium | large | modpack |
|---|---|---|---|---|
| Push, bytes sent vs raw | −7 % | −14 % | −13 % | −27 % |
| Pull, bytes sent vs raw | −3 % | −6 % | −5 % | −14 % |
| Hub disk | = raw | = raw | = raw | = raw |

Pull saves less than push because of the hub's free-slot rule. On a slow
link the slots are mostly free, so pull should move closer to push. Over
ZeroTier at 10–100 Mbit/s, the link is the bottleneck, not the CPU.

## Findings

### 1. The codec barely changes the size

Region chunks are already zlib-compressed by Minecraft, so every general
codec lands within 1.2 points of the others:

| Codec | Size after the skip rules | Compress (MB/s per core) | Decompress (MB/s per core) |
|---|---:|---:|---:|
| gzip-1 (today) | 80.2 % | 61 | 295 |
| zstd-1 | 79.7 % | 657 | 1093 |
| zstd-3 | 79.3 % | 316 | 1218 |
| lz4 | 80.5 % | 1131 | 1165 |

- **zstd-1 does not save bytes; it saves CPU.** It is about 10× faster to
  compress and 3–4× faster to decompress. Compressing all 16.5 GB on one
  core takes 270 s with gzip-1 and 25 s with zstd-1.
- **Trained dictionaries and streaming one frame per file:** ±0.05 and
  +0.05–0.5 points. Not worth it.
- **Dart implementations:** `archive` 4.7.1 (pure Dart, already in the
  workspace) produces byte-identical zstd at L1/L3. It compresses at
  ~330 MB/s and decompresses at ~830 MB/s: about 5× gzip-1 with no native
  library. An FFI binding to libzstd is another ~2× faster, but it means
  shipping `.so`/`.dll`/`.dylib` files for x64 and arm64, and the hub
  image (distroless) has none. `archive`'s encoder only exists since
  September 2026.

### 2. Chunking parameters are right

- **Smaller chunks:** at most −5.9 % bytes, for 6× more PUTs.
- **Sector-aligned cuts:** −0.1–0.2 %.
- **Speed:** SHA-256 (320 MB/s per worker) limits the scan, not FastCDC
  (650–830 MB/s).

Keep 256 KiB / 512 KiB / 2 MiB.

### 3. Re-encoding `.mca` byte-exact (zlib → zstd) is not worth it

- **Small gain:** −7 to −13 % with exact reconstruction.
- **Slow:** 2–5× slower than today, because the sender must also
  re-deflate to check that the bytes come back identical.
- **Fragile:**
  - Cobbleverse was written by standard zlib (99.99 % reproducible).
  - The vanilla worlds were written by zlib-ng, and reproduce only if
    Minecraft's exact write path is replayed.
  - Dart's own zlib reproduces 0 %.
  - A different JDK, zlib-ng version or mod (C2ME, Paper) breaks matching
    with no warning.

### 4. The real gain is in the region files' dead bytes

**33–51 % of every `.mca` file is dead space:** sector padding and pieces
of chunks Minecraft no longer points to. Those bytes are neither
decompressible nor compressible, and today they are uploaded in full.

**Two successive saves of the Cobbleverse** (shared files only):

| Scheme | Sent | vs today |
|---|---:|---:|
| Today | 3,608 MB | – |
| One blob per Minecraft chunk, original bytes, byte-identical file (header and dead bytes in a side blob) | 3,157 MB | −12.5 % |
| One blob per Minecraft chunk, dead bytes dropped | ~2,360 MB | −34 % |

**First upload:** dropping the dead bytes saves about −25 %.

**Between the two saves,** 75 % of the chunks inside changed files were
rewritten. Chunk-level deduplication therefore only helps for the
remaining quarter.

### Found on the way: push memory (fixed)

- **The bug:** a push kept every uploaded blob in memory until it ended,
  about 1 GB of client RAM per GB pushed. With a 256 MB heap the client
  died after ~250 MB uploaded.
- **The cause:** one listener per blob on the cancel token, which never
  completes during a normal push.
- **The fix:** commit `c87ea3d`. Pushing medium-bwaa now peaks at 199 MB
  instead of 2.3 GB.
- **Effect on the other numbers:** the client memory figures in `e2e.md`
  were measured before this fix.

## Options

### A. zstd-1 per blob, stored compressed on the hub (recommended)

**What changes:**
- Clients compress with zstd-1 instead of gzip-1, with the same skip
  rules, using `archive` (pure Dart).
- The hub keeps each blob as it arrives, compressed, and serves it as it
  is, with no work on download.

**Gains:**

| | Today | With A |
|---|---|---|
| Push bytes | −7…−27 % | about the same (−0.5 points) |
| Pull bytes | −3…−14 % | same as push: −7…−27 %; modpack 6.95 → ~5.9 GB |
| Hub disk | = raw | about −20 % |
| Client compression CPU | 1× | about 5× less |
| Hub CPU per download | gzip when a slot is free (~30 s/GB) | none |

**Cost:**
- **Wire:** `Content-Encoding: zstd` on PUT and GET, negotiated with
  `Accept-Encoding`.
  - The hub keeps accepting gzip and raw uploads from 0.1.6/0.1.7 clients.
  - For a client that does not accept zstd, the hub decompresses on the
    fly and sends the blob raw or as gzip.
  - New clients talking to an old hub keep using gzip. Its version is
    already known from `GET /hub` (`HubInfo.version`, `api`).
- **Hub disk format:**
  - A blob is stored as `<hash>` (raw) or `<hash>.zst`, and both are
    readable. Nothing is migrated: old blobs stay raw, new ones arrive
    compressed.
  - Hashes do not change, because they are computed on the raw bytes.
  - The places that read the bytes or the size must handle both forms:
    - the size check added in H10 (`hasSized`): the zstd frame header
      holds the raw size;
    - ZIP export, pack downloads, GC, recovery and range requests
      (`offset` on resumed downloads).
- **Hub decompression cost:** the hub must decompress whenever it needs
  the raw bytes (ZIP export, old clients, a range). At ~830 MB/s that is
  cheap.
- **Size of the work:** medium. Mostly hub (blob store, server, export)
  and `ms_core` (`compress.dart`, `hub_client.dart`), plus compatibility
  tests between old and new client/hub pairs.
- **Risk:** low to medium. The format is standard, but `archive`'s
  encoder is young. A fallback to gzip when zstd fails is cheap.

### B. Region files sent by Minecraft chunk, without the dead bytes

**What changes:**
- The client splits `.mca` files at chunk boundaries and uploads each
  chunk's compressed bytes as a blob.
- The receiver writes a compact, canonical `.mca`. It is just as playable,
  but **not byte-identical** to the sender's copy.

**Gains:** about −25 % on the first upload and about −34 % between
successive saves, on top of A.

**Cost:**
- **High.** It is a new file kind in the manifest, and a file's identity
  becomes a hash of its chunks, no longer of its bytes.
- **The file check changes:** whether a local file is in sync can no
  longer be decided from its bytes alone. This affects scan, conflicts,
  dirtyLocal and the ZIP export.
- **Many small blobs:** ~450k new blobs between the two Cobbleverse saves.
  They would need bundling per push.
- **Product decision:** today MineSync promises that every PC has exactly
  the same files. B breaks that promise for `.mca` files.
- **Middle ground:** cut at chunk boundaries, keep the original bytes, and
  put header and dead bytes in a side blob. The file stays byte-identical
  and saves −12.5 %, with no zlib reproduction.

### C. Not worth doing

- Byte-exact zlib → zstd re-encoding (point 3).
- Trained dictionaries.
- Smaller chunks or sector-aligned cuts.
- lz4: faster than zstd-1, but larger output, and on a slow link the
  bytes are what count.

## Suggested order

1. **A**, in a version of its own. It also removes the hub's gzip slots,
   which make pull bytes unpredictable today.
2. **B (or its byte-identical middle ground) only after A,** and only if
   transfer times on slow links are still a problem. Its value depends on
   how often worlds are synced between sessions, which the benchmark could
   not measure.

## Not measured

- **Platforms:** Windows, macOS and arm64 were not measured.
- **Real network:** ZeroTier times are projections (bytes ÷ link speed).
- **Flutter:** performance inside the desktop app's isolates was not
  measured.
- **Successive saves:** only one pair, 4 days apart. A single autosave was
  not measured.

## Result in 0.1.8

Same machine and setup as the 0.1.7 baseline (loopback, hub and client
heaps capped at 256 MB), on copies of two worlds. Pushed and then pulled
into an empty folder; the pulled files are identical (only `session.lock`,
excluded on purpose, and an empty folder are not copied).

| | medium-bwaa 0.1.7 | medium-bwaa 0.1.8 | modpack 0.1.7 | modpack 0.1.8 |
|---|---:|---:|---:|---:|
| Push time | 62–64 s | 21.8 s | 212 s | 136 s |
| Push bytes sent | 1.91 GB | 1.91 GB | 5.90 GB | 5.85 GB |
| Pull time | 17–30 s | 10.8 s | 95 s | 75 s |
| Pull bytes sent | 2.08 GB | 1.91 GB | 6.95 GB | 5.88 GB |
| Hub disk | 2.22 GB | 1.90 GB | 8.05 GB | 5.82 GB |
| Client peak RAM, push | 2.3 GB | 84 MB | 5.5 GB | 119 MB |
| Client peak RAM, pull | 0.38 GB | 244 MB | 0.47 GB | 268 MB |
| Hub peak RAM | 0.31 GB | 211 MB | 0.34 GB | 259 MB |

Wall times on a busy machine vary by up to ±40 %; bytes and memory are
reliable. With hubs before 0.1.8 the client keeps sending gzip, and blobs
stored before 0.1.8 stay raw on the hub (sent as zstd to new clients).
