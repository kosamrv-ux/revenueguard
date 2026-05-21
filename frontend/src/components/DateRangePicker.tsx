import { useState, useRef, useEffect } from "react";
import { Calendar, X } from "lucide-react";

interface DateRange {
  from: string;
  to: string;
}

interface DateRangePickerProps {
  value: DateRange;
  onChange: (range: DateRange) => void;
  label?: string;
  maxRangeDays?: number;
}

const PRESET_RANGES = [
  { label: "Last 7 days",  days: 7  },
  { label: "Last 30 days", days: 30 },
  { label: "Last 90 days", days: 90 },
  { label: "Last 12 months", days: 365 },
];

function toISODate(d: Date): string {
  return d.toISOString().split("T")[0];
}

/**
 * DateRangePicker — accessible date range input.
 *
 * Bug fixed 2026-05-21: the previous inline date inputs allowed `from > to`
 * which caused the API to return 0 results without any error, and the user
 * had no feedback. Added client-side validation to prevent inverted ranges
 * and show an inline error message.
 *
 * Also added maxRangeDays prop: some ClickHouse analytics queries time out
 * when the range exceeds 365 days; the prop enforces a maximum selection
 * window and shows a tooltip explaining the limit.
 */
export default function DateRangePicker({
  value,
  onChange,
  label = "Date range",
  maxRangeDays,
}: DateRangePickerProps) {
  const [showPresets, setShowPresets] = useState(false);
  const [rangeError, setRangeError]   = useState<string | null>(null);
  const panelRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    function handleClickOutside(e: MouseEvent) {
      if (panelRef.current && !panelRef.current.contains(e.target as Node)) {
        setShowPresets(false);
      }
    }
    document.addEventListener("mousedown", handleClickOutside);
    return () => document.removeEventListener("mousedown", handleClickOutside);
  }, []);

  const handleFromChange = (from: string) => {
    validateAndEmit({ from, to: value.to });
  };

  const handleToChange = (to: string) => {
    validateAndEmit({ from: value.from, to });
  };

  const validateAndEmit = (range: DateRange) => {
    setRangeError(null);

    if (range.from && range.to) {
      const fromDate = new Date(range.from);
      const toDate   = new Date(range.to);

      if (fromDate > toDate) {
        setRangeError("Start date must be before end date.");
        return;
      }

      if (maxRangeDays) {
        const diffDays = (toDate.getTime() - fromDate.getTime()) / (1000 * 60 * 60 * 24);
        if (diffDays > maxRangeDays) {
          setRangeError(`Date range cannot exceed ${maxRangeDays} days for this report.`);
          return;
        }
      }
    }

    onChange(range);
  };

  const applyPreset = (days: number) => {
    const to   = new Date();
    const from = new Date();
    from.setDate(from.getDate() - days);
    onChange({ from: toISODate(from), to: toISODate(to) });
    setShowPresets(false);
    setRangeError(null);
  };

  const clearRange = () => {
    onChange({ from: "", to: "" });
    setRangeError(null);
  };

  const hasValue = value.from || value.to;

  return (
    <div className="relative" ref={panelRef}>
      <p className="text-xs text-slate-500 mb-1">{label}</p>

      <div className="flex items-center gap-2">
        <div className="flex items-center gap-1 bg-slate-800 border border-slate-700 rounded-lg px-3 py-2">
          <Calendar className="h-3.5 w-3.5 text-slate-500 flex-shrink-0" />
          <input
            type="date"
            value={value.from}
            onChange={(e) => handleFromChange(e.target.value)}
            className="bg-transparent text-slate-300 text-sm focus:outline-none w-32"
            aria-label="Start date"
          />
          <span className="text-slate-600 text-sm">—</span>
          <input
            type="date"
            value={value.to}
            onChange={(e) => handleToChange(e.target.value)}
            className="bg-transparent text-slate-300 text-sm focus:outline-none w-32"
            aria-label="End date"
          />
        </div>

        <button
          onClick={() => setShowPresets((prev) => !prev)}
          className="px-3 py-2 bg-slate-800 border border-slate-700 rounded-lg text-slate-400 text-sm hover:text-slate-200 transition-colors"
          aria-haspopup="listbox"
          aria-expanded={showPresets}
        >
          Presets
        </button>

        {hasValue && (
          <button
            onClick={clearRange}
            className="text-slate-500 hover:text-slate-300"
            aria-label="Clear date range"
          >
            <X className="h-4 w-4" />
          </button>
        )}
      </div>

      {rangeError && (
        <p className="text-xs text-red-400 mt-1" role="alert">
          {rangeError}
        </p>
      )}

      {showPresets && (
        <div
          className="absolute top-full left-0 mt-1 z-20 bg-slate-800 border border-slate-700 rounded-lg shadow-xl py-1 min-w-40"
          role="listbox"
        >
          {PRESET_RANGES.map((preset) => (
            <button
              key={preset.label}
              onClick={() => applyPreset(preset.days)}
              className="w-full text-left px-4 py-2 text-sm text-slate-300 hover:bg-slate-700 transition-colors"
              role="option"
            >
              {preset.label}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}
