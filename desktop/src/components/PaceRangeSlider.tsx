import { useCallback, useEffect, useRef, useState, type KeyboardEvent, type PointerEvent } from 'react';
import {
  MAX_PACE_SEC,
  MIN_PACE_SEC,
  MIN_PACE_SPAN_SEC,
  PACE_STEP_SEC,
  estimateDurationText,
  formatPace,
  paceColorAtRatio,
  paceSpeedRatio,
  paceZoneLabel,
} from '../lib/pace';

interface PaceRangeSliderProps {
  paceMin: number;
  paceMax: number;
  distanceKm?: number;
  dark?: boolean;
  disabled?: boolean;
  onChange: (paceMin: number, paceMax: number) => void;
}

type ActiveThumb = 'slow' | 'fast' | null;

function snapPace(sec: number): number {
  const snapped = Math.round(sec / PACE_STEP_SEC) * PACE_STEP_SEC;
  return Math.max(MIN_PACE_SEC, Math.min(MAX_PACE_SEC, snapped));
}

/**
 * 动态配速区间滑块（3'00"–9'00"/km）。
 * 横轴左慢（9'00"·淡蓝）右快（3'00"·深蓝），与主色调保持一致。
 */
export function PaceRangeSlider({
  paceMin,
  paceMax,
  distanceKm,
  dark = false,
  disabled = false,
  onChange,
}: PaceRangeSliderProps) {
  const trackRef = useRef<HTMLDivElement>(null);
  const [dragging, setDragging] = useState<ActiveThumb>(null);
  const activeThumbRef = useRef<ActiveThumb>(null);
  const latestRef = useRef({ paceMin, paceMax, onChange });
  latestRef.current = { paceMin, paceMax, onChange };

  // 左滑块对应最慢配速（paceMax，数值大、速率低），右滑块对应最快配速（paceMin，数值小、速率高）。
  const leftRatio = paceSpeedRatio(paceMax);
  const rightRatio = paceSpeedRatio(paceMin);
  const midRatio = (leftRatio + rightRatio) / 2;

  const slowColor = paceColorAtRatio(leftRatio, dark);
  const midColor = paceColorAtRatio(midRatio, dark);
  const fastColor = paceColorAtRatio(rightRatio, dark);
  const zoneLabel = paceZoneLabel(paceMin, paceMax);
  const durationHint = distanceKm ? estimateDurationText(distanceKm, paceMin, paceMax) : null;

  const clientXToPace = useCallback((clientX: number): number => {
    const track = trackRef.current;
    if (!track) return latestRef.current.paceMin;
    const rect = track.getBoundingClientRect();
    if (rect.width <= 0) return latestRef.current.paceMin;
    const ratio = Math.max(0, Math.min(1, (clientX - rect.left) / rect.width));
    return snapPace(MAX_PACE_SEC - ratio * (MAX_PACE_SEC - MIN_PACE_SEC));
  }, []);

  const applyThumbValue = useCallback((thumb: 'slow' | 'fast', rawSec: number) => {
    const { paceMin: curMin, paceMax: curMax, onChange: emit } = latestRef.current;
    if (thumb === 'slow') {
      const nextMax = Math.max(curMin + MIN_PACE_SPAN_SEC, Math.min(MAX_PACE_SEC, rawSec));
      if (nextMax !== curMax) emit(curMin, nextMax);
    } else {
      const nextMin = Math.min(curMax - MIN_PACE_SPAN_SEC, Math.max(MIN_PACE_SEC, rawSec));
      if (nextMin !== curMin) emit(nextMin, curMax);
    }
  }, []);

  const startDrag = (thumb: 'slow' | 'fast', event: PointerEvent<HTMLElement>) => {
    if (disabled) return;
    event.preventDefault();
    event.stopPropagation();
    activeThumbRef.current = thumb;
    setDragging(thumb);
    trackRef.current?.setPointerCapture(event.pointerId);
    applyThumbValue(thumb, clientXToPace(event.clientX));
  };

  const handleTrackPointerDown = (event: PointerEvent<HTMLDivElement>) => {
    if (disabled) return;
    const targetPace = clientXToPace(event.clientX);
    const distToSlow = Math.abs(targetPace - paceMax);
    const distToFast = Math.abs(targetPace - paceMin);
    const thumb: 'slow' | 'fast' = distToSlow <= distToFast ? 'slow' : 'fast';
    startDrag(thumb, event);
  };

  const handleTrackPointerMove = (event: PointerEvent<HTMLDivElement>) => {
    const thumb = activeThumbRef.current;
    if (!thumb || disabled) return;
    applyThumbValue(thumb, clientXToPace(event.clientX));
  };

  const endDrag = (event: PointerEvent<HTMLDivElement>) => {
    if (!activeThumbRef.current) return;
    activeThumbRef.current = null;
    setDragging(null);
    if (trackRef.current?.hasPointerCapture(event.pointerId)) {
      trackRef.current.releasePointerCapture(event.pointerId);
    }
  };

  useEffect(() => {
    if (disabled && activeThumbRef.current) {
      activeThumbRef.current = null;
      setDragging(null);
    }
  }, [disabled]);

  const handleKeyDown = (thumb: 'slow' | 'fast') => (event: KeyboardEvent<HTMLButtonElement>) => {
    if (disabled) return;
    if (!['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'].includes(event.key)) return;
    event.preventDefault();
    const step = event.shiftKey ? 15 : PACE_STEP_SEC;
    // 向右/向上 = 更快（秒数减小）；向左/向下 = 更慢（秒数增大）
    const faster = event.key === 'ArrowRight' || event.key === 'ArrowUp';
    const delta = faster ? -step : step;
    const base = thumb === 'slow' ? paceMax : paceMin;
    applyThumbValue(thumb, snapPace(base + delta));
  };

  return (
    <div
      className={`pace-card${dragging ? ' is-dragging' : ''}${disabled ? ' is-disabled' : ''}`}
      style={{
        ['--pace-slow' as string]: slowColor,
        ['--pace-mid' as string]: midColor,
        ['--pace-fast' as string]: fastColor,
      }}
    >
      <div className="pace-header">
        <div className="pace-title-group">
          <span className="pace-label">动态配速</span>
          <span className="pace-zone-pill">{zoneLabel}</span>
        </div>
        <span className="pace-readout mono">
          {formatPace(paceMin)}–{formatPace(paceMax)}
          <small>/km</small>
        </span>
      </div>

      <div
        ref={trackRef}
        className="pace-track-wrap"
        onPointerDown={handleTrackPointerDown}
        onPointerMove={handleTrackPointerMove}
        onPointerUp={endDrag}
        onPointerCancel={endDrag}
      >
        <div className="pace-track-bg" />
        <div
          className="pace-track-active"
          style={{
            left: `${leftRatio * 100}%`,
            width: `${Math.max(0, (rightRatio - leftRatio) * 100)}%`,
            background: `linear-gradient(90deg, ${slowColor} 0%, ${midColor} 52%, ${fastColor} 100%)`,
          }}
        />
        <button
          type="button"
          role="slider"
          aria-label="最慢配速"
          aria-valuemin={MIN_PACE_SEC}
          aria-valuemax={MAX_PACE_SEC}
          aria-valuenow={paceMax}
          aria-valuetext={`${formatPace(paceMax)} 每公里`}
          disabled={disabled}
          className={`pace-thumb pace-thumb-slow${dragging === 'slow' ? ' is-active' : ''}`}
          style={{ left: `${leftRatio * 100}%` }}
          onPointerDown={(e) => startDrag('slow', e)}
          onKeyDown={handleKeyDown('slow')}
        >
          <span className="pace-thumb-dot" />
        </button>
        <button
          type="button"
          role="slider"
          aria-label="最快配速"
          aria-valuemin={MIN_PACE_SEC}
          aria-valuemax={MAX_PACE_SEC}
          aria-valuenow={paceMin}
          aria-valuetext={`${formatPace(paceMin)} 每公里`}
          disabled={disabled}
          className={`pace-thumb pace-thumb-fast${dragging === 'fast' ? ' is-active' : ''}`}
          style={{ left: `${rightRatio * 100}%` }}
          onPointerDown={(e) => startDrag('fast', e)}
          onKeyDown={handleKeyDown('fast')}
        >
          <span className="pace-thumb-dot" />
        </button>
      </div>

      <div className="pace-scale">
        <span>9&apos;00&quot; 慢</span>
        <span className="pace-meta">
          {durationHint ? `${durationHint} · 后程缓降防掉区` : '后程自然缓降 · 锁定有效区间'}
        </span>
        <span className="pace-scale-fast">3&apos;00&quot; 快</span>
      </div>
    </div>
  );
}
