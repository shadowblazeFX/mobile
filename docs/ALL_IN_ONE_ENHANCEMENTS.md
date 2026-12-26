# All-in-One Lichess Mobile Enhancements

Preserves the official Lichess mobile interface and keeps the **Learn** tab untouched.

## Added Modules (Not inside Learn)
1. **Game Review + Voice Coach** (`lib/src/model/analysis/move_classification.dart`)
   - All 10 move classifications: Brilliant (!!), Great (!), Best, Excellent, Good, Book, Inaccuracy (?!), Mistake (?), Miss, Blunder (??)
   - Coach commentary & optional TTS hook (add `flutter_tts` when ready)
   - Accuracy % per phase (Opening / Middlegame / Endgame)
2. **Lichess Video Library** (exposed from **Watch** and **More**, never in Learn)
   - Direct access to `https://lichess.org/video` curated categories using existing `url_launcher`
3. **Drills Hub** (exposed from **Home** & **More**, never in Learn)
   - Chessly-style Opening Drills (spaced repetition lines)
   - Middlegame Tactical & Positional Drills
   - Endgame Mates & Theoretical Conversions (K+Q, K+R, 2B, Lucena, Philidor, Opposition)
4. **12 Extra All-in-One Improvements**
   - Blunder Notebook (spaced repetition retry queue)
   - Daily Warmup Queue
   - Opening Repertoire Builder & PGN Export
   - Blindfold / Silhouette Visualization Mode
   - Move-Time & Time-Trouble Breakdown
   - Phase Accuracy Radar
   - 3-Tier Progressive Hint Engine
   - Enhanced OTB Fischer Clock
   - Coordinate & Square Color Sprint
   - Board Theme & Audio Cue Presets
   - Endgame Quick-Reference Guide
   - Puzzle Streak / Rush Tracker
5. **Automated Release APK Workflow** (`.github/workflows/release_apk.yml`, active on `main`)
   - Builds universal + split-per-ABI APKs (`arm64-v8a`, `armeabi-v7a`, `x86_64`)
   - Works with repository signing secrets or ephemeral keystore fallback
   - Generates `SHA256SUMS.txt`, uploads workflow artifacts, and publishes GitHub Releases on tags or manual toggle
