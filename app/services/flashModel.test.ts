import { describe, expect, it } from 'vitest';
import { FLASH_PROFILE_ID, isFlashProfile } from './flashModel';

describe('ACE Flash Studio profile selection', () => {
  it('accepts only the ACE Music V1 Flash HOT-Step BF16 profile', () => {
    expect(FLASH_PROFILE_ID).toBe('hotstep-flash-bf16');
    expect(isFlashProfile({ id: 'hotstep-flash-bf16', recipe: { family: 'ace_music' } })).toBe(true);
    expect(isFlashProfile({ id: 'hotstep-flash-q8_0', recipe: { family: 'ace_music' } })).toBe(false);
    expect(isFlashProfile({ id: 'hotstep-flash-q4_k_m', recipe: { family: 'ace_music' } })).toBe(false);
    expect(isFlashProfile({ id: 'hotstep-flash-bf16', recipe: { family: 'heartmula' } })).toBe(false);
  });
});
