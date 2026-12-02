"""All encoders the sidecar can load, by model ID, and the two the team chose."""

from typing import Callable

# Team decision, 2 Dec 2026, after the 30 Nov model B comparison: DINO v1 is model A (painted
# everywhere), DINOv2 is model B (inside the comparison lens).
MODEL_A = "dino_vits16"
MODEL_B = "dinov2_vits14"


def _dinov2(device: str, upsampler: str):
    from models.dinov2 import Dinov2Encoder

    encoder = Dinov2Encoder(device, upsampler)
    encoder.last_attention_module = encoder.model.blocks[-1].attn
    return encoder


def _clip(device: str, upsampler: str):
    from models.clip_vit import ClipEncoder

    return ClipEncoder(device, upsampler)


def _dino_v1(device: str, upsampler: str):
    from models.dino_v1 import DinoV1Encoder

    return DinoV1Encoder(device, upsampler)


def _vit_sup(device: str, upsampler: str):
    from models.vit_sup import VitSupEncoder

    return VitSupEncoder(device, upsampler)


ENCODERS: dict[str, Callable] = {
    "dinov2_vits14": _dinov2,
    "clip_vitb16": _clip,
    "dino_vits16": _dino_v1,
    "vit_s16_sup": _vit_sup,
}


def load_encoder(model_id: str, device: str, upsampler: str = "nearest"):
    if model_id not in ENCODERS:
        raise KeyError(f"unknown model '{model_id}', expected one of {', '.join(ENCODERS)}")
    return ENCODERS[model_id](device, upsampler)
