export * from './galeRun';
export * from './rules';
export * from './stormCrown';
export * from './types';

import type { MatchState } from '../../../../shared/src';
import { GaleRunController } from './galeRun';
import { StormCrownController } from './stormCrown';
import type { ActivityPlayers, ActivityUpdate, OpenWorldActivityMode } from './types';

export class OpenWorldActivitiesController {
  readonly galeRun = new GaleRunController();
  readonly stormCrown = new StormCrownController();
  private active: OpenWorldActivityMode | null = null;

  supports(mode: string): mode is OpenWorldActivityMode {
    return mode === 'gale-run' || mode === 'storm-crown';
  }

  start(mode: OpenWorldActivityMode, players: ActivityPlayers, now: number): ActivityUpdate {
    this.active = mode;
    return mode === 'gale-run' ? this.galeRun.start(players, now) : this.stormCrown.start(players, now);
  }

  step(players: ActivityPlayers, now: number): ActivityUpdate | null {
    if (this.active === null) return null;
    return this.active === 'gale-run' ? this.galeRun.step(players, now) : this.stormCrown.step(players, now);
  }

  rematch(players: ActivityPlayers, now: number): ActivityUpdate | null {
    if (this.active === null) return null;
    return this.active === 'gale-run' ? this.galeRun.rematch(players, now) : this.stormCrown.rematch(players, now);
  }

  getMatch(): MatchState | null {
    if (this.active === null) return null;
    return this.active === 'gale-run' ? this.galeRun.getMatch() : this.stormCrown.getMatch();
  }

  removePlayer(playerId: string): void {
    this.galeRun.removePlayer(playerId);
    this.stormCrown.removePlayer(playerId);
  }

  leave(): void {
    this.active = null;
  }
}
