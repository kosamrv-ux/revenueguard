"""
Z-Score anomaly detector for billing event streams.

For each (org_id, revenue_stream_id) pair, maintains a rolling window of
historical amounts and computes z-scores for incoming events. When |z| exceeds
the configured threshold, an anomaly alert is published to Kafka.
"""

import json
import logging
import os
from dataclasses import dataclass, field
from typing import Optional
import numpy as np
import redis

logger = logging.getLogger(__name__)


@dataclass
class RollingStats:
    """Rolling statistics for a single (org, stream) billing series."""

    samples: list[float] = field(default_factory=list)
    window_size: int = 30  # Number of events to keep in rolling window

    def add(self, value: float) -> None:
        self.samples.append(value)
        if len(self.samples) > self.window_size:
            self.samples.pop(0)

    @property
    def mean(self) -> Optional[float]:
        return float(np.mean(self.samples)) if self.samples else None

    @property
    def std(self) -> Optional[float]:
        if len(self.samples) < 2:
            return None
        return float(np.std(self.samples, ddof=1))

    @property
    def count(self) -> int:
        return len(self.samples)

    def z_score(self, value: float) -> Optional[float]:
        if self.std is None or self.std == 0.0:
            return None
        return (value - self.mean) / self.std


class ZScoreDetector:
    """
    Stateful z-score anomaly detector backed by Redis for state persistence.

    State is stored in Redis as JSON-serialized rolling statistics per
    (org_id, revenue_stream_id) key. This allows the Lambda function to be
    stateless while maintaining per-stream historical context.
    """

    REVENUE_EVENT_TYPES = frozenset([
        "invoice.paid",
        "charge.succeeded",
        "customer.subscription.renewed",
    ])

    def __init__(
        self,
        redis_client: redis.Redis,
        threshold: float = 2.5,
        min_samples: int = 10,
        window_size: int = 30,
    ):
        self.redis = redis_client
        self.threshold = threshold
        self.min_samples = min_samples
        self.window_size = window_size

    def process_event(self, event: dict) -> Optional[dict]:
        """
        Process a single billing event and return an anomaly payload if detected,
        or None if the event is within normal range.

        Args:
            event: Deserialized billing event from Kafka

        Returns:
            Anomaly payload dict if anomaly detected, else None
        """
        event_type = event.get("event_type", "")

        # Only analyze revenue events
        if event_type not in self.REVENUE_EVENT_TYPES:
            return None

        org_id = event.get("organization_id")
        stream_id = event.get("revenue_stream_id", 0)
        amount_cents = event.get("amount_cents", 0)

        if not org_id or amount_cents <= 0:
            return None

        stats = self._load_stats(org_id, stream_id)
        z_score = stats.z_score(amount_cents)

        # Always update rolling stats with this event
        stats.add(float(amount_cents))
        self._save_stats(org_id, stream_id, stats)

        # Not enough data for reliable detection
        if stats.count < self.min_samples:
            logger.debug(
                f"Insufficient samples for org={org_id} stream={stream_id}: {stats.count}/{self.min_samples}"
            )
            return None

        if z_score is None or abs(z_score) < self.threshold:
            return None

        # Anomaly detected
        anomaly_type = self._classify_anomaly(z_score, event_type)
        severity = self._determine_severity(abs(z_score))

        logger.info(
            f"Anomaly detected: org={org_id} stream={stream_id} "
            f"type={anomaly_type} severity={severity} z={z_score:.3f} "
            f"amount={amount_cents} expected_mean={stats.mean:.0f}"
        )

        return {
            "organization_id": org_id,
            "revenue_stream_id": stream_id,
            "anomaly_type": anomaly_type,
            "severity": severity,
            "z_score": round(z_score, 4),
            "expected_value": round(stats.mean, 2),
            "observed_value": amount_cents,
            "deviation_pct": round((amount_cents - stats.mean) / stats.mean * 100, 2),
            "detection_window": f"{self.window_size}",
            "detector_version": "zscore-v1",
            "sample_count": stats.count,
            "billing_record_id": event.get("billing_record_id"),
            "external_event_id": event.get("external_event_id"),
        }

    def _classify_anomaly(self, z_score: float, event_type: str) -> str:
        if z_score < 0:
            return "revenue_dip"
        elif z_score > 0:
            return "unexpected_surge"
        return "billing_failure"

    def _determine_severity(self, abs_z: float) -> str:
        if abs_z >= 4.0:
            return "critical"
        elif abs_z >= 3.0:
            return "high"
        elif abs_z >= 2.5:
            return "medium"
        return "low"

    def _stats_key(self, org_id: int, stream_id: int) -> str:
        return f"rg:stats:{org_id}:{stream_id}"

    def _load_stats(self, org_id: int, stream_id: int) -> RollingStats:
        key = self._stats_key(org_id, stream_id)
        raw = self.redis.get(key)
        if raw:
            data = json.loads(raw)
            stats = RollingStats(window_size=self.window_size)
            stats.samples = data.get("samples", [])
            return stats
        return RollingStats(window_size=self.window_size)

    def _save_stats(self, org_id: int, stream_id: int, stats: RollingStats) -> None:
        key = self._stats_key(org_id, stream_id)
        # TTL: 90 days — if no events for 90 days, stats are stale
        self.redis.setex(
            key,
            90 * 24 * 3600,
            json.dumps({"samples": stats.samples})
        )
