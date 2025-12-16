"""
IQR (Interquartile Range) anomaly detector — complementary to Z-Score detection.

IQR is more robust to outliers in the historical data itself than Z-Score,
making it better suited for early-stage organizations with volatile baselines.

Formula:
  Q1 = 25th percentile
  Q3 = 75th percentile
  IQR = Q3 - Q1
  Lower fence = Q1 - (multiplier × IQR)
  Upper fence = Q3 + (multiplier × IQR)

A value outside the fences is flagged as an anomaly.
Default multiplier is 1.5 (Tukey's definition). Use 3.0 for "far outliers" only.
"""

import json
import logging
from dataclasses import dataclass, field
from typing import Optional

import numpy as np
import redis

logger = logging.getLogger(__name__)


@dataclass
class IQRStats:
    """Stores a rolling window of samples for IQR computation."""

    samples: list[float] = field(default_factory=list)
    window_size: int = 30

    def add(self, value: float) -> None:
        self.samples.append(value)
        if len(self.samples) > self.window_size:
            self.samples.pop(0)

    @property
    def count(self) -> int:
        return len(self.samples)

    def iqr_score(self, value: float, multiplier: float = 1.5) -> Optional[float]:
        """
        Returns a normalized IQR score for the given value.
        Score > 1.0 means the value is outside the fence.
        """
        if self.count < 4:
            return None

        arr = np.array(self.samples)
        q1 = np.percentile(arr, 25)
        q3 = np.percentile(arr, 75)
        iqr = q3 - q1

        if iqr == 0:
            return None

        lower = q1 - multiplier * iqr
        upper = q3 + multiplier * iqr

        if value < lower:
            return (lower - value) / iqr  # Positive score = below lower fence
        elif value > upper:
            return (value - upper) / iqr  # Positive score = above upper fence

        return 0.0  # Within normal range

    def bounds(self, multiplier: float = 1.5) -> Optional[tuple[float, float]]:
        if self.count < 4:
            return None
        arr = np.array(self.samples)
        q1 = np.percentile(arr, 25)
        q3 = np.percentile(arr, 75)
        iqr = q3 - q1
        return q1 - multiplier * iqr, q3 + multiplier * iqr


class IQRDetector:
    """
    IQR-based anomaly detector. Runs alongside ZScoreDetector for higher confidence.
    When both detectors agree on an anomaly, severity is escalated.
    """

    REVENUE_EVENT_TYPES = frozenset([
        "invoice.paid",
        "charge.succeeded",
        "customer.subscription.renewed",
    ])

    def __init__(
        self,
        redis_client: redis.Redis,
        multiplier: float = 1.5,
        min_samples: int = 8,
        window_size: int = 30,
    ):
        self.redis = redis_client
        self.multiplier = multiplier
        self.min_samples = min_samples
        self.window_size = window_size

    def process_event(self, event: dict) -> Optional[dict]:
        if event.get("event_type") not in self.REVENUE_EVENT_TYPES:
            return None

        org_id = event.get("organization_id")
        stream_id = event.get("revenue_stream_id", 0)
        amount_cents = event.get("amount_cents", 0)

        if not org_id or amount_cents <= 0:
            return None

        stats = self._load_stats(org_id, stream_id)
        iqr_score = stats.iqr_score(amount_cents, self.multiplier)

        stats.add(float(amount_cents))
        self._save_stats(org_id, stream_id, stats)

        if stats.count < self.min_samples or iqr_score is None or iqr_score == 0.0:
            return None

        bounds = stats.bounds(self.multiplier)
        is_low = amount_cents < (bounds[0] if bounds else float("inf"))

        return {
            "organization_id": org_id,
            "revenue_stream_id": stream_id,
            "anomaly_type": "revenue_dip" if is_low else "unexpected_surge",
            "iqr_score": round(iqr_score, 4),
            "observed_value": amount_cents,
            "lower_fence": round(bounds[0], 2) if bounds else None,
            "upper_fence": round(bounds[1], 2) if bounds else None,
            "detector": "iqr-v1",
        }

    def _stats_key(self, org_id: int, stream_id: int) -> str:
        return f"rg:iqr:{org_id}:{stream_id}"

    def _load_stats(self, org_id: int, stream_id: int) -> IQRStats:
        raw = self.redis.get(self._stats_key(org_id, stream_id))
        if raw:
            data = json.loads(raw)
            stats = IQRStats(window_size=self.window_size)
            stats.samples = data.get("samples", [])
            return stats
        return IQRStats(window_size=self.window_size)

    def _save_stats(self, org_id: int, stream_id: int, stats: IQRStats) -> None:
        self.redis.setex(
            self._stats_key(org_id, stream_id),
            90 * 24 * 3600,
            json.dumps({"samples": stats.samples}),
        )
