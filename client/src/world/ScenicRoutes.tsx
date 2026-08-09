import { useLayoutEffect, useMemo, useRef } from 'react';
import {
  CylinderGeometry,
  InstancedMesh,
  MeshBasicMaterial,
  Object3D,
  PlaneGeometry,
  RingGeometry,
} from 'three';
import { BrushLine } from '../rendering/BrushLine';
import { InkEdges, ToonMaterial } from '../rendering/ToonMaterials';
import type { GraphicsQuality } from '../rendering/palette';
import { routeDetailPolicy, sampleRoutePoints, selectRoutePoints } from './routeGeometry';
import {
  FARWAKE_PERIMETER_POINTS,
  ROUTE_BEACONS,
  type RouteDefinition,
  type WorldPoint,
} from './worldData';

export interface RouteGuideProps {
  graphicsQuality: GraphicsQuality;
  reducedMotion: boolean;
  route: RouteDefinition;
}

export function RouteGuide({ graphicsQuality, reducedMotion, route }: RouteGuideProps) {
  const policy = routeDetailPolicy(graphicsQuality, reducedMotion);
  const markers = useMemo(
    () => selectRoutePoints(route.points, route.points.length > 24 ? policy.guideStride : Math.max(1, Math.floor(policy.guideStride / 3))),
    [policy.guideStride, route.points],
  );
  const markerGeometry = useMemo(() => new RingGeometry(1.4, 1.75, 3), []);
  const markerMaterial = useMemo(
    () => new MeshBasicMaterial({ color: route.color, opacity: 0.45, transparent: true }),
    [route.color],
  );
  const markerMesh = useRef<InstancedMesh>(null);
  const markerTransform = useMemo(() => new Object3D(), []);

  useLayoutEffect(() => {
    const mesh = markerMesh.current;
    if (!mesh) return;
    mesh.count = markers.length;
    markers.forEach((point, index) => {
      markerTransform.position.set(point[0], point[1] + 0.2, point[2]);
      markerTransform.rotation.set(-Math.PI / 2, 0, index * 0.5);
      markerTransform.updateMatrix();
      mesh.setMatrixAt(index, markerTransform.matrix);
    });
    mesh.instanceMatrix.needsUpdate = true;
    mesh.computeBoundingSphere();
  }, [markerTransform, markers]);

  return (
    <group name={route.id}>
      <BrushLine color={route.color} opacity={0.28} points={route.points} yOffset={0.15} />
      {policy.trailLayers > 1 && (
        <BrushLine color={route.color} opacity={0.1} points={route.points} yOffset={0.55} />
      )}
      <instancedMesh
        args={[markerGeometry, markerMaterial, route.points.length]}
        frustumCulled={false}
        name={`${route.id}-guide-markers`}
        ref={markerMesh}
      />
    </group>
  );
}

export function ScenicRouteGuidance({
  graphicsQuality,
  reducedMotion,
}: {
  graphicsQuality: GraphicsQuality;
  reducedMotion: boolean;
}) {
  const policy = routeDetailPolicy(graphicsQuality, reducedMotion);
  return (
    <group name="scenic-route-guidance">
      <RouteBanners count={policy.bannerCount} />
      {ROUTE_BEACONS.slice(0, policy.silhouetteCount).map((beacon) => (
        <group key={beacon.id} name={beacon.id} position={beacon.position}>
          <mesh position={[0, beacon.height * 0.5, 0]} scale={[2.2, beacon.height, 2.2]}>
            <coneGeometry args={[1, 1, 5]} />
            <ToonMaterial color="#172834" emissive={beacon.color} emissiveIntensity={0.16} />
            <InkEdges opacity={0.7} />
          </mesh>
          <mesh position={[0, beacon.height + 1.5, 0]} rotation={[Math.PI / 2, 0, 0]}>
            <torusGeometry args={[2.2, 0.28, 5, 16]} />
            <ToonMaterial color={beacon.color} emissive={beacon.color} emissiveIntensity={0.8} />
          </mesh>
        </group>
      ))}
    </group>
  );
}

function RouteBanners({ count }: { count: number }) {
  const placements = useMemo(
    () => bannerPlacements(sampleRoutePoints(FARWAKE_PERIMETER_POINTS.slice(0, -1), count)),
    [count],
  );
  const meshes = useMemo(() => ({
    poleGeometry: new CylinderGeometry(0.06, 0.1, 7.4, 5),
    poleMaterial: new MeshBasicMaterial({ color: '#101923' }),
    clothGeometry: new PlaneGeometry(3.8, 1.25),
    clothMaterial: new MeshBasicMaterial({ color: '#66d2d0', side: 2 }),
  }), []);
  const poleMesh = useRef<InstancedMesh>(null);
  const clothMesh = useRef<InstancedMesh>(null);
  const transform = useMemo(() => new Object3D(), []);

  useLayoutEffect(() => {
    const poles = poleMesh.current;
    const cloth = clothMesh.current;
    if (!poles || !cloth) return;

    poles.count = placements.length;
    cloth.count = placements.length;
    placements.forEach(({ position, yaw }, index) => {
      transform.position.set(position[0], position[1] + 3.7, position[2]);
      transform.rotation.set(0, 0, 0);
      transform.updateMatrix();
      poles.setMatrixAt(index, transform.matrix);

      transform.position.set(
        position[0] + Math.cos(yaw) * 1.9,
        position[1] + 6.1,
        position[2] + Math.sin(yaw) * 1.9,
      );
      transform.rotation.set(0, -yaw + Math.PI / 2, 0);
      transform.updateMatrix();
      cloth.setMatrixAt(index, transform.matrix);
    });
    poles.instanceMatrix.needsUpdate = true;
    cloth.instanceMatrix.needsUpdate = true;
    poles.computeBoundingSphere();
    cloth.computeBoundingSphere();
  }, [placements, transform]);

  return (
    <group name="farwake-banners">
      <instancedMesh
        args={[meshes.poleGeometry, meshes.poleMaterial, FARWAKE_PERIMETER_POINTS.length]}
        frustumCulled={false}
        name="farwake-banner-poles"
        ref={poleMesh}
      />
      <instancedMesh
        args={[meshes.clothGeometry, meshes.clothMaterial, FARWAKE_PERIMETER_POINTS.length]}
        frustumCulled={false}
        name="farwake-banner-cloths"
        ref={clothMesh}
      />
    </group>
  );
}

function bannerPlacements(points: readonly WorldPoint[]) {
  return points.map((position, index) => {
    const next = points[(index + 1) % points.length] ?? position;
    return {
      position,
      yaw: Math.atan2(next[2] - position[2], next[0] - position[0]),
    };
  });
}
