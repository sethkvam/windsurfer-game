import { useGameStore } from './core/gameState';

export function App() {
  const connection = useGameStore((state) => state.connection);

  return (
    <main className="shell">
      <section className="splash" aria-label="Windfall loading screen">
        <p className="eyebrow">A strange wind is rising</p>
        <h1>Windfall</h1>
        <p>Shared contracts online. The island is forming.</p>
        <span className="status">Client: ready · Server: {connection}</span>
      </section>
    </main>
  );
}
