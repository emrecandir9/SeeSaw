# Recomputed from the raw logs

Session 1 (adb logcat, lens state from reply size).

### Session 1, lens off, model A only (n = 33)

| ms | median | IQR | p90 | min - max |
| --- | --- | --- | --- | --- |
| Press to result (capture to submit + client) | 98.5 | 98.2 - 98.8 | 112.5 | 84.7 - 126.6 |
| Capture to submit | 71.2 | 69.8 - 72.1 | 73.6 | 65.4 - 75.8 |
| Client total | 27.5 | 26.3 - 29.2 | 40.3 | 18.6 - 54.7 |
| Server total | 12.6 | 11.3 - 13.6 | 28.2 | 9.6 - 39.8 |
| Network (client - server) | 14.9 | 12.9 - 15.9 | 16.8 | 6.2 - 18.7 |
| JPEG encode | 0.9 | 0.8 - 0.9 | 1.1 | 0.8 - 1.3 |

### Session 1, lens on, models A and B (n = 32)

| ms | median | IQR | p90 | min - max |
| --- | --- | --- | --- | --- |
| Press to result (capture to submit + client) | 100.4 | 100.2 - 100.7 | 100.9 | 99.3 - 128.5 |
| Capture to submit | 71.9 | 69.2 - 73.0 | 73.6 | 65.9 - 75.4 |
| Client total | 29.1 | 27.6 - 31.4 | 34.3 | 25.2 - 59.3 |
| Server total | 16.6 | 16.4 - 17.4 | 18.3 | 13.7 - 41.0 |
| Network (client - server) | 12.8 | 11.3 - 15.1 | 17.3 | 8.6 - 22.0 |
| JPEG encode | 0.9 | 0.8 - 1.0 | 1.1 | 0.8 - 1.6 |

### Lens on minus lens off, session 1: difference of medians, 95 % bootstrap interval

| ms | difference | 95 % interval |
| --- | --- | --- |
| Press to result (capture to submit + client) | +1.9 | +1.6 to +2.2 |
| Capture to submit | +0.7 | -1.3 to +2.1 |
| Client total | +1.6 | -0.2 to +3.9 |
| Server total | +4.0 | +3.3 to +4.8 |
| Network (client - server) | -2.2 | -3.8 to -0.6 |
| JPEG encode | +0.0 | +0.0 to +0.1 |

Session 2 (script log, during a headset screen recording; not used above).

### Session 2, lens off, excluding the first probe and the 11 s capture outlier (n = 14)

| ms | median | IQR | p90 | min - max |
| --- | --- | --- | --- | --- |
| Press to result (capture to submit + client) | 98.8 | 98.5 - 111.7 | 112.4 | 98.3 - 126.7 |
| Capture to submit | 72.6 | 71.4 - 73.1 | 73.4 | 70.5 - 74.8 |
| Client total | 27.1 | 25.4 - 39.4 | 40.4 | 23.7 - 55.4 |
| Server total | 12.4 | 11.3 - 26.3 | 29.6 | 8.0 - 39.9 |
| Network (client - server) | 14.3 | 12.7 - 15.4 | 16.4 | 8.4 - 17.3 |
| JPEG encode | 0.9 | 0.8 - 0.9 | 1.1 | 0.8 - 1.2 |
