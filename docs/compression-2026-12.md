# Compression of the world files (December 2026)

**Decision, in place since 0.1.8:** clients compress each blob with zstd
level 1 (pure Dart, `package:archive`). The hub stores the blob as it arrives
and serves it as it is. Clients and hubs older than 0.1.8 keep using gzip or
raw bytes, and blobs stored before 0.1.8 stay raw.

## Why zstd-1

Minecraft already compresses the chunks inside its region files, so the codec
barely changes the size. It changes the CPU time. Measured on 16.7 GB from
four real worlds, with the product's own chunks and skip rules:

| Codec | Size | Compress (MB/s per core) | Decompress (MB/s per core) |
|---|---:|---:|---:|
| gzip-1 | 80.2 % | 61 | 295 |
| zstd-1 | 79.7 % | 657 | 1093 |
| zstd-3 | 79.3 % | 316 | 1218 |
| lz4 | 80.5 % | 1131 | 1165 |

These are native speeds. In pure Dart zstd-1 compresses at about 330 MB/s and
decompresses at about 830 MB/s, with no native library to ship.

## Result

Hub and client on one PC, heaps capped at 256 MB. Times vary by up to 40 %;
bytes and memory are reliable.

| | Vanilla world, 2.1 GB: 0.1.7 | 0.1.8 | Modpack, 7.7 GB: 0.1.7 | 0.1.8 |
|---|---:|---:|---:|---:|
| Push time | 62 to 64 s | 21.8 s | 212 s | 136 s |
| Push, bytes sent | 1.91 GB | 1.91 GB | 5.90 GB | 5.85 GB |
| Pull time | 17 to 30 s | 10.8 s | 95 s | 75 s |
| Pull, bytes sent | 2.08 GB | 1.91 GB | 6.95 GB | 5.88 GB |
| Hub disk | 2.22 GB | 1.90 GB | 8.05 GB | 5.82 GB |
| Client peak memory, push | 2.3 GB | 84 MB | 5.5 GB | 119 MB |

The drop in memory comes from a separate fix: a push used to keep every
uploaded blob until it ended.

## Left as it is

- **Chunk sizes** (256 KiB, 512 KiB, 2 MiB): smaller chunks save at most 5.9 %
  of the bytes and need six times as many uploads.
- **Dictionaries, one frame per file, lz4, re-encoding region files:** little
  or no gain, or not reproducible byte for byte.

## Still open

Between 33 and 51 % of a region file is dead space. Sending region files one
Minecraft chunk at a time without it would save about 25 % on the first upload
and 34 % between two saves, but the files would no longer be identical on every
PC. Keeping the dead bytes in a side blob keeps them identical and saves
12.5 %. Worth doing only if transfers on slow links are still a problem.

Not measured: Windows, macOS, arm64 and a real ZeroTier link.
