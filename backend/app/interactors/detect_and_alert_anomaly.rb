# frozen_string_literal: true

# DetectAndAlertAnomaly is an Interactor organizer that composes the full
# anomaly detection → scoring → alerting workflow.
#
# This refactor extracts the workflow that was previously scattered across
# RevenueAnomalyDetector, AnomalyScorer, and individual job callbacks into
# a single composable pipeline.  Each step is independently testable.
#
# Steps:
#   1. ValidateStreamActive     — skip inactive/archived streams early
#   2. DetectAnomalies          — run z-score detection over the period
#   3. ScoreAnomalies           — apply business risk scoring
#   4. PersistAnomalies         — write AnomalyDetection records
#   5. DispatchAlerts           — enqueue AlertDispatchJob for high-severity detections
#   6. RecordDetectionMetrics   — push counters to MetricsCollector
class DetectAndAlertAnomaly
  include Interactor::Organizer

  organize ValidateStreamActive,
           DetectAnomaliesStep,
           PersistAnomaliesStep,
           DispatchAlertsStep,
           RecordDetectionMetricsStep
end
