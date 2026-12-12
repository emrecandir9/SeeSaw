"""Centroids of recent probes, per session and model, for temporal matching (E3)."""

from collections import OrderedDict

import numpy as np


class ProbeHistory:
    def __init__(self, max_per_key: int = 10, max_sessions: int = 128):
        if max_per_key < 1 or max_sessions < 1:
            raise ValueError("history limits must be positive")
        self.max_sessions = max_sessions
        self._sessions: OrderedDict[str, None] = OrderedDict()
        self.max_per_key = max_per_key
        self._entries: dict[tuple[str, str], OrderedDict[str, np.ndarray]] = {}

    def store(self, session_id: str, model_id: str, probe_id: str, centroids: np.ndarray) -> None:
        self._sessions[session_id] = None
        self._sessions.move_to_end(session_id)
        while len(self._sessions) > self.max_sessions:
            self.reset(next(iter(self._sessions)))
        entries = self._entries.setdefault((session_id, model_id), OrderedDict())
        entries[probe_id] = centroids
        entries.move_to_end(probe_id)
        while len(entries) > self.max_per_key:
            entries.popitem(last=False)

    def get(self, session_id: str, model_id: str, probe_id: str) -> np.ndarray | None:
        value = self._entries.get((session_id, model_id), {}).get(probe_id)
        if value is not None:
            self._sessions.move_to_end(session_id)
        return value

    def reset(self, session_id: str) -> None:
        self._sessions.pop(session_id, None)
        for key in [key for key in self._entries if key[0] == session_id]:
            del self._entries[key]
