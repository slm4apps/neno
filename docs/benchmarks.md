# Benchmarks

All numbers here were measured with Neno 0.1 on one mid-range Android phone, on the jobs listed below.
The comparison uses one small link shortener (make a link, follow it, look it up, miss), built five ways.

## Neno alone

Neno 0.1, from the three-app phone run (todo, link shortener, pet store; a list of 10 rows; `wrk` 10 seconds per step).

About 1,750 read requests a second from 4 to 64 connections, 1.5 ms median at 4 connections, 35 ms median at 64.
Idle memory about 0.7 MB, start to first answer 51 to 101 ms. About 850 writes a second, each saved to the store.

<img src="img/speed.svg" alt="Four figures measured with Neno 0.1 for a built program on one phone: binary 918 KB, idle memory about 0.7 MB, about 1,750 read requests a second, start to first answer 51 to 101 ms." width="800">

## Next to other servers

<img src="img/compare.svg" alt="Requests a second, measured with Neno 0.1 on one phone. Look-ups that miss, 16 clients: Neno 1,705, Rust 1,602, Go 1,385, Express 527, Flask 209. Look-ups that hit, 64 clients: Rust 2,006, Go 1,954, Neno 1,613, Express 485, Flask 197." width="800">

Reads (look up, miss): Neno is in the same band as Rust and Go, about three times Express and about eight times Flask.

### How the comparison was taken

- Device: Samsung Galaxy A54 (Exynos 1380, 8 cores, Android 17). The load tool (`wrk`, 5 seconds per step)
  ran on the same phone over its loopback address, one server at a time.
- Servers, each on its own defaults: Neno (a program built by `neno build`), Express (Node v26), Flask
  (Python 3.14, its own server), Rust (axum 0.8) and Go (`net/http`).
- Requests per second, with the median delay in brackets. One run per row: differences under about 10 percent are noise.
- Every server closes every connection after its reply.

### Reads, every server closing every connection

| test | clients | neno | express | flask | rust | go |
|---|---|---|---|---|---|---|
| look up (hit) | 1 | 497.30 (452.00us) | 147.70 (1.95ms) | 39.42 (7.13ms) | 576.18 (567.00us) | 536.92 (525.00us) |
| look up (hit) | 16 | 1376.58 (8.70ms) | 464.68 (33.16ms) | 201.40 (77.09ms) | 1742.25 (3.31ms) | 1695.95 (3.68ms) |
| look up (hit) | 64 | 1613.40 (37.39ms) | 484.91 (130.14ms) | 196.58 (322.46ms) | 2006.35 (13.16ms) | 1954.41 (14.71ms) |
| look up (miss) | 1 | 779.02 (406.00us) | 431.84 (1.12ms) | 120.56 (5.40ms) | 736.65 (428.00us) | 563.07 (635.00us) |
| look up (miss) | 16 | 1705.24 (8.28ms) | 527.16 (29.16ms) | 208.76 (74.83ms) | 1602.41 (3.56ms) | 1385.46 (4.24ms) |
| look up (miss) | 64 | 1697.65 (36.09ms) | 534.39 (119.02ms) | 203.49 (311.11ms) | 1546.88 (16.77ms) | 1710.75 (15.40ms) |

The table has 1,000 rows.
