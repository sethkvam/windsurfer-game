import { useGameStore } from '../../core/gameState';

export function SettingsPanel() {
  const settings = useGameStore((state) => state.settings);
  const update = useGameStore((state) => state.updateSettings);
  return (
    <div className="title-panel settings-panel">
      <label>Master volume <output>{Math.round(settings.masterVolume * 100)}%</output><input type="range" min="0" max="1" step="0.05" value={settings.masterVolume} onChange={(event) => update({ masterVolume: Number(event.target.value) })} /></label>
      <label>Mouse sensitivity <output>{Math.round(settings.mouseSensitivity * 100)}%</output><input type="range" min="0.1" max="1" step="0.05" value={settings.mouseSensitivity} onChange={(event) => update({ mouseSensitivity: Number(event.target.value) })} /></label>
      <label>Graphics <select value={settings.graphics} onChange={(event) => update({ graphics: event.target.value as typeof settings.graphics })}><option value="low">Low</option><option value="medium">Medium</option><option value="high">High</option></select></label>
      <label className="toggle"><input type="checkbox" checked={settings.cameraShake} onChange={(event) => update({ cameraShake: event.target.checked })} /> Camera shake</label>
      <label className="toggle"><input type="checkbox" checked={settings.reducedMotion} onChange={(event) => update({ reducedMotion: event.target.checked })} /> Reduced motion</label>
    </div>
  );
}
