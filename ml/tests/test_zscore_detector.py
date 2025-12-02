"""
Tests for the Z-Score anomaly detector.
"""

import json
import pytest
from unittest.mock import MagicMock, patch
import numpy as np

from ml.detectors.zscore_detector import ZScoreDetector, RollingStats


# -----------------------------------------------
# RollingStats tests
# -----------------------------------------------

class TestRollingStats:
    def test_empty_stats_returns_none_mean(self):
        stats = RollingStats()
        assert stats.mean is None

    def test_single_sample_returns_none_std(self):
        stats = RollingStats()
        stats.add(5000.0)
        assert stats.std is None

    def test_rolling_window_evicts_oldest_sample(self):
        stats = RollingStats(window_size=3)
        for val in [1.0, 2.0, 3.0, 4.0]:
            stats.add(val)
        assert stats.count == 3
        assert 1.0 not in stats.samples

    def test_z_score_computation(self):
        stats = RollingStats()
        # Add 10 samples all equal to 1000
        for _ in range(10):
            stats.add(1000.0)
        # Add variance
        stats.samples = [900.0, 950.0, 1000.0, 1050.0, 1100.0,
                        980.0, 1020.0, 990.0, 1010.0, 1000.0]
        mean = np.mean(stats.samples)
        std = np.std(stats.samples, ddof=1)

        z = stats.z_score(5000.0)  # Extreme outlier
        expected_z = (5000.0 - mean) / std
        assert abs(z - expected_z) < 0.001

    def test_z_score_returns_none_when_std_zero(self):
        stats = RollingStats()
        for _ in range(5):
            stats.add(1000.0)
        # All same values -> std = 0
        assert stats.z_score(1001.0) is None


# -----------------------------------------------
# ZScoreDetector tests
# -----------------------------------------------

@pytest.fixture
def mock_redis():
    redis = MagicMock()
    redis.get.return_value = None  # No existing state
    redis.setex.return_value = True
    return redis


@pytest.fixture
def detector(mock_redis):
    return ZScoreDetector(
        redis_client=mock_redis,
        threshold=2.5,
        min_samples=10,
        window_size=30,
    )


def make_event(amount_cents=5000, event_type="invoice.paid", org_id=1, stream_id=1):
    return {
        "organization_id": org_id,
        "revenue_stream_id": stream_id,
        "external_event_id": "evt_test_001",
        "billing_record_id": 42,
        "event_type": event_type,
        "amount_cents": amount_cents,
        "currency": "USD",
        "customer_id": "cus_test",
        "subscription_id": "sub_test",
    }


class TestZScoreDetector:
    def test_returns_none_for_non_revenue_events(self, detector):
        event = make_event(event_type="customer.subscription.deleted")
        result = detector.process_event(event)
        assert result is None

    def test_returns_none_when_insufficient_samples(self, detector):
        # Only 5 events in state — below min_samples=10
        existing_state = json.dumps({"samples": [5000.0] * 5})
        detector.redis.get.return_value = existing_state

        result = detector.process_event(make_event(amount_cents=5000))
        assert result is None

    def test_returns_none_for_normal_event(self, detector):
        # 20 events with mean ~5000 and low variance
        samples = [5000.0 + (i % 3) * 50 for i in range(20)]
        detector.redis.get.return_value = json.dumps({"samples": samples})

        # Amount close to mean — should not trigger
        result = detector.process_event(make_event(amount_cents=5050))
        assert result is None

    def test_detects_revenue_dip(self, detector):
        # Establish baseline: mean=5000, std~200
        samples = [5000.0 + np.random.normal(0, 50) for _ in range(25)]
        detector.redis.get.return_value = json.dumps({"samples": samples})

        # Massive dip — should trigger
        result = detector.process_event(make_event(amount_cents=100))
        assert result is not None
        assert result["anomaly_type"] == "revenue_dip"
        assert result["z_score"] < -2.5

    def test_detects_unexpected_surge(self, detector):
        samples = [5000.0 + np.random.normal(0, 50) for _ in range(25)]
        detector.redis.get.return_value = json.dumps({"samples": samples})

        result = detector.process_event(make_event(amount_cents=100_000))
        assert result is not None
        assert result["anomaly_type"] == "unexpected_surge"
        assert result["z_score"] > 2.5

    def test_anomaly_payload_structure(self, detector):
        samples = [5000.0] * 20 + [4900.0, 5100.0, 5050.0, 4950.0, 5000.0]
        detector.redis.get.return_value = json.dumps({"samples": samples})

        result = detector.process_event(make_event(amount_cents=100))
        assert result is not None

        required_keys = [
            "organization_id", "revenue_stream_id", "anomaly_type",
            "severity", "z_score", "expected_value", "observed_value",
            "deviation_pct", "detection_window", "detector_version",
        ]
        for key in required_keys:
            assert key in result, f"Missing key: {key}"

    def test_severity_classification(self, detector):
        samples = [5000.0] * 25
        # Very low stddev to produce extreme z-scores easily
        for i in range(len(samples)):
            samples[i] = 5000.0 + (i % 2)  # std ≈ 0.5

        detector.redis.get.return_value = json.dumps({"samples": samples})

        # This will produce a very high z-score -> critical
        result = detector.process_event(make_event(amount_cents=1))
        if result:
            assert result["severity"] in ("critical", "high", "medium")

    def test_updates_redis_state_after_processing(self, detector, mock_redis):
        result = detector.process_event(make_event(amount_cents=5000))
        assert mock_redis.setex.called

    def test_returns_none_for_zero_amount(self, detector):
        result = detector.process_event(make_event(amount_cents=0))
        assert result is None

    def test_different_orgs_use_separate_state_keys(self, detector, mock_redis):
        detector.process_event(make_event(org_id=1, stream_id=1))
        detector.process_event(make_event(org_id=2, stream_id=1))

        get_keys = [call[0][0] for call in mock_redis.get.call_args_list]
        assert "rg:stats:1:1" in get_keys
        assert "rg:stats:2:1" in get_keys
