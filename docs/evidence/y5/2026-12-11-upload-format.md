# Upload format on the Quest: PNG or JPEG (11 Dec 2026)

Quest 3S over the USB cable (`adb reverse`), sidecar on jessica (RTX 4000 Ada, both models with FeatUp) through an ssh tunnel from the Mac. Build of branch `emre/quest-review-fixes`. Numbers come from the app's own log (`tools/quest.sh pull-logs`, one `seesaw probe=` line per probe), medians.

## Timings, real world, model A only

| Format | Probes | Upload | Capture to submit | Encode | Network (client − server) | Server | Press to result |
| --- | --- | --- | --- | --- | --- | --- | --- |
| PNG | 26 | 61 KB | 30 ms | 35 ms | 95 ms | 40 ms | 199 ms |
| JPEG (quality 95) | 32 | 15 KB | 33 ms | 1 ms | 71 ms | 39 ms | 143 ms |

In the virtual room PNG gave 199–201 ms press to result (encode 16 ms, network 78–80 ms, 71 probes). With the lens on (A and B), the server takes about 81 ms instead of 40 ms.

## Do the groups change?

The same picture was sent to the sidecar as PNG and as JPEG (quality 95); the JPEG probe was matched to the PNG one (`match_against`), so the share of pixels with the same group ID is the agreement. As a scale, the same picture shifted by 2 pixels (a very small head movement) was compared the same way. Sending the PNG twice gives 100 %.

| Image | DINO v1: JPEG | DINO v1: 2 px shift | DINOv2: JPEG | DINOv2: 2 px shift |
| --- | --- | --- | --- | --- |
| fixture image1 | 98.7 % | 97.5 % | 96.4 % | 92.1 % |
| fixture image2 | 98.1 % | 95.3 % | 96.0 % | 93.5 % |
| test room | 98.6 % | 94.5 % | 94.9 % | 94.1 % |
| living room | 98.7 % | 97.0 % | 95.9 % | 94.3 % |
| saloon | 97.9 % | 93.3 % | 97.2 % | 92.9 % |
| street | 96.8 % | 94.7 % | 95.2 % | 92.8 % |

## Decision

JPEG is the default (spec J: the faster one unless JPEG changes the groups noticeably). It saves 56 ms per probe (28 %), and it changes fewer pixels than a 2-pixel shift does, so its effect is smaller than ordinary hand-held jitter. Models A and B get the same JPEG, so the agreement between them stays a fair comparison. `tools/quest.sh backend usb - png` switches a headset back to PNG.

Not done: keeping one HTTP connection open. Network time is 71 ms for a 15 KB upload over the cable plus the ssh tunnel to jessica; the log does not separate connection setup from transfer, so whether keep-alive would save more than 10 ms needs its own measurement.
