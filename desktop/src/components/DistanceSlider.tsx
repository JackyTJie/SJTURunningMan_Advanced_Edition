import { Slider } from 'material/react';
import { MIN_DISTANCE_KM, MAX_DISTANCE_KM } from '../lib/distance';

interface DistanceSliderProps {
  value: string;
  onValueChange: (value: string) => void;
  disabled: boolean;
}

export function DistanceSlider({ value, onValueChange, disabled }: DistanceSliderProps) {
  const numeric = Number.isFinite(Number(value)) ? Number(value) : MIN_DISTANCE_KM;
  return (
    <div
      className={`distance-field${disabled ? ' is-disabled' : ''}`}
      onKeyDownCapture={(event) => {
        if (disabled || !['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'].includes(event.key)) return;
        event.preventDefault();
        event.stopPropagation();
        const direction = event.key === 'ArrowRight' || event.key === 'ArrowUp' ? 1 : -1;
        onValueChange(
          String(
            Number(
              Math.max(
                MIN_DISTANCE_KM,
                Math.min(MAX_DISTANCE_KM, numeric + direction * (event.shiftKey ? 0.1 : 0.01)),
              ).toFixed(2),
            ),
          ),
        );
      }}
    >
      <div className="distance-box">
        <span className="distance-floating-label">单次距离</span>
        <div className="distance-box-row">
          <Slider
            aria-label="单次距离"
            aria-valuetext={`${numeric.toFixed(2)} 公里`}
            min={MIN_DISTANCE_KM}
            max={MAX_DISTANCE_KM}
            step={0}
            size="XS"
            showValue={false}
            value={numeric}
            onInput={(event) => onValueChange(String(event.detail.value))}
            disabled={disabled}
          />
          <span className="distance-value mono">{numeric.toFixed(2)} km</span>
        </div>
      </div>
      <span className="distance-support">1.20–5.00 km · 连续调节</span>
    </div>
  );
}
