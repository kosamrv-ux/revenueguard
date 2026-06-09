import { formatDistanceToNow } from "date-fns";
import { AlertTriangle, CheckCircle, Eye } from "lucide-react";

export interface AnomalyItem {
  id: number;
  severity: "low" | "medium" | "high" | "critical";
  severity_score: number;
  description: string;
  detected_at: string;
  acknowledged_at: string | null;
  false_positive: boolean;
  revenue_stream: {
    id: number;
    name: string;
    type: string;
  } | null;
}

interface Props {
  anomaly: AnomalyItem;
  onAcknowledge?: (id: number) => void;
  onMarkFalsePositive?: (id: number) => void;
  onClick?: (id: number) => void;
}

const SEVERITY_STYLES: Record<AnomalyItem["severity"], string> = {
  critical: "bg-red-900/30 border-red-700 text-red-300",
  high:     "bg-orange-900/30 border-orange-700 text-orange-300",
  medium:   "bg-yellow-900/20 border-yellow-700 text-yellow-300",
  low:      "bg-slate-800 border-slate-700 text-slate-400",
};

const SEVERITY_DOT: Record<AnomalyItem["severity"], string> = {
  critical: "bg-red-500",
  high:     "bg-orange-500",
  medium:   "bg-yellow-500",
  low:      "bg-slate-500",
};

/**
 * AnomalyFeedItem — renders a single anomaly in the feed list.
 *
 * Bug fixed 2026-06-09: when `revenue_stream` was null (deleted stream),
 * the component crashed with "Cannot read properties of null (reading 'name')".
 * Added null guard for revenue_stream display.
 */
export default function AnomalyFeedItem({
  anomaly,
  onAcknowledge,
  onMarkFalsePositive,
  onClick,
}: Props) {
  const isAcknowledged  = anomaly.acknowledged_at !== null;
  const isFalsePositive = anomaly.false_positive;
  const timeAgo = formatDistanceToNow(new Date(anomaly.detected_at), { addSuffix: true });

  const containerClass = [
    "border rounded-lg p-4 transition-colors cursor-pointer",
    SEVERITY_STYLES[anomaly.severity],
    isAcknowledged || isFalsePositive ? "opacity-60" : "",
  ].join(" ");

  return (
    <div
      className={containerClass}
      onClick={() => onClick?.(anomaly.id)}
      role="button"
      tabIndex={0}
      onKeyDown={(e) => e.key === "Enter" && onClick?.(anomaly.id)}
      aria-label={`${anomaly.severity} anomaly: ${anomaly.description}`}
    >
      <div className="flex items-start justify-between gap-3">
        <div className="flex items-start gap-3 flex-1 min-w-0">
          {/* Severity indicator */}
          <div className="mt-1 flex-shrink-0 flex items-center gap-1">
            <span className={`inline-block h-2 w-2 rounded-full ${SEVERITY_DOT[anomaly.severity]}`} />
            <AlertTriangle className="h-4 w-4" />
          </div>

          {/* Content */}
          <div className="flex-1 min-w-0">
            <div className="flex items-center gap-2 flex-wrap mb-1">
              <span className="text-xs font-bold uppercase tracking-wide">
                {anomaly.severity}
              </span>
              <span className="text-xs opacity-60">
                score {anomaly.severity_score.toFixed(1)}
              </span>
              {/* Revenue stream — null-safe */}
              {anomaly.revenue_stream ? (
                <span className="text-xs bg-slate-700/60 px-1.5 py-0.5 rounded">
                  {anomaly.revenue_stream.name}
                </span>
              ) : (
                <span className="text-xs opacity-40 italic">stream deleted</span>
              )}
            </div>

            <p className="text-sm leading-relaxed truncate">{anomaly.description}</p>

            <div className="flex items-center gap-3 mt-2">
              <span className="text-xs opacity-50">{timeAgo}</span>

              {isAcknowledged && (
                <span className="flex items-center gap-1 text-xs text-green-400">
                  <CheckCircle className="h-3 w-3" />
                  Acknowledged
                </span>
              )}

              {isFalsePositive && (
                <span className="flex items-center gap-1 text-xs text-slate-400">
                  <Eye className="h-3 w-3" />
                  False positive
                </span>
              )}
            </div>
          </div>
        </div>

        {/* Actions */}
        {!isAcknowledged && !isFalsePositive && (
          <div
            className="flex gap-2 flex-shrink-0"
            onClick={(e) => e.stopPropagation()}
          >
            <button
              onClick={() => onAcknowledge?.(anomaly.id)}
              className="text-xs px-2 py-1 bg-slate-700 hover:bg-slate-600 rounded transition-colors"
              aria-label="Acknowledge anomaly"
            >
              Ack
            </button>
            <button
              onClick={() => onMarkFalsePositive?.(anomaly.id)}
              className="text-xs px-2 py-1 bg-slate-700 hover:bg-slate-600 rounded transition-colors"
              aria-label="Mark as false positive"
            >
              FP
            </button>
          </div>
        )}
      </div>
    </div>
  );
}
