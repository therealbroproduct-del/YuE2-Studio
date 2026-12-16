/**
 * The only music profile exposed by ACE Flash Studio.
 * ACE-Step and the other ACE Music Flash quantizations belong to separate workflows.
 */
export const FLASH_PROFILE_ID = 'hotstep-flash-bf16' as const;
export const FLASH_PROFILE_LABEL = 'ACE Music V1 Flash · HOT-Step · BF16';

export function isFlashProfile(profile: {
  id?: string;
  recipe?: { family?: string } | null;
} | null | undefined): boolean {
  return profile?.id === FLASH_PROFILE_ID && profile.recipe?.family === 'ace_music';
}
