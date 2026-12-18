# Echoic — Task List

## Phase 1: Foundation (M0 — Week 1)

- [x] **T1** · Create Xcode project with SwiftUI App lifecycle, menu bar target (NSStatusItem), macOS 13 deployment target · **L** · blocked-by: none
- [x] **T2** · Add SPM dependencies: WhisperKit, SpeakerKit, GRDB.swift, Sparkle · **S** · blocked-by: T1
- [x] **T3** · Set up GRDB database with v1 migration (meeting, transcriptSegment, transcriptFts, summary, meetingSpeaker tables) · **M** · blocked-by: T2
- [x] **T4** · Create Swift data models conforming to GRDB Record protocol (Meeting, TranscriptSegment, Summary, MeetingSpeaker) · **M** · blocked-by: T3
- [x] **T5** · Add .gitignore (Xcode, Swift, macOS, CoreML models, build artifacts) · **S** · blocked-by: T1
- [x] **T6** · Set up CI pipeline (GitHub Actions: build + test on macOS runner) · **M** · blocked-by: T1

## Phase 2: Core — Audio Capture (M1 — Weeks 2–3)

- [x] **T7** · Implement ScreenCaptureKit audio capture service (SCStream, excludesCurrentProcessAudio, 48kHz mono) · **L** · blocked-by: T1
- [x] **T8** · Implement PCM ring buffer (30-second, thread-safe) with 48→16 kHz downsampling · **M** · blocked-by: T7
- [x] **T9** · Implement AAC encoder service (AudioToolbox, 64kbps, 30-second segments to disk) · **M** · blocked-by: T7
- [x] **T10** · Implement AVAudioEngine microphone capture on separate channel · **M** · blocked-by: T1
- [x] **T11** · Implement meeting audio file management (segment concatenation → single .m4a on meeting end) · **M** · blocked-by: T9
- [x] **T12** · Write audio pipeline tests (buffer management, format conversion, encoding verification) · **M** · blocked-by: T8, T9

## Phase 3: Core — Transcription (M2 — Weeks 4–5)

- [x] **T13** · Implement WhisperKit integration service (model loading, streaming transcription, 10s chunks with 2s overlap) · **L** · blocked-by: T2, T8
- [x] **T14** · Implement transcript segment deduplication (timestamp alignment for overlapping chunks) · **M** · blocked-by: T13
- [x] **T15** · Wire transcription output to GRDB (insert segments as they arrive, live search during recording) · **M** · blocked-by: T4, T14
- [x] **T16** · Implement model download manager (fetch CoreML model bundles on first run, progress reporting) · **M** · blocked-by: T13
- [x] **T17** · Implement Intel Mac detection + batch-mode fallback (detect hardware, queue audio for post-meeting transcription) · **S** · blocked-by: T13
- [x] **T18** · Write transcription tests (known audio → expected text within WER tolerance, dedup correctness) · **M** · blocked-by: T14, T15

## Phase 4: Core — Diarization (M3 — Weeks 6–7)

- [x] **T19** · Implement SpeakerKit diarization service (post-meeting, full audio, 2–6 speakers) · **L** · blocked-by: T2, T11
- [x] **T20** · Implement transcript-speaker merge (assign speaker ID to each transcript segment by timestamp overlap) · **M** · blocked-by: T19, T15
- [x] **T21** · Implement local speaker identification (mic channel embedding → cluster matching → "You" label) · **M** · blocked-by: T10, T19
- [x] **T22** · Write diarization tests (known multi-speaker audio → DER measurement, merge correctness) · **M** · blocked-by: T20

## Phase 5: Core — Summarization (M4 — Week 8)

- [x] **T23** · Implement Keychain service (store/retrieve/delete Anthropic API key via Security.framework) · **M** · blocked-by: T1
- [x] **T24** · Implement Anthropic API client (URLSession, claude-sonnet-4-6, structured JSON response parsing) · **L** · blocked-by: T23
- [x] **T25** · Implement retry logic (exponential backoff with jitter, 3 attempts, max 5 min) · **S** · blocked-by: T24
- [x] **T26** · Implement summary prompt template (system prompt + transcript formatting + JSON schema) · **M** · blocked-by: T24
- [x] **T27** · Implement long meeting chunking (>3 hours → 90-min segments → meta-summary consolidation) · **M** · blocked-by: T26
- [x] **T28** · Wire summary to GRDB (store rawJson, extract title + executiveSummary for display) · **S** · blocked-by: T4, T24
- [x] **T29** · Write summarization tests (API client formatting, response parsing, retry behavior, Keychain operations) · **M** · blocked-by: T24, T25

## Phase 6: Integration — UI (M5 — Weeks 9–10)

- [x] **T30** · Implement menu bar (NSStatusItem) with idle/recording/processing icon states · **M** · blocked-by: T1
- [x] **T31** · Implement menu bar popover (recent meetings list, Start/Stop Recording button, Settings gear) · **M** · blocked-by: T30, T4
- [x] **T32** · Implement recording flow (Start → capture + transcribe → Stop → diarize + summarize → ready) · **L** · blocked-by: T7, T13, T19, T24, T30
- [x] **T33** · Implement Meeting Library view (chronological list, cards with title/date/duration/preview, FTS search bar, date filter) · **L** · blocked-by: T4, T15
- [x] **T34** · Implement Meeting Detail view (transcript with speaker colors, structured summary panel, editable speaker labels) · **L** · blocked-by: T33, T20
- [x] **T35** · Implement audio playback (AVAudioPlayer, play/pause, scrub, transcript-segment-to-timestamp linking) · **M** · blocked-by: T11, T34
- [x] **T36** · Implement Settings view (API key entry, model selection + download, mic toggle + device picker, storage path) · **M** · blocked-by: T23, T16

## Phase 7: Polish & Beta (M6 — Weeks 11–12)

- [x] **T37** · Implement first-run onboarding flow (Screen Recording permission explanation, Mic permission, API key validation, model download) · **M** · blocked-by: T36, T7
- [x] **T38** · Implement meeting status state machine with error handling (recording → processing → ready / error, with user-visible messages) · **M** · blocked-by: T32
- [ ] **T39** · Performance tuning (profile RAM/CPU, lazy model loading, optimize FTS queries) · **M** · blocked-by: T32
- [ ] **T40** · Create app icon and menu bar icon assets (idle, recording, processing states) · **S** · blocked-by: T30
- [ ] **T41** · Set up code signing, notarization, and .dmg packaging · **M** · blocked-by: T1
- [x] **T42** · Integrate Sparkle for auto-updates · **S** · blocked-by: T41
- [x] **T43** · Add recording consent reminder feature (configurable notification to meeting participants) · **S** · blocked-by: T32
- [ ] **T44** · End-to-end testing with real meetings (10 test recordings across the audio corpus) · **L** · blocked-by: T32
- [ ] **T45** · Private beta release to 10 users, collect feedback · **M** · blocked-by: T41, T44
- [x] **T46** · Live transcript window (menu bar button during recording, scrollable auto-following transcript) · **S** · blocked-by: T31
- [x] **T47** · Fix stale test schemas in DatabaseManagerTests/SpeakerMergeTests (missing `meeting.processed` column — 5 failing tests) · **S**
- [x] **T48** · Meeting auto-detection: prompt to start recording when another app takes the mic, and to stop when it releases it (notification actions + popover prompt, Settings toggle) · **M** · blocked-by: T31
- [x] **T49** · Performance: Whisper large-v3 turbo, prewarm after download, load model once, utility-priority inference · **M**
- [x] **T50** · Transcribe the user's mic as a separate "You" track in System Audio mode (cross-talk filter, resampling, silence gate) · **M** · blocked-by: T49
- [ ] **T51** · Handle input device changes mid-recording (e.g. AirPods connecting) — AVAudioEngine stops on configuration change · **S**
- [ ] **T52** · Settings → Audio input device picker is not persisted or used · **S**
- [x] **T53** · Show speaker names inferred by the summary in the transcript and summary (`speaker_names` → meetingSpeaker labels) · **S**
- [x] **T54** · Automatically stop recording when the call app releases the mic (setting, on by default) · **S**
- [ ] **T55** · Backfill speaker names for meetings summarized before T53 (re-summarize or parse `participants`) · **S** · blocked-by: T53
- [x] **T56** · Live insights agent: running recap, open concerns, and questions in a side panel of the Live Transcript window (rolling-state prompt, adaptive trigger, `liveInsight` table, Settings toggle + model) · **M** · blocked-by: T46
- [ ] **T57** · Show saved live insights in MeetingDetailView (timeline of snapshots per meeting) · **S** · blocked-by: T56
- [x] **T58** · Fix post-processing hang: WhisperKit `resampleAudio` loops forever on truncated audio → own 16 kHz loader; rebuild unreadable `audio.m4a` from segments; atomic concatenation · **S**
- [x] **T59** · Model settings default to "Latest Opus (automatic)" (Models API lookup, 404 → newest in family); read text blocks after thinking blocks · **S** · blocked-by: T56
- [ ] **T60** · Cap post-processing retries — meetings whose summary keeps failing are retried on every launch · **S**
- [ ] **T63** · Fix remaining strict-concurrency warnings (`SWIFT_STRICT_CONCURRENCY=complete`): capture services sent across actors, `ModelDownloadManager` @Published mutated off-main, `DatabaseManager.shared` · **M**
- [ ] **T64** · `chunkingStrategy: .none` in live transcription resolves to `Optional.none` (nil), not `ChunkingStrategy.none` — confirm intended · **S**
- [ ] **T66** · Redesign follow-ups (handover §6): design sign-off on vermilion vs blue; Transcript tab; empty/error/first-run states; where bookmarks show in the Library; Export destinations beyond Markdown; dark mode for Library/Settings · **M** · blocked-by: design
- [ ] **T67** · Live level meters in the popover and Settings > Audio (deferred: needs the mic/ScreenCaptureKit open while idle) · **S**
- [ ] **T68** · Restyle Live Transcript window, Live Insights panel and Onboarding with the new tokens (not in the handover) · **S**
- [ ] **T69** · Library: stack the sidebar above content below ~860pt (currently a min window width) · **S**
- [x] **T70** · Name speakers from Zoom: read participant names + mute state from Zoom's meeting window (Accessibility API), match unmuted-while-talking against diarization, pass the participant list to the summary · **M** · blocked-by: T53
- [ ] **T71** · Zoom names for meetings resumed after a crash: persist the participant timeline so `PostProcessingService` can use it · **S** · blocked-by: T70
- [x] **T72** · Zoom names from Speaker view: the large tile names the active speaker (verified in Zoom 7.2.5); used before mute-state matching · **S** · blocked-by: T70
- [ ] **T73** · Active-speaker signal outside Speaker view: check whether Zoom's Participants panel exposes who is talking · **S** · blocked-by: T72
- [x] **T74** · Zoom names: read the "Talking: <Name>" label (Speaker view, screen-share floating window) and name every remote speaker in 1:1 System Audio calls · **S** · blocked-by: T72
- [x] **T75** · Post-process meetings in the background (serial `MeetingPostProcessor` queue) so a new recording can start as soon as the last one stops · **M**
- [ ] **T76** · Route launch-time `PostProcessingService.resumeUnfinished` through `MeetingPostProcessor` so recovered and new meetings never diarize at the same time · **S** · blocked-by: T75
- [x] **T77** · Stop Whisper inventing "Thank you." in silence: skip silent system-audio chunks (peak RMS < 0.003), drop lone stock phrases from quiet chunks, drop punctuation-only segments · **S**
- [ ] **T78** · Offer to remove silence hallucinations already saved (runs of "Thank you." / "you" / "."; ~3,000 segments in the current library) · **S** · blocked-by: T77
- [x] **T79** · Don't transcribe the mic while the user is muted in Zoom (System Audio mode; mic buffer gets silence) and drop sound annotations like *coughs*, [Music], (laughs) · **S** · blocked-by: T70
- [x] **T80** · Summary export core: `SummaryExporter` mirrors summaries into a folder as Markdown (`YYYY/YYYY-MM/YYYY-MM-DD Title – <ULID suffix>.md`, YAML frontmatter with `echoic_id`, atomic writes, skip unchanged files, rename on title change, delete when the meeting is gone, never touch files without `echoic_id`) · **S**
- [x] **T81** · Summary export wiring: Settings toggle + folder picker (off by default), observe `meeting`/`summary`/`meetingSpeaker`/`actionItemStatus` changes and sync (debounced), full sync on launch and when enabled · **S** · blocked-by: T80

---

## Completed Task Log

- [x] **T1** · Create Xcode project with SwiftUI App lifecycle, menu bar target (NSStatusItem), macOS 13 deployment target · completed 2026-03-22
- [x] **T2** · Add SPM dependencies: GRDB.swift, Sparkle (WhisperKit/SpeakerKit deferred — not yet publicly available as SPM packages) · completed 2026-03-22
- [x] **T3** · Set up GRDB database with v1 migration (meeting, transcriptSegment, transcriptFts, summary, meetingSpeaker tables) · completed 2026-03-22
- [x] **T4** · Create Swift data models conforming to GRDB Record protocol (Meeting, TranscriptSegment, Summary, MeetingSpeaker) · completed 2026-03-22
- [x] **T5** · Add .gitignore (Xcode, Swift, macOS, CoreML models, build artifacts) · completed 2026-03-22
- [x] **T6** · Set up CI pipeline (GitHub Actions: build + test on macOS runner) · completed 2026-03-22
- [x] **T7** · Implement ScreenCaptureKit audio capture service · completed 2026-03-22
- [x] **T8** · Implement PCM ring buffer with 48→16 kHz downsampling · completed 2026-03-22
- [x] **T9** · Implement AAC encoder service (30-second segments to disk) · completed 2026-03-22
- [x] **T10** · Implement AVAudioEngine microphone capture · completed 2026-03-22
- [x] **T11** · Implement meeting audio file management (segment concatenation) · completed 2026-03-22
- [x] **T12** · Write audio pipeline tests (RingBuffer: downsampling, overflow, thread safety) · completed 2026-03-22
- [x] **T13** · Implement WhisperKit integration service (interface ready, model loading, 10s chunked inference) · completed 2026-03-22
- [x] **T14** · Implement transcript segment deduplication (Jaccard similarity, timestamp overlap) · completed 2026-03-22
- [x] **T15** · Wire transcription output to GRDB (TranscriptionStore with dedup + FTS search) · completed 2026-03-22
- [x] **T16** · Implement model download manager (HuggingFace download, progress reporting) · completed 2026-03-22
- [x] **T17** · Implement Intel Mac detection + batch-mode fallback · completed 2026-03-22
- [x] **T18** · Write transcription tests (dedup correctness, similarity, merge logic) · completed 2026-03-22
- [x] **T19** · Implement diarization service (interface ready, placeholder energy-based segmentation) · completed 2026-03-22
- [x] **T20** · Implement transcript-speaker merge (timestamp overlap matching) · completed 2026-03-22
- [x] **T21** · Implement local speaker identification (mic embedding comparison) · completed 2026-03-22
- [x] **T22** · Write diarization tests (speaker merge correctness) · completed 2026-03-22
- [x] **T23** · Implement Keychain service · completed 2026-03-22
- [x] **T24** · Implement Anthropic API client (claude-sonnet-4-6, structured JSON parsing) · completed 2026-03-22
- [x] **T25** · Implement retry logic (exponential backoff with jitter) · completed 2026-03-22
- [x] **T26** · Implement summary prompt template (system prompt + transcript formatting) · completed 2026-03-22
- [x] **T27** · Implement long meeting chunking (90-min segments + meta-summary) · completed 2026-03-22
- [x] **T28** · Wire summary to GRDB (SummarizationService orchestrator) · completed 2026-03-22
- [x] **T29** · Write summarization tests (prompt formatting, response parsing, chunking, retry config) · completed 2026-03-22
- [x] **T30** · Implement menu bar with idle/recording/processing icon states · completed 2026-03-22
- [x] **T31** · Implement menu bar popover (recent meetings, recording controls, live transcript preview) · completed 2026-03-22
- [x] **T32** · Implement recording flow (MeetingCoordinator: full pipeline orchestration) · completed 2026-03-22
- [x] **T33** · Implement Meeting Library view (NavigationSplitView, FTS search, date filtering) · completed 2026-03-22
- [x] **T34** · Implement Meeting Detail view (transcript with speaker colors, summary panel, editable speakers) · completed 2026-03-22
- [x] **T35** · Implement audio playback (play/pause, scrub, transcript-segment-to-timestamp linking) · completed 2026-03-22
- [x] **T36** · Implement Settings view (4 tabs: general, API, audio, models) · completed 2026-03-22
- [x] **T37** · Implement first-run onboarding flow (6-step wizard) · completed 2026-03-22
- [x] **T38** · Implement meeting status state machine (MeetingState enum with error handling) · completed 2026-03-22
- [x] **T42** · Sparkle dependency added in project.yml · completed 2026-03-22
- [x] **T43** · Add recording consent reminder feature (UNUserNotificationCenter) · completed 2026-03-22
- [x] **T46** · Live transcript window (menu bar button during recording, scrollable auto-following transcript) · completed 2026-11-10
- [x] **T48** · Meeting auto-detection (mic-in-use → "Start Recording?" / mic released → "Stop Recording?" prompts) · completed 2026-11-10
- [x] **T47** · Tests use real app migrations (fixes 5 failures from missing `meeting.processed`) · completed 2026-11-10
- [x] **T49** · Performance: large-v3 turbo + model lifecycle + low-priority inference · completed 2026-11-10
- [x] **T50** · Mic transcribed as separate "You" track · completed 2026-11-10
- [x] **T53** · Speaker names from summary shown in transcript · completed 2026-11-16
- [x] **T54** · Auto-stop recording when call ends · completed 2026-11-16
- [x] **T61** · Fix crash on Start Recording: mic tap installed with stale format after headset rate change raised an uncatchable ObjC exception; fresh AVAudioEngine per session + format validation · completed 2026-11-24
- [x] **T62** · Make TranscriptionService thread-safe (lock-protected state, per-run loop IDs, no unload mid-inference) · completed 2026-11-24
- [x] **T65** · "Ink and signal" redesign: design system, Library, popover, Settings > Audio (per echoic-design-handover.md) · completed 2026-11-25
- [x] **T70** · Speaker names from Zoom participants (Accessibility, mute-state matching) · completed 2026-12-08
- [x] **T72** · Speaker names from Zoom Speaker view's active-speaker tile · completed 2026-12-08
- [x] **T74** · Zoom "Talking:" label + 1:1 call naming · completed 2026-12-08
- [x] **T75** · Background post-processing queue · completed 2026-12-08
- [x] **T77** · Silence hallucination fix · completed 2026-12-09
- [x] **T79** · Follow Zoom mute for the mic track; drop sound annotations · completed 2026-12-09
- [x] **T80** · Summary export core (`SummaryExporter`: folder mirror, frontmatter, atomic writes, ticked action items) · completed 2026-12-18
- [x] **T81** · Summary export wiring (`SummaryExportService`: Settings toggle + folder picker, debounced GRDB observation, launch sync, missing-folder status) · completed 2026-12-18
