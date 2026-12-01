import { useEffect, useRef } from 'react';
import { Dialog } from '../components/Dialog';
import type { Point } from '../lib/backend';

interface RouteDesignerDialogProps {
  open: boolean;
  plannerUrl: string | null;
  saving: boolean;
  onSave: (name: string, points: Point[]) => void;
  onClose: () => void;
}

export function RouteDesignerDialog({
  open,
  plannerUrl,
  saving,
  onSave,
  onClose,
}: RouteDesignerDialogProps) {
  const frameRef = useRef<HTMLIFrameElement>(null);
  const saveRef = useRef(onSave);
  saveRef.current = onSave;

  const postTheme = () => {
    if (!plannerUrl) return;
    frameRef.current?.contentWindow?.postMessage(
      {
        type: 'sjturm-map-theme',
        theme: document.documentElement.dataset.theme === 'dark' ? 'dark' : 'light',
      },
      new URL(plannerUrl).origin,
    );
  };

  useEffect(() => {
    if (!open || !plannerUrl) return;
    const expectedOrigin = new URL(plannerUrl).origin;
    const onMessage = (event: MessageEvent) => {
      if (event.source !== frameRef.current?.contentWindow || event.origin !== expectedOrigin) {
        return;
      }
      const data = event.data;
      if (!data || typeof data !== 'object') return;
      if (data.type === 'sjturm-map-ready') {
        postTheme();
        return;
      }
      if (data.type === 'sjturm-planner-save') {
        const name = typeof data.name === 'string' ? data.name : '';
        const rawPoints = Array.isArray(data.points) ? data.points : [];
        const points: Point[] = [];
        for (const item of rawPoints) {
          if (
            item &&
            typeof item === 'object' &&
            Number.isFinite(item.lon) &&
            Number.isFinite(item.lat) &&
            Math.abs(item.lon) <= 180 &&
            Math.abs(item.lat) <= 90
          ) {
            points.push({ lon: Number(item.lon), lat: Number(item.lat) });
          }
        }
        if (name.trim() && points.length >= 2) {
          saveRef.current(name, points);
        }
      }
    };
    window.addEventListener('message', onMessage);
    return () => window.removeEventListener('message', onMessage);
  }, [open, plannerUrl]);

  useEffect(() => {
    if (!open || !plannerUrl) return;
    const observer = new MutationObserver(postTheme);
    observer.observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] });
    return () => observer.disconnect();
  }, [open, plannerUrl]);

  return (
    <Dialog
      open={open}
      onClose={onClose}
      headline="设计跑步路线"
      icon="edit_location_alt"
      className="planner-dialog"
      actions={
        <md-text-button onClick={onClose} disabled={saving}>
          关闭
        </md-text-button>
      }
    >
      <div className="planner-dialog-body">
        {open && plannerUrl ? (
          <iframe
            ref={frameRef}
            onLoad={postTheme}
            className="planner-dialog-frame"
            src={plannerUrl}
            title="内置路线设计器"
            sandbox="allow-scripts allow-same-origin allow-downloads"
          />
        ) : null}
      </div>
    </Dialog>
  );
}
