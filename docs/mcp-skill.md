---
name: ace-flash-studio
description: Use ACE Flash Studio to generate music with ACE Music V1 Flash HOT-Step BF16, manage compatible Flash LM and DiT LoRAs, prepare datasets, and train Flash adapters. The studio also manages its own music library.
---

# ACE Flash Studio

ACE Flash Studio has one music-generation profile:

`hotstep-flash-bf16` — **ACE Music V1 Flash · HOT-Step · BF16**.

Use this profile for every music-generation request. Do not select or substitute YuE2, ACE-Step 1.5, MiniMax, audio.cpp, OpenRouter music models, another quantization, or another engine. The API and MCP surface reject alternate music-generation sources.

## Start here

1. Call `studio_status` to see whether the studio is running and whether a job already owns the GPU.
2. Call `music_recipe_list`. It should return only the supported Flash BF16 profile.
3. Call `music_recipe_get` with:
   ```json
   {"engine":"hotstep","model":"hotstep-flash-bf16"}
   ```
   Read the prompt guide, examples, duration range, fields, presets and adapter slots.
4. If the profile is not ready and the user wants to install it, call `music_recipe_install` with the same `engine` and `model`. Check `music_recipe_get` again until it reports ready. Use `music_recipe_install_cancel` only when the user asks to stop the download.

## Generate a song

Use the exact `music_source` returned by `music_recipe_get`. Do not construct a different source or pass model paths.

Example:

```json
{
  "music_source": {
    "kind": "native",
    "engine": "hotstep",
    "model": "hotstep-flash-bf16"
  },
  "style": "Dark melodic underground trap. Deep smoky male baritone with restrained raspy rap delivery, a hypnotic piano loop, deep clean 808 bass and spacious drums.",
  "lyrics": "[Verse 1]\nЗа стеклом мелькают фонари\nГород снова прячет до зари\n\n[Chorus]\nЯ ищу дорогу в темноте\nИ опять возвращаюсь к тебе",
  "duration_seconds": 30
}
```

Use these rules:

- Write the sound description in concise English: genre, vocal register and delivery, lead instruments, mood, energy and production.
- Write lyrics in the requested singing language. Use section tags such as `[Verse 1]` and `[Chorus]`, with one singable phrase per line.
- Set `instrumental_only: true` for an instrumental. Otherwise provide lyrics or let the model create the vocal content according to the profile's supported behaviour.
- Use `duration_seconds` within the profile's returned range (up to 600 seconds).
- Put generation controls in `parameters`, using only the field keys and values returned by `music_recipe_get`. Apply a returned preset first, then the user's requested changes. Do not invent YuE2 or ACE-Step settings.
- Add Flash LoRAs in `adapters` using the adapter IDs and LM/DiT slots reported by the Flash profile. Preserve the adapter's native type.
- Do not send ABC scores, score-generation fields, YuE2-specific options, or another engine's settings. This profile does not expose ABC score input.

Call `song_create`, then follow its `job_id` with `song_job_get` or `studio_wait`. Use `song_job_cancel` only when the user asks to stop the job. A completed job is not proof of success until the saved library song is present.

## Flash LoRAs

Flash LoRA types are separate:

- **LM LoRA** — for the Flash language-model component.
- **DiT LoRA** — for the Flash diffusion component.

Do not mix them, and do not install YuE2, ACE-Step, generic PEFT or another engine's adapters.

To find a compatible adapter on Hugging Face:

1. Call `lora_search_hf` with a query.
2. Call `lora_hf_files` with the returned repository ID.
3. Review the file metadata and choose the intended Flash LM or DiT adapter file.
4. Call `lora_install_hf` with the repository ID, selected file paths, and the revision returned by the file listing.

The family is fixed to `ace-music-v1-flash`; do not request another family. After installation, refresh `music_recipe_get` and use the adapter IDs and slots it reports.

## Train Flash LoRAs

The Flash training flow supports both LM and DiT targets.

For synthetic prompt-generated training, the MCP tool `hotstep_flash_training_start` is available. It requires explicit user approval and accepts `generate_from_prompts: true`; it is not an original-recording trainer. Select the exact profile `hotstep-flash-bf16`, choose `flash.settings.target` as `lm` or `dit`, and use the other settings supported by that tool's schema. Monitor progress with `training_status` or `studio_wait` until the run ends. Use `training_cancel` only when the user asks to stop.

Install the Flash training runtime with `hotstep_flash_training_install` when needed. This is the Flash trainer pack; it does not require the YuE2 base model or separator.

## Train from original audio recordings

Original-audio preparation is a separate workflow:

1. Confirm that the user wants to use their original recordings.
2. Ask before installing preparation assets. After approval, call `hotstep_flash_original_training_install`.
3. Check `training_status` for `flash_original_supported` and `flash_original_ready`.
4. Continue in the desktop **Flash Training** screen and choose the original-audio source.

This preparation is currently supported on Windows with a supported NVIDIA CUDA setup. It requires a training-only auxiliary YuE2-derived MERT audio-feature encoder, the Flash Token Head, the Flash stereo latent encoder for DiT preparation, and the HOT-Step CUDA preparation runtime. The MERT component extracts features for Flash tokenization; it is not the YuE2 music generator, not the music-generation model, and not the LoRA base. The original source is used as recorded: a mixed vocal-plus-beat file is not automatically converted into a clean, isolated vocal stem. Do not describe this workflow as guaranteed voice-only cloning. The MCP `hotstep_flash_training_start` tool currently handles synthetic prompt-generated training only; do not use it to claim an original-audio training run has started.

Datasets can be managed with `dataset_create`, `dataset_add_folder`, `dataset_add_library_songs`, `dataset_get`, `dataset_update`, `dataset_song_update` and `dataset_song_files`. Use these to organise recordings and their metadata. Do not invent a preparation or training capability that the current Flash screen does not expose.

## Library and jobs

Useful library tools include `library_songs_list`, `library_song_get`, `library_import_audio`, `library_song_rename`, `library_song_update`, `library_song_delete`, `playlist_list` and `playlist_create`. Look up song IDs instead of guessing them.

Long work is asynchronous. Prefer `studio_wait` over rapid polling. `studio_status` reports current work and GPU use. One heavy job uses the GPU at a time; do not start a song while Flash LoRA training is active.

## Core MCP tools

Generation and profile: `studio_status`, `studio_wait`, `music_recipe_list`, `music_recipe_profiles`, `music_recipe_get`, `music_recipe_install`, `music_recipe_install_cancel`, `song_create`, `song_job_get`, `song_jobs_list`, `song_job_cancel`.

LoRAs: `lora_search_hf`, `lora_hf_files`, `lora_install_hf`.

Training and datasets: `hotstep_flash_training_install`, `hotstep_flash_original_training_install`, `hotstep_flash_training_start`, `training_status`, `training_cancel`, `dataset_create`, `dataset_add_folder`, `dataset_add_library_songs`, `dataset_get`, `dataset_update`, `dataset_song_update`, `dataset_song_files`.

Library: `library_songs_list`, `library_song_get`, `library_import_audio`, `playlist_list`, `playlist_create`.

## Connection

When the desktop application is open, its local MCP endpoint is:

`http://127.0.0.1:8791/mcp`

The desktop shell is **ACE Flash Studio**. Release downloads and updates belong to the user's own repository, not the upstream YuE2 Studio release channel.
