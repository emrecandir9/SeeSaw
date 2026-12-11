"""Model B, frozen DINOv2 ViT-S/14: patch features and last-layer CLS-to-patch attention.

RealBackend, which serves model A and model B, also lives here.

The backbone comes from the pinned facebookresearch/dinov2 torch hub repo, the
same backbone FeatUp wraps.
"""

import logging
import time
import warnings

import numpy as np
import torch

from contract import GRID, IMAGE_SIZE, K, ContractError, ProbeRequest, build_result, ok_body, unavailable
from processing.grouping import (
    cluster_from,
    cluster_groups,
    group_attention,
    live_groups,
    order_centroids,
    pixel_labels,
    relabel_by_height,
    upsample_nearest,
)
from processing.history import ProbeHistory
from processing.matching import match_groups, match_similarity, remap

from models.base import (  # noqa: F401
    IMAGENET_MEAN,
    IMAGENET_STD,
    EncoderOutput,
    QKVClsAttention,
    channel_norm,
    finish,
    jbu_upsample,
    pick_device,
    synchronize,
    to_input,
)

HUB_REPO = "facebookresearch/dinov2:7764ea0f912e53c92e82eb78a2a1631e92725fc8"
MODEL_ID = "dinov2_vits14"
log = logging.getLogger("seesaw.dinov2")


class Dinov2Encoder:
    model_id = MODEL_ID
    patch = 14
    grid = GRID

    def __init__(self, device: str, upsampler: str = "nearest"):
        if upsampler not in ("nearest", "featup"):
            raise ValueError(f"upsampler must be 'nearest' or 'featup', got {upsampler!r}")
        self.device = device
        self.upsampler = upsampler
        self.execution_path: str | None = None
        self._jbu = None
        if upsampler == "featup":
            # Our pinned backbone + FeatUp's upsampler weights; plan p.7 allows another copy of the
            # backbone if it gives the same features (checked in tests/test_featup.py).
            from models.featup_jbu import load_jbu

            self._jbu, self.execution_path = load_jbu(device)
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")  # xFormers availability notices
            # skip_validation: the fork check calls the GitHub API (60 requests/hour unauthenticated)
            # and fails when that limit is used up. HUB_REPO pins a commit on the official main branch.
            model = torch.hub.load(HUB_REPO, MODEL_ID, trust_repo=True, skip_validation=True, verbose=False)
        self.model = model.eval().to(device)
        self._attention = QKVClsAttention(self.model.blocks[-1].attn)

    def synchronize(self) -> None:
        synchronize(self.device)

    @torch.inference_mode()
    def encode(self, image: np.ndarray) -> EncoderOutput:
        x = to_input(image, IMAGENET_MEAN, IMAGENET_STD, self.device)
        tokens = self.model.forward_features(x)["x_norm_patchtokens"][0]  # (256, 384)
        # FeatUp's featurizer output (use_norm=True): K-means centroids and FeatUp's
        # upsampled features then live in the same space.
        low = channel_norm(tokens)
        out = finish(low, self._attention.cls_row[0], GRID)
        if self._jbu is not None:
            out.upsample = lambda: jbu_upsample(self._jbu, low, x, GRID)  # 16x16 -> 256x256 -> 224x224
        return out


class RealBackend:
    """Serves one or more encoders; models lists their IDs in order (model A first)."""

    def __init__(self, encoders: list, history: ProbeHistory):
        self.encoders = {encoder.model_id: encoder for encoder in encoders}
        self.history = history
        self.models = list(self.encoders)
        self.device = encoders[0].device
        self.served = {model_id: 0 for model_id in self.models}  # probes per model since startup, warm-up excluded

    def warm_up(self) -> None:
        # One full probe per model on a color ramp, through the real path with "auto" groups (encode, FeatUp, the
        # K-means of every candidate count, assignment): the first user probe then pays none of it. The first
        # K-means also imports scikit-learn: seconds, not on a probe.
        ramp = np.arange(IMAGE_SIZE, dtype=np.uint8)
        image = np.stack(np.broadcast_arrays(ramp[None, :], ramp[:, None], np.uint8(128)), axis=-1).copy()
        for model_id, encoder in self.encoders.items():
            started = time.perf_counter()
            self.handle(ProbeRequest(probe_id=f"warm-up-{model_id}", session_id="warm-up", models=[model_id],
                                     match_against={}, reset_history=True, image=image, groups="auto"), "valid")
            encoder.synchronize()
            log.info("warm-up of %s on %s took %.0f ms", model_id, self.device, (time.perf_counter() - started) * 1000)
        self.history.reset("warm-up")
        match_groups(np.zeros((K, 1)), np.zeros((K, 1)))  # builds the 8! permutation table once

    def handle(self, req: ProbeRequest, scenario: str) -> dict:
        if scenario != "valid":
            raise ContractError(400, "invalid_input", "X-Mock-Scenario is only available in mock mode", req.probe_id)
        unknown = [m for m in req.models if m not in self.models]
        if unknown:
            raise unavailable(f"model not available: {', '.join(unknown)}", req.probe_id)
        if req.reset_history:
            self.history.reset(req.session_id)
        results = [self._result(self.encoders[model_id], req) for model_id in req.models]
        return ok_body(req.probe_id, "real", results, 0.0)

    def _result(self, encoder, req: ProbeRequest) -> dict:
        timings: dict[str, float | None] = {"encode": None, "cluster": None, "featup": None, "assign": None, "match": None}

        t0 = time.perf_counter()
        out = encoder.encode(req.image)
        encoder.synchronize()
        t1 = time.perf_counter()

        # E3: the last probe the client applied for this model (unknown ID = reset). Its groups seed this probe's
        # K-means (warm start), so groups stay put from probe to probe; "auto" keeps the count it chose first.
        wanted = req.match_against.get(encoder.model_id)
        previous = self.history.get(req.session_id, encoder.model_id, wanted) if wanted else None
        if previous is not None and (req.groups == "auto" or req.groups == live_groups(previous)) and live_groups(previous) >= 2:
            raw_labels, centroids = cluster_from(out.features, previous, K)
        else:
            raw_labels, centroids, _ = cluster_groups(out.features, req.groups, K)
        patch_labels = relabel_by_height(raw_labels.reshape(encoder.grid, encoder.grid), K)
        ordered = order_centroids(raw_labels, patch_labels, centroids)
        t2 = time.perf_counter()

        # Paper and plan p.6: group mean of the patch attention over each group's patches.
        attention = group_attention(patch_labels, out.patch_attention, K)
        featup_ms = 0.0
        if out.upsample is not None:
            f0 = time.perf_counter()
            pixels = out.upsample()  # (224*224, dim)
            featup_ms = (time.perf_counter() - f0) * 1000
            labels = pixel_labels(pixels, patch_labels, ordered, (IMAGE_SIZE, IMAGE_SIZE))
            timings["featup"] = round(featup_ms, 2)
            upsampler = "featup_jbu"
        else:
            labels = upsample_nearest(patch_labels)
            upsampler = "nearest"
        t3 = time.perf_counter()

        timings["encode"] = round((t1 - t0) * 1000, 2)
        timings["cluster"] = round((t2 - t1) * 1000, 2)
        timings["assign"] = round((t3 - t2) * 1000 - featup_ms, 2)

        # E3: take over the IDs of the last probe the client applied.
        matched_to = None
        similarity = None
        if previous is not None:
            perm = match_groups(ordered, previous)
            similarity = match_similarity(ordered, previous, perm)
            labels, attention, ordered = remap(perm, labels, attention, ordered)
            timings["match"] = round((time.perf_counter() - t3) * 1000, 2)
            matched_to = wanted
            log.info("probe=%s model=%s matched_to=%s ids=%s", req.probe_id, encoder.model_id, wanted, perm.tolist())

        self.history.store(req.session_id, encoder.model_id, req.probe_id, ordered)
        if req.session_id != "warm-up":
            self._log_stages(encoder.model_id, req, live_groups(ordered), timings, matched_to, similarity)
        return build_result(encoder.model_id, labels, attention, upsampler, matched_to, timings)

    def _log_stages(self, model_id, req, groups, timings, matched_to, similarity) -> None:
        """One line per model and probe for the lab summary (tools/summarize_session.py). n counts this
        model's probes since startup, so n=1 is the first (cold) one."""
        self.served[model_id] += 1
        stages = " ".join(f"{name}={'-' if timings[name] is None else f'{timings[name]:.2f}'}" for name in timings)
        sim = "match_sim_mean=- match_sim_min=-" if similarity is None else "match_sim_mean=%.3f match_sim_min=%.3f" % similarity
        log.info("stages probe=%s model=%s n=%d groups_req=%s groups=%d %s matched_to=%s %s",
                 req.probe_id, model_id, self.served[model_id], req.groups, groups, stages, matched_to or "-", sim)
