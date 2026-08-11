export const TUNING = {
  network: { snapshotHz: 20, inputHz: 30, interpolationDelayMs: 100 },
  world: { islandRadius: 360, sanctuaryRadius: 52, waterLevel: 0 },
  board: {
    maxSpeed: 44,
    boostSpeed: 58,
    acceleration: 19,
    turnRate: 1.9,
    jumpImpulse: 12,
    gravity: 24,
    drag: 0.62,
  },
  player: { footSpeed: 8, maxHealth: 100, respawnSeconds: 3 },
  combo: { timeoutSeconds: 3.5, boostCost: 35, maxFlow: 100 },
  camera: { baseFov: 55, speedFov: 76, nearDistance: 8.5, farDistance: 14.5 },
} as const;
