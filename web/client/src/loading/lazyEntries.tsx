import type { GaleRunOverlayProps } from '../modes/gale-run/GaleRunOverlay';
import type { GaleRunSceneProps } from '../modes/gale-run/GaleRunScene';
import type { StormCrownOverlayProps } from '../modes/storm-crown/StormCrownOverlay';
import type { StormCrownSceneProps } from '../modes/storm-crown/StormCrownScene';
import type { WarboardOverlayProps } from '../modes/warboard/WarboardOverlay';
import type { WarboardSceneProps } from '../modes/warboard/WarboardScene';
import { RetryableLazy } from './LazyBoundary';
import type { OpenWorldPhysicsLayerProps } from './OpenWorldPhysicsLayer';

type OpenWorldModule = typeof import('./OpenWorldPhysicsLayer');
type GaleRunModule = typeof import('../modes/gale-run');
type StormCrownModule = typeof import('../modes/storm-crown');
type WarboardModule = typeof import('../modes/warboard');

const loadOpenWorldPhysics = retryableLoader(() => import('./OpenWorldPhysicsLayer'));
const loadGaleRun = retryableLoader(() => import('../modes/gale-run'));
const loadStormCrown = retryableLoader(() => import('../modes/storm-crown'));
const loadWarboard = retryableLoader(() => import('../modes/warboard'));

const pickOpenWorldPhysics = (module: OpenWorldModule) => module.OpenWorldPhysicsLayer;
const pickGaleRunScene = (module: GaleRunModule) => module.GaleRunScene;
const pickGaleRunOverlay = (module: GaleRunModule) => module.GaleRunOverlay;
const pickStormCrownScene = (module: StormCrownModule) => module.StormCrownScene;
const pickStormCrownOverlay = (module: StormCrownModule) => module.StormCrownOverlay;
const pickWarboardScene = (module: WarboardModule) => module.WarboardScene;
const pickWarboardOverlay = (module: WarboardModule) => module.WarboardOverlay;

export function LazyOpenWorldPhysicsLayer(props: OpenWorldPhysicsLayerProps) {
  return <RetryableLazy label="open-world physics" load={loadOpenWorldPhysics} pick={pickOpenWorldPhysics} presentation="canvas" componentProps={props} />;
}

export function LazyGaleRunScene(props: GaleRunSceneProps) {
  return <RetryableLazy label="Gale Run" load={loadGaleRun} pick={pickGaleRunScene} presentation="canvas" componentProps={props} />;
}

export function LazyGaleRunOverlay(props: GaleRunOverlayProps) {
  return <RetryableLazy label="Gale Run" load={loadGaleRun} pick={pickGaleRunOverlay} presentation="overlay" componentProps={props} />;
}

export function LazyStormCrownScene(props: StormCrownSceneProps) {
  return <RetryableLazy label="Storm Crown" load={loadStormCrown} pick={pickStormCrownScene} presentation="canvas" componentProps={props} />;
}

export function LazyStormCrownOverlay(props: StormCrownOverlayProps) {
  return <RetryableLazy label="Storm Crown" load={loadStormCrown} pick={pickStormCrownOverlay} presentation="overlay" componentProps={props} />;
}

export function LazyWarboardScene(props: WarboardSceneProps) {
  return <RetryableLazy label="Warboard" load={loadWarboard} pick={pickWarboardScene} presentation="canvas" componentProps={props} />;
}

export function LazyWarboardOverlay(props: WarboardOverlayProps) {
  return <RetryableLazy label="Warboard" load={loadWarboard} pick={pickWarboardOverlay} presentation="overlay" componentProps={props} />;
}

export const preloadOpenWorldPhysics = () => loadOpenWorldPhysics().then(() => undefined);
export const preloadGaleRun = () => loadGaleRun().then(() => undefined);
export const preloadStormCrown = () => loadStormCrown().then(() => undefined);
export const preloadWarboard = () => loadWarboard().then(() => undefined);

function retryableLoader<Module>(load: () => Promise<Module>): () => Promise<Module> {
  let pending: Promise<Module> | null = null;
  return () => {
    if (!pending) {
      pending = load().catch((error: unknown) => {
        pending = null;
        throw error;
      });
    }
    return pending;
  };
}
