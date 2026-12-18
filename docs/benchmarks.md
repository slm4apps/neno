# Benchmarks

The numbers under "Neno alone" and "Same day" were taken on 18 December 2026 on one phone, in one session, with the load tool running on the same phone, on the jobs listed below. Each figure is the median of three runs, alternating the versions. The older comparisons at the end of this page were taken on 15 December and are marked as such.

## Neno alone

From the three-app phone run (todo, link shortener, pet store; a list of 10 rows; `wrk` 10 seconds per step).

About 1,000 read requests a second from 4 to 64 connections (960 to 1,150 across the three apps), 2.8 to 3.1 ms median at 4 connections, 60 to 65 ms median at 64.
Writes are bound by the disk sync: 30 to 93 a second on the safe default (and 600 to 960 with `NENO_DB_JOURNAL=wal NENO_DB_SYNC=normal`; one run each). Idle memory about 4.2 MB, start to
first answer about 120 ms (82 to 222 ms in 15 runs), binary 1.22 MB with SQLite compiled in.

<img src="img/speed.svg" alt="Four figures for a built Neno program on one phone: binary 1.22 MB with SQLite compiled in, idle memory about 4.2 MB, about 1,000 read requests a second, start to first answer about 120 ms." width="800">

## Same day

Same phone, same session, same method, every request closing its connection (as Neno does after each reply): the link shortener with a 1,000 row table, 5 seconds per step, requests a second, median of three alternating runs.

| test | clients | Neno (this release) | Neno (the previous release) | Flask |
|---|---|---|---|---|
| look up a link | 16 | 1,090 | 1,033 | 155 |
| look up a link | 64 | 963 | 1,116 | 165 |
| unknown code (404) | 16 | 1,344 | 1,356 | 162 |
| unknown code (404) | 64 | 1,019 | 1,474 | 173 |

The list reads of the three example apps (a list of 10 rows) were within the noise of the previous release on the same day: about 960 to 1,150 a second for this release against about 910 to 1,080 for the previous one, from 4 to 64 connections. At 64 connections the unknown-code reply of the shortener was slower in this release in this run (three runs each); the list reads were not. This page does not say why.
Express, Rust and Go were not run on 18 December (Express is not installed on the phone any more, and Rust and Go need toolchains that are not set up), so there is no same-day comparison with them.
The phone itself ran slower on 18 December than on 15 December: the same shortener look-up on Flask gave about 160 a second, against about 200 on 15 December, and Neno's look-ups about 1,000 to 1,100 against about 1,400 to 1,600. The phone was charging over USB with battery saver on and its load average was 15 to 20; with battery saver off, one pair of runs gave the same figures.

## More detail

### The 15 December comparison (older phone conditions)

The tables below were taken on 15 December 2026, when the phone ran faster than on 18 December. Compare rows only within one table, and use the same-day table above for any comparison with this release. They use one small link shortener (make a link, follow it, look it up, miss), built five ways.

### How the comparison was taken

- Device: Samsung Galaxy A54 (Exynos 1380, 8 cores, Android 17), 15 December 2026. The load tool (`wrk`, 5 seconds per step)
  ran on the same phone over its loopback address, one server at a time.
- Servers, each on its own defaults: Neno (a program built by `neno build`), Express (Node v26 with `node:sqlite`), Flask
  (Python 3.14, its own server), Rust (axum 0.8 with the bundled C SQLite), Go (`net/http` with `modernc.org/sqlite`, a pure Go
  SQLite that is a different implementation from the C library the others use). All on SQLite defaults (journal delete,
  synchronous full). `neno fast` is the same Neno binary started with `NENO_DB_JOURNAL=wal NENO_DB_SYNC=normal`; the default
  stays the safe one.
- Requests per second, with the median delay in brackets. One run per row: differences under about 10 percent are noise.
- A Neno create is two commits (the row and its counter); the frameworks do one.
- A Neno server closes every connection after its reply. The first table lets the frameworks keep
  connections open; the second makes every server close every connection, which is the fair one for Neno.

### Every server closing every connection

| table | test | clients | neno strict | neno fast | express | flask | rust | go |
|---|---|---|---|---|---|---|---|---|
| empty | create | 1 | 51.90 (14.10ms) | 640.17 (587.00us) | 38.12 (15.41ms) | 76.81 (10.38ms) | 62.17 (13.16ms) | 85.69 (8.15ms) |
| empty | create | 16 | 28.58 (563.62ms) | 851.27 (16.45ms) | 44.02 (260.39ms) | 92.18 (135.02ms) | 73.56 (211.56ms) | 74.44 (213.49ms) |
| empty | create | 64 | 84.01 (686.10ms) | 836.96 (71.90ms) | 62.79 (1.01s) | 108.35 (543.45ms) | 125.42 (429.40ms) | 116.72 (539.77ms) |
| 1000 | NAVIGATE | 1 | 84.99 (6.88ms) | 751.55 (450.00us) | 104.90 (6.78ms) | 67.72 (12.68ms) | 83.40 (8.58ms) | 66.66 (10.51ms) |
| 1000 | NAVIGATE | 16 | 156.13 (93.22ms) | 1481.94 (9.48ms) | 61.94 (248.70ms) | 111.95 (127.50ms) | 156.11 (91.27ms) | 60.69 (196.78ms) |
| 1000 | NAVIGATE | 64 | 63.12 (1.04s) | 665.08 (86.06ms) | 61.98 (1.00s) | 90.28 (528.52ms) | 95.97 (554.45ms) | 149.93 (400.05ms) |
| 1000 | LOOK | 1 | 497.30 (452.00us) | 491.42 (480.00us) | 147.70 (1.95ms) | 39.42 (7.13ms) | 576.18 (567.00us) | 536.92 (525.00us) |
| 1000 | LOOK | 16 | 1376.58 (8.70ms) | 1364.48 (9.54ms) | 464.68 (33.16ms) | 201.40 (77.09ms) | 1742.25 (3.31ms) | 1695.95 (3.68ms) |
| 1000 | LOOK | 64 | 1613.40 (37.39ms) | 1549.25 (35.88ms) | 484.91 (130.14ms) | 196.58 (322.46ms) | 2006.35 (13.16ms) | 1954.41 (14.71ms) |
| 1000 | MISS | 1 | 779.02 (406.00us) | 871.79 (351.00us) | 431.84 (1.12ms) | 120.56 (5.40ms) | 736.65 (428.00us) | 563.07 (635.00us) |
| 1000 | MISS | 16 | 1705.24 (8.28ms) | 1685.60 (7.73ms) | 527.16 (29.16ms) | 208.76 (74.83ms) | 1602.41 (3.56ms) | 1385.46 (4.24ms) |
| 1000 | MISS | 64 | 1697.65 (36.09ms) | 1735.91 (33.24ms) | 534.39 (119.02ms) | 203.49 (311.11ms) | 1546.88 (16.77ms) | 1710.75 (15.40ms) |
| 1000 | MIXED | 16 | 48.97 (240.04ms) | 997.05 (12.48ms) | 69.70 (218.50ms) | 91.58 (129.89ms) | 151.51 (89.20ms) | 60.41 (214.97ms) |
| 1000 | MIXED | 64 | 54.77 (1.15s) | 1119.57 (47.42ms) | 54.66 (938.12ms) | 64.23 (858.88ms) | 190.99 (282.68ms) | 99.24 (617.34ms) |

Reads (look up, miss): Neno is in the same band as Rust and Go, about three times Express and about eight times Flask.
Writes on defaults are level with the others because all of them wait for the disk. Only `neno fast`, which is not
the default, reaches several hundred.

<img src="img/bench-reads.svg" alt="Bar chart of requests a second at 64 clients with every server closing every connection: look-up is 1,613.40 for neno strict, 1,549.25 for neno fast, 484.91 for Express, 196.58 for Flask, 2,006.35 for Rust, 1,954.41 for Go; miss is 1,697.65, 1,735.91, 534.39, 203.49, 1,546.88 and 1,710.75." width="800">

<img src="img/bench-creates.svg" alt="Bar chart of creates a second at 1, 16 and 64 clients with every server closing every connection: on the default settings the writes are level with the other servers, and only neno fast, which is not the default, reaches several hundred." width="800">

### Frameworks keeping connections open

| table | test | clients | neno strict | neno fast | express | flask |
|---|---|---|---|---|---|---|
| empty | create | 1 | 51.90 (14.10ms) | 640.17 (587.00us) | 96.94 (9.10ms) | 101.01 (8.45ms) |
| empty | create | 16 | 28.58 (563.62ms) | 851.27 (16.45ms) | 78.80 (198.33ms) | 101.75 (137.34ms) |
| empty | create | 64 | 84.01 (686.10ms) | 836.96 (71.90ms) | 80.87 (613.05ms) | 76.29 (486.37ms) |
| 1000 | NAVIGATE | 1 | 84.99 (6.88ms) | 751.55 (450.00us) | 72.58 (13.41ms) | 59.71 (13.62ms) |
| 1000 | NAVIGATE | 16 | 156.13 (93.22ms) | 1481.94 (9.48ms) | 90.45 (170.03ms) | 79.75 (131.73ms) |
| 1000 | NAVIGATE | 64 | 63.12 (1.04s) | 665.08 (86.06ms) | 81.52 (655.11ms) | 57.32 (522.96ms) |
| 1000 | LOOK | 1 | 497.30 (452.00us) | 491.42 (480.00us) | 758.32 (825.00us) | 92.26 (5.79ms) |
| 1000 | LOOK | 16 | 1376.58 (8.70ms) | 1364.48 (9.54ms) | 1351.84 (10.96ms) | 201.25 (77.02ms) |
| 1000 | LOOK | 64 | 1613.40 (37.39ms) | 1549.25 (35.88ms) | 1421.88 (45.23ms) | 201.20 (310.59ms) |
| 1000 | MISS | 1 | 779.02 (406.00us) | 871.79 (351.00us) | 1560.50 (534.00us) | 128.78 (5.18ms) |
| 1000 | MISS | 16 | 1705.24 (8.28ms) | 1685.60 (7.73ms) | 1610.19 (9.57ms) | 208.14 (74.42ms) |
| 1000 | MISS | 64 | 1697.65 (36.09ms) | 1735.91 (33.24ms) | 1732.65 (39.12ms) | 208.43 (302.03ms) |
| 1000 | MIXED | 16 | 48.97 (240.04ms) | 997.05 (12.48ms) | 85.78 (191.03ms) | 96.86 (127.30ms) |
| 1000 | MIXED | 64 | 54.77 (1.15s) | 1119.57 (47.42ms) | 193.37 (277.80ms) | 120.72 (465.87ms) |

Here Express and Flask keep connections open and Neno does not. Express with keep-alive is level with Neno on reads, at
about 1,350 to 1,750 a second at 16 and 64 connections. Rust and Go with keep-alive reach about 10,000 look-ups a second at
64 connections (10,419 and 10,714, against Neno's 1,613). Neno is slower to create
on the safe default.

<img src="img/bench-keepalive.svg" alt="Bar chart of look-ups a second at 64 clients when the frameworks keep connections open and Neno does not: neno strict 1,613.40, neno fast 1,549.25, Express 1,421.88, Flask 201.20, Rust 10,419, Go 10,714." width="800">
