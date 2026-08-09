import { Html } from '@react-three/drei';
import {
  Component,
  Suspense,
  lazy,
  useMemo,
  useState,
  type ComponentType,
  type ErrorInfo,
  type ReactNode,
} from 'react';

export type LazyPresentation = 'canvas' | 'overlay';

export interface RetryableLazyProps<Module, Props extends object> {
  label: string;
  load: () => Promise<Module>;
  pick: (module: Module) => ComponentType<Props>;
  presentation: LazyPresentation;
  componentProps: Props;
}

export function RetryableLazy<Module, Props extends object>({
  label,
  load,
  pick,
  presentation,
  componentProps,
}: RetryableLazyProps<Module, Props>) {
  const [attempt, setAttempt] = useState(0);
  const LazyComponent = useMemo(
    () => lazy(async () => ({ default: pick(await load()) })),
    [attempt, load, pick],
  );
  const retry = () => setAttempt((current) => current + 1);

  return (
    <ChunkErrorBoundary
      key={attempt}
      fallback={(error) => (
        presentation === 'canvas'
          ? <CanvasChunkFallback error={error} label={label} onRetry={retry} />
          : <OverlayChunkFallback error={error} label={label} onRetry={retry} />
      )}
    >
      <Suspense fallback={presentation === 'canvas'
        ? <CanvasChunkFallback label={label} />
        : <OverlayChunkFallback label={label} />}
      >
        <LazyComponent {...componentProps} />
      </Suspense>
    </ChunkErrorBoundary>
  );
}

interface ChunkErrorBoundaryProps {
  children: ReactNode;
  fallback(error: Error): ReactNode;
}

interface ChunkErrorBoundaryState {
  error: Error | null;
}

class ChunkErrorBoundary extends Component<ChunkErrorBoundaryProps, ChunkErrorBoundaryState> {
  state: ChunkErrorBoundaryState = { error: null };

  static getDerivedStateFromError(error: Error): ChunkErrorBoundaryState {
    return { error };
  }

  componentDidCatch(error: Error, info: ErrorInfo) {
    console.error('Lazy game surface failed to load.', error, info.componentStack);
  }

  render() {
    return this.state.error ? this.props.fallback(this.state.error) : this.props.children;
  }
}

export function OverlayChunkFallback({
  error,
  label,
  onRetry,
}: {
  error?: Error;
  label: string;
  onRetry?: () => void;
}) {
  return (
    <aside
      aria-live="polite"
      role={error ? 'alert' : 'status'}
      style={{
        background: 'rgba(7,17,25,.94)',
        border: `1px solid ${error ? '#ef9180' : '#39a9b4'}`,
        borderRadius: 8,
        color: '#eee4c7',
        left: '50%',
        maxWidth: 420,
        padding: '14px 18px',
        pointerEvents: 'auto',
        position: 'fixed',
        top: 20,
        transform: 'translateX(-50%)',
        width: 'calc(100vw - 32px)',
        zIndex: 40,
      }}
    >
      <strong>{error ? `${label} could not be opened` : `Opening ${label}…`}</strong>
      <p style={{ margin: '6px 0 0' }}>
        {error ? 'Your room is still connected. Retry this visual layer when ready.' : 'Your rider and room stay active while this visual layer arrives.'}
      </p>
      {error && onRetry && <button type="button" onClick={onRetry} style={{ marginTop: 10 }}>Retry</button>}
    </aside>
  );
}

export function CanvasChunkFallback({
  error,
  label,
  onRetry,
}: {
  error?: Error;
  label: string;
  onRetry?: () => void;
}) {
  const color = error ? '#ef625d' : '#39a9b4';
  return (
    <group
      name={`${label.toLowerCase().replaceAll(' ', '-')}-${error ? 'retry' : 'loading'}`}
      onClick={error ? onRetry : undefined}
      position={[0, 4, 0]}
    >
      <mesh rotation={[0, 0, Math.PI / 4]}>
        <octahedronGeometry args={[1.15, 0]} />
        <meshToonMaterial color={color} emissive={color} emissiveIntensity={0.9} />
      </mesh>
      <mesh rotation={[Math.PI / 2, 0, 0]}>
        <torusGeometry args={[2.2, 0.16, 6, 24]} />
        <meshBasicMaterial color="#eee4c7" transparent opacity={error ? 0.9 : 0.45} />
      </mesh>
      <Html center position={[0, 3, 0]} style={{ pointerEvents: error ? 'auto' : 'none' }}>
        <div style={{
          background: 'rgba(7,17,25,.92)',
          border: `1px solid ${color}`,
          color: '#eee4c7',
          fontFamily: 'ui-sans-serif, system-ui',
          minWidth: 180,
          padding: '8px 10px',
          textAlign: 'center',
          whiteSpace: 'nowrap',
        }}>
          <strong>{error ? `${label} unavailable` : `Opening ${label}…`}</strong>
          {error && onRetry && <button type="button" onClick={onRetry} style={{ display: 'block', margin: '7px auto 0' }}>Retry</button>}
        </div>
      </Html>
    </group>
  );
}
