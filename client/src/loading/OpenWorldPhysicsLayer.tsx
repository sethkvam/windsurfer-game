import { Physics, type PhysicsProps } from '@react-three/rapier';
import type { PropsWithChildren } from 'react';
import { WorldPhysics, type WorldPhysicsProps } from '../world/WorldPhysics';

export interface OpenWorldPhysicsLayerProps extends WorldPhysicsProps, PropsWithChildren {
  gravity?: PhysicsProps['gravity'];
  paused?: boolean;
  timeStep?: PhysicsProps['timeStep'];
}

/** The only open-world module that imports Rapier at runtime. */
export function OpenWorldPhysicsLayer({
  children,
  gravity = [0, -9.81, 0],
  paused = false,
  timeStep = 'vary',
  ...worldPhysicsProps
}: OpenWorldPhysicsLayerProps) {
  return (
    <Physics gravity={gravity} paused={paused} timeStep={timeStep}>
      <WorldPhysics {...worldPhysicsProps} />
      {children}
    </Physics>
  );
}
