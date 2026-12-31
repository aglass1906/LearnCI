import Foundation
import SwiftData
import Supabase
import Observation

private enum SyncError: LocalizedError {
    case notAuthenticated

    var errorDescription: String? {
        "You must be signed in to sync your profile."
    }
}

@Observable
class SyncManager {
    var isSyncing: Bool = false
    var hasInitialSyncCompleted: Bool = false
    var lastSync: Date?
    var errorMessage: String?
    
    private let authManager: AuthManager
    private let storyLibrary: PublishedStoryLibrary

    init(authManager: AuthManager, storyLibrary: PublishedStoryLibrary? = nil) {
        self.authManager = authManager
        self.storyLibrary = storyLibrary ?? PublishedStoryLibrary(authManager: authManager)
    }

    /// Refreshes remote state only when the local snapshot is stale. This keeps
    /// foreground transitions and view recreation from starting duplicate syncs.
    @MainActor
    func syncIfNeeded(
        modelContext: ModelContext,
        minimumInterval: TimeInterval = 5 * 60
    ) async {
        guard !UITestMode.isActive, !isSyncing else { return }
        if let lastSync, Date().timeIntervalSince(lastSync) < minimumInterval {
            return
        }
        await syncNow(modelContext: modelContext)
    }
    
// MARK: - Coaching DTOs

struct DailyFeedbackDTO: Codable {
    let id: UUID
    let user_id: UUID
    let date: Date
    let rating: Int
    let note: String?
}

struct CoachingCheckInDTO: Codable {
    let id: UUID
    let user_id: UUID
    let date: Date
    let hours_milestone: Int
    let activity_ratings: [String: Int]
    let progress_sentiment: String
    let next_cycle_plan: String
    let notes: String?
}

    // MARK: - Sync Methods

    /// PostgREST returns PGRST205 when a table is not in the schema cache (not migrated yet).
    private func isMissingTableError(_ error: Error) -> Bool {
        guard let postgrestError = error as? PostgrestError else { return false }
        return postgrestError.code == "PGRST205"
    }

    @MainActor
    private func runSyncStep(
        _ name: String,
        allowMissingTable: Bool = false,
        continueOnError: Bool = false,
        operation: () async throws -> Void
    ) async throws {
        do {
            try await operation()
        } catch {
            if allowMissingTable, isMissingTableError(error) {
                print("[Sync] Skipping \(name): remote table not available (\(error.localizedDescription))")
                return
            }
            if continueOnError {
                print("[Sync] Skipping \(name): \(error.localizedDescription)")
                return
            }
            throw error
        }
    }
    
    @MainActor
    func syncNow(modelContext: ModelContext) async {
        guard let userID = authManager.currentUser else { 
            print("[Sync] Skipped: No user logged in")
            return 
        }
        guard !isSyncing else { return }
        
        isSyncing = true
        errorMessage = nil
        
        print("\n--- 🔄 Sync Started ---")
        
        defer { 
            isSyncing = false
            hasInitialSyncCompleted = true
            print("--- ✅ Sync Finished ---\n")
        }
        
        do {
            // 0. Adopt Anonymous Data (if any)
            try adoptAnonymousData(context: modelContext, userID: userID)
            
            // 1. Sync Profile (Upsert)
            try await syncProfile(context: modelContext, userID: userID)
            
            // 3. Pull Latest Data (Server Wins)
            try await pullProfile(context: modelContext, userID: userID)
            try await pullActivities(context: modelContext, userID: userID)
            try await pullDailyFeedback(context: modelContext, userID: userID)
            try await pullCheckIns(context: modelContext, userID: userID)
            
            // Published stories. A failure here must not block the remaining sync steps.
            await syncPublishedStories(modelContext: modelContext)

            // Push Favorites
            try await syncFavorites(context: modelContext, userID: userID)

            // Saved study words (optional until migration is applied on Supabase)
            try await runSyncStep("Saved study words push", allowMissingTable: true) {
                try await syncSavedStudyWords(context: modelContext, userID: userID)
            }

            // Podcasts — run before activity push so unrelated RLS failures don't block library sync
            try await runSyncStep("Podcasts push", allowMissingTable: true) {
                try await syncPodcasts(context: modelContext, userID: userID)
            }
            try await runSyncStep("Podcasts pull", allowMissingTable: true) {
                try await pullPodcasts(context: modelContext, userID: userID)
            }
            
            // Sync Activities (Push new)
            try await runSyncStep("Activities push", continueOnError: true) {
                try await syncActivities(context: modelContext, userID: userID)
            }
            
            // Sync Daily Feedback (Push new)
            try await runSyncStep("Daily feedback push", continueOnError: true) {
                try await syncDailyFeedback(context: modelContext, userID: userID)
            }
            
            // Sync Coaching Check-ins (Push new)
            try await runSyncStep("Coaching check-ins push", continueOnError: true) {
                try await syncCheckIns(context: modelContext, userID: userID)
            }
            
            // NEW: Pull Favorites (Server Wins & Deletions)
            try await runSyncStep("Favorites pull", continueOnError: true) {
                try await pullFavorites(context: modelContext, userID: userID)
            }
            try await runSyncStep("Saved study words pull", allowMissingTable: true) {
                try await pullSavedStudyWords(context: modelContext, userID: userID)
            }

            // Review schedules: merge the server's first so the later review wins, then push what is left.
            try await runSyncStep("Review schedules pull", allowMissingTable: true) {
                try await pullReviewSchedules(context: modelContext, userID: userID)
            }
            try await runSyncStep("Review schedules push", allowMissingTable: true) {
                try await pushReviewSchedules(context: modelContext, userID: userID)
            }

            // 5. Final Pull (Update Profile Totals after Push triggers)
            try await pullProfile(context: modelContext, userID: userID)
            
            lastSync = Date()
            print("Sync completed successfully")
        } catch {
            errorMessage = "Sync failed: \(error.localizedDescription)"
            print("Sync Error: \(error)")
        }
    }

    /// Pulls published story summaries. Errors are recorded on the library and never thrown.
    @MainActor
    func syncPublishedStories(modelContext: ModelContext) async {
        guard !UITestMode.isActive, let userID = authManager.currentUser else { return }
        await storyLibrary.sync(context: modelContext, userID: userID)
    }

    @MainActor
    func syncCurrentProfile(modelContext: ModelContext) async throws {
        if UITestMode.isActive { return }
        guard let userID = authManager.currentUser else {
            throw SyncError.notAuthenticated
        }

        try adoptAnonymousProfile(context: modelContext, userID: userID)
        try await syncProfile(context: modelContext, userID: userID)
    }

    @MainActor
    private func syncDailyFeedback(context: ModelContext, userID: String) async throws {
        let descriptor = FetchDescriptor<DailyFeedback>(
            predicate: #Predicate { $0.userID == userID && $0.isSynced == false }
        )
        let unSyncedItems = try context.fetch(descriptor)
        guard !unSyncedItems.isEmpty else { return }
        
        let dtos = unSyncedItems.compactMap { item -> DailyFeedbackDTO? in
            guard let uid = UUID(uuidString: userID) else { return nil }
            return DailyFeedbackDTO(
                id: item.id,
                user_id: uid,
                date: item.date,
                rating: item.rating,
                note: item.note
            )
        }
        
        guard !dtos.isEmpty else { return }
        
        try await authManager.supabase.from("daily_feedback")
            .upsert(dtos, onConflict: "id")
            .execute()
            
        for item in unSyncedItems { item.isSynced = true }
        try context.save()
    }
    
    @MainActor
    private func syncCheckIns(context: ModelContext, userID: String) async throws {
        let descriptor = FetchDescriptor<CoachingCheckIn>(
            predicate: #Predicate { $0.userID == userID && $0.isSynced == false }
        )
        let unSyncedItems = try context.fetch(descriptor)
        guard !unSyncedItems.isEmpty else { return }
        
        let dtos = unSyncedItems.compactMap { item -> CoachingCheckInDTO? in
             guard let uid = UUID(uuidString: userID) else { return nil }
             return CoachingCheckInDTO(
                id: item.id,
                user_id: uid,
                date: item.date,
                hours_milestone: item.hoursMilestone,
                activity_ratings: item.activityRatings,
                progress_sentiment: item.progressSentiment,
                next_cycle_plan: item.nextCyclePlan,
                notes: item.notes
             )
        }
        
        guard !dtos.isEmpty else { return }
        
        try await authManager.supabase.from("coaching_check_ins")
            .upsert(dtos, onConflict: "id")
            .execute()
            
        for item in unSyncedItems { item.isSynced = true }
        try context.save()
    }

    @MainActor
    private func pullDailyFeedback(context: ModelContext, userID: String) async throws {
        guard let uid = UUID(uuidString: userID) else { return }
        
        // Manual decoding to avoid inference errors
        let response = try await authManager.supabase.from("daily_feedback")
            .select()
            .eq("user_id", value: uid)
            .order("date", ascending: false)
            .limit(50)
            .execute()
            
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        
        let data: [DailyFeedbackDTO] = try decoder.decode([DailyFeedbackDTO].self, from: response.data)
            
        for dto in data {
             let id = dto.id
             // Check existence
             let descriptor = FetchDescriptor<DailyFeedback>(predicate: #Predicate { $0.id == id })
             if let existing = try context.fetch(descriptor).first {
                 // Update from server (Server Wins after Push)
                 existing.rating = dto.rating
                 existing.note = dto.note
                 existing.date = dto.date
                 existing.isSynced = true
             } else {
                 // Insert new
                 let newFeedback = DailyFeedback(
                     date: dto.date,
                     rating: dto.rating,
                     note: dto.note,
                     userID: userID
                 )
                 newFeedback.id = dto.id
                 newFeedback.isSynced = true
                 context.insert(newFeedback)
             }
        }
        try context.save()
    }

    @MainActor
    private func pullCheckIns(context: ModelContext, userID: String) async throws {
        guard let uid = UUID(uuidString: userID) else { return }
        
        let response = try await authManager.supabase.from("coaching_check_ins")
            .select()
            .eq("user_id", value: uid)
            .order("date", ascending: false)
            .limit(50)
            .execute()
            
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        
        let data: [CoachingCheckInDTO] = try decoder.decode([CoachingCheckInDTO].self, from: response.data)
            
        for dto in data {
             let id = dto.id
             let descriptor = FetchDescriptor<CoachingCheckIn>(predicate: #Predicate { $0.id == id })
             
             if let existing = try context.fetch(descriptor).first {
                 // Update from server
                 existing.hoursMilestone = dto.hours_milestone
                 existing.activityRatings = dto.activity_ratings
                 existing.progressSentiment = dto.progress_sentiment
                 existing.nextCyclePlan = dto.next_cycle_plan
                 existing.notes = dto.notes
                 existing.date = dto.date
                 existing.isSynced = true
             } else {
                 let newCheckIn = CoachingCheckIn(
                     date: dto.date, 
                     hoursMilestone: dto.hours_milestone, 
                     userID: userID,
                     activityRatings: dto.activity_ratings,
                     progressSentiment: dto.progress_sentiment,
                     nextCyclePlan: dto.next_cycle_plan,
                     notes: dto.notes
                 )
                 newCheckIn.id = dto.id
                 newCheckIn.isSynced = true
                 context.insert(newCheckIn)
             }
        }
        try context.save()
    }
    
    /// Claims only genuinely anonymous local data for the current user.
    private func adoptAnonymousData(context: ModelContext, userID: String) throws {
        // Debug: List all profiles to see what's going on
        let allProfiles = try context.fetch(FetchDescriptor<UserProfile>())
        print("DEBUG: Found \(allProfiles.count) total profiles locally.")
        for p in allProfiles {
            print("  - Profile: \(p.name), ID: \(p.id), UserID: \(p.userID ?? "nil")")
        }
        
        // 1. Adopt Anonymous Profile Only
        let adoptedProfile = try adoptAnonymousProfile(context: context, userID: userID)
        
        // 2. Adopt only guest activities. Activities with another user ID belong
        // to that account and must never be reassigned during sign-in.
        let activityDescriptor = FetchDescriptor<UserActivity>(predicate: #Predicate { $0.userID == nil })
        let anonymousActivities = try context.fetch(activityDescriptor)
        
        if !anonymousActivities.isEmpty {
            print("Adopting \(anonymousActivities.count) anonymous activities for user \(userID)")
            for activity in anonymousActivities {
                activity.userID = userID
                activity.isSynced = false // Ensure they get pushed
            }
        }
        
        // 4. Adopt podcasts with no assigned user.
        let orphanPodcastDescriptor = FetchDescriptor<PodcastShow>(
            predicate: #Predicate { $0.userID == nil }
        )
        let orphanPodcasts = try context.fetch(orphanPodcastDescriptor)
        if !orphanPodcasts.isEmpty {
            print("[Sync] Adopting \(orphanPodcasts.count) orphan podcast show(s) for user \(userID)")
            for show in orphanPodcasts {
                show.userID = userID
                show.isSynced = false
                for episode in show.episodes {
                    episode.isSynced = false
                }
            }
        }
        
        if adoptedProfile || !anonymousActivities.isEmpty || !orphanPodcasts.isEmpty {
            try context.save()
        }
    }

    private func adoptAnonymousProfile(context: ModelContext, userID: String) throws -> Bool {
        let descriptor = FetchDescriptor<UserProfile>(predicate: #Predicate { $0.userID == nil })
        let anonymousProfiles = try context.fetch(descriptor)

        for profile in anonymousProfiles {
            print("Adopting anonymous profile '\(profile.name)' for user \(userID)")
            profile.userID = userID
        }

        if !anonymousProfiles.isEmpty {
            try context.save()
        }
        return !anonymousProfiles.isEmpty
    }
    
    @MainActor
    private func syncProfile(context: ModelContext, userID: String) async throws {
        // Fetch local profile for this user
        let descriptor = FetchDescriptor<UserProfile>(predicate: #Predicate { $0.userID == userID })
        guard let profile = try context.fetch(descriptor).first else { return }
        
        guard let uuid = UUID(uuidString: userID) else {
            print("Sync Error: Invalid User ID format (not a UUID): \(userID)")
            return
        }
        
        // SMART SYNC CHECK:
        // Before unconditionally pushing, check the server's timestamp.
        // If Server is NEWER -> Skip Push (Server Wins).
        // If Local is NEWER -> Push (Local Wins).
        
        struct TimestampDTO: Decodable {
            let updated_at: Date
        }
        
        do {
            let response = try await authManager.supabase.from("profiles")
                .select("updated_at")
                .eq("user_id", value: uuid)
                .single()
                .execute()
            
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            
            let serverTimestamp = try decoder.decode(TimestampDTO.self, from: response.data)
            
            // Compare Timestamps (with small buffer for clock skew, e.g. 1 second)
            // If Local is OLDER or EQUAL, do not push.
            if profile.updatedAt <= serverTimestamp.updated_at {
                print("[Sync] Profile: Server is newer or equal (\(serverTimestamp.updated_at)). Skipping Push.")
                return
            }
            
            print("[Sync] Profile: Local is newer (\(profile.updatedAt)). Pushing...")
            
        } catch {
            // If fetch fails (e.g. no profile on server), we assume we should PUSH our local data.
            print("[Sync] Profile: New user or fetch error. Proceeding with Push.")
        }
        
        // Create DTO
        let profileDTO = ProfileUploadDTO(
            user_id: uuid, 
            name: profile.name,
            current_language: profile.currentLanguageRaw,
            current_level: profile.currentLevelRaw,
            proficiency_level: profile.proficiencyLevel,
            daily_goal_minutes: profile.dailyGoalMinutes,
            daily_card_goal: profile.dailyCardGoal,
            is_public: profile.isPublic,
            updated_at: profile.updatedAt,
            full_name: profile.fullName,
            location: profile.location,
            avatar_url: profile.avatarUrl,
            last_selected_deck_id: profile.lastSelectedDeckId,
            last_check_in_hours: profile.lastCheckInHours,
            starting_hours: profile.startingHours,
            tts_rate: profile.ttsRate,
            default_game_mode: profile.defaultGamePresetRaw,
            last_game_type: profile.lastGameTypeRaw,
            tts_voice_gender: profile.ttsVoiceGender,
            onboarding_version: profile.onboardingVersion,
            onboarding_completed_at: profile.onboardingCompletedAt
        )
        
        // Upsert to Supabase
        // We match on user_id to update availability
        try await authManager.supabase.from("profiles")
            .upsert(profileDTO, onConflict: "user_id")
            .execute()
    }
    
    @MainActor
    private func syncFavorites(context: ModelContext, userID: String) async throws {
        let descriptor = FetchDescriptor<Favorite>(
            predicate: #Predicate { $0.userID == userID && $0.isSynced == false }
        )
        let unSynced = try context.fetch(descriptor)
        guard !unSynced.isEmpty else { return }
        print("Pushing \(unSynced.count) new favorites to Supabase")
        
        let dtos = unSynced.compactMap { fav -> FavoriteDTO? in
             guard let uid = UUID(uuidString: userID) else { return nil }
             return FavoriteDTO(
                id: fav.id,
                user_id: uid,
                consumption_url: fav.consumptionUrl,
                type: fav.typeRaw,
                title: fav.title,
                author: fav.author,
                image_url: fav.imageUrl,
                source_resource_id: fav.sourceResourceId,
                created_at: fav.createdAt
             )
        }
        
        guard !dtos.isEmpty else { return }
        
        try await authManager.supabase.from("favorites")
            .upsert(dtos, onConflict: "id")
            .execute()
            
        for fav in unSynced {
            fav.isSynced = true
        }
        try context.save()
    }
    
    @MainActor
    private func pullFavorites(context: ModelContext, userID: String) async throws {
        guard let uid = UUID(uuidString: userID) else { return }
        
        // 1. Fetch ALL Server Favorites
        let response = try await authManager.supabase.from("favorites")
            .select()
            .eq("user_id", value: uid)
            .execute()
            
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let serverFavorites = try decoder.decode([FavoriteDTO].self, from: response.data)
        
        let serverIDs = Set(serverFavorites.map { $0.id })
        
        // 2. Fetch ALL Local Favorites
        let descriptor = FetchDescriptor<Favorite>(predicate: #Predicate { $0.userID == userID })
        let localFavorites = try context.fetch(descriptor)
        
        // 3. Handle Deletions (Local item is synced, but missing from Server)
        for local in localFavorites {
            if local.isSynced && !serverIDs.contains(local.id) {
                print("Sync: Deleting local favorite '\(local.title)' (removed on server)")
                context.delete(local)
            }
        }
        
        // 4. Handle Updates / Insertions (Server -> Local)
        for dto in serverFavorites {
            if let existing = localFavorites.first(where: { $0.id == dto.id }) {
                // Update
                existing.consumptionUrl = dto.consumption_url
                existing.typeRaw = dto.type
                existing.title = dto.title
                existing.author = dto.author
                existing.imageUrl = dto.image_url
                existing.sourceResourceId = dto.source_resource_id
                existing.isSynced = true // Confirm synced
            } else {
                // Insert
                let newFav = Favorite(
                    userID: userID,
                    consumptionUrl: dto.consumption_url,
                    type: FavoriteType(rawValue: dto.type) ?? .other,
                    title: dto.title,
                    author: dto.author,
                    imageUrl: dto.image_url,
                    sourceResourceId: dto.source_resource_id
                )
                newFav.id = dto.id
                newFav.createdAt = dto.created_at
                newFav.isSynced = true
                context.insert(newFav)
            }
        }
        
        try context.save()
    }

    @MainActor
    private func syncSavedStudyWords(context: ModelContext, userID: String) async throws {
        let descriptor = FetchDescriptor<SavedStudyWord>(
            predicate: #Predicate { $0.userID == userID && $0.isSynced == false }
        )
        let unSynced = try context.fetch(descriptor)
        guard !unSynced.isEmpty else { return }
        guard UUID(uuidString: userID) != nil else { return }

        let dtos = unSynced.map(SavedStudyWordDTO.init(word:))

        try await authManager.supabase.from("saved_study_words")
            .upsert(dtos, onConflict: "id")
            .execute()

        for word in unSynced {
            word.isSynced = true
        }
        try context.save()
    }

    @MainActor
    private func pullSavedStudyWords(context: ModelContext, userID: String) async throws {
        guard let uid = UUID(uuidString: userID) else { return }
        let response = try await authManager.supabase.from("saved_study_words")
            .select()
            .eq("user_id", value: uid)
            .execute()

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let serverWords = try decoder.decode([SavedStudyWordDTO].self, from: response.data)
        let serverIDs = Set(serverWords.map { $0.id })
        let descriptor = FetchDescriptor<SavedStudyWord>(predicate: #Predicate { $0.userID == userID })
        let localWords = try context.fetch(descriptor)

        for local in localWords {
            if local.isSynced && !serverIDs.contains(local.id) {
                context.delete(local)
            }
        }

        for dto in serverWords {
            if let existing = localWords.first(where: { $0.id == dto.id }) {
                apply(dto: dto, to: existing)
            } else {
                let capture = dto.capture(userID: userID)
                let word = SavedStudyWord(id: dto.id, capture: capture, createdAt: dto.created_at)
                word.updatedAt = dto.updated_at
                word.isSynced = true
                context.insert(word)
            }
        }

        try context.save()
    }

    @MainActor
    private func pullReviewSchedules(context: ModelContext, userID: String) async throws {
        guard let uid = UUID(uuidString: userID) else { return }
        let remote: [ReviewScheduleDTO] = try await authManager.supabase.from("review_schedules")
            .select()
            .eq("user_id", value: uid)
            .execute()
            .value

        let local = try context.fetch(FetchDescriptor<ReviewSchedule>(predicate: #Predicate { $0.userID == userID }))
        var byKey: [ReviewKey: ReviewSchedule] = [:]
        for schedule in local {
            if let current = byKey[schedule.key], current.lastReviewedAt >= schedule.lastReviewedAt { continue }
            byKey[schedule.key] = schedule
        }

        for dto in remote {
            let existing = byKey[dto.key]
            switch ReviewScheduleMerge.resolve(local: existing?.state, localIsSynced: existing?.isSynced ?? false, remote: dto.state) {
            case .insert:
                let schedule = ReviewSchedule(id: dto.id, userID: userID, key: dto.key, state: dto.state)
                schedule.updatedAt = dto.updated_at
                schedule.isSynced = true
                context.insert(schedule)
                byKey[dto.key] = schedule
            case .useRemote:
                guard let existing else { continue }
                existing.id = dto.id
                existing.state = dto.state
                existing.updatedAt = dto.updated_at
                existing.isSynced = true
            case .keepLocal:
                // The later review is this device's: it stays unsynced and is pushed under the server's row.
                existing?.id = dto.id
            }
        }
        try context.save()
    }

    @MainActor
    private func pushReviewSchedules(context: ModelContext, userID: String) async throws {
        let descriptor = FetchDescriptor<ReviewSchedule>(
            predicate: #Predicate { $0.userID == userID && $0.isSynced == false }
        )
        let unSynced = try context.fetch(descriptor)
        guard !unSynced.isEmpty, UUID(uuidString: userID) != nil else { return }

        let sent = unSynced.map { (schedule: $0, updatedAt: $0.updatedAt) }
        let dtos = unSynced.map(ReviewScheduleDTO.init(schedule:))
        try await authManager.supabase.from("review_schedules")
            .upsert(dtos, onConflict: "user_id,language_code,lemma_key")
            .execute()

        // A grade given while the request was in flight stays unsynced for the next sync.
        for item in sent where item.schedule.updatedAt == item.updatedAt {
            item.schedule.isSynced = true
        }
        try context.save()
    }

    private func apply(dto: SavedStudyWordDTO, to word: SavedStudyWord) {
        word.word = dto.word
        word.normalizedWord = dto.normalized_word
        word.lemma = dto.lemma
        word.translation = dto.translation
        word.sentenceTarget = dto.sentence_target
        word.sentenceNative = dto.sentence_native
        word.languageCode = dto.language_code
        word.level = dto.level
        word.partOfSpeech = dto.part_of_speech
        word.verbTense = dto.verb_tense
        word.grammarNotes = dto.grammar_notes
        word.sourceTypeRaw = dto.source_type
        word.sourceId = dto.source_id
        word.sourceTitle = dto.source_title
        word.sourceUrl = dto.source_url
        word.blockIndex = dto.block_index
        word.mediaStart = dto.media_start
        word.mediaEnd = dto.media_end
        word.audioWordFile = dto.audio_word_file
        word.audioSentenceFile = dto.audio_sentence_file
        word.deckFolderName = dto.deck_folder_name
        word.sourceReference = dto.source_reference
        word.createdAt = dto.created_at
        word.updatedAt = dto.updated_at
        word.isSynced = true
    }

    @MainActor
    private func syncActivities(context: ModelContext, userID: String) async throws {
        // Fetch un-synced activities for this user
        let descriptor = FetchDescriptor<UserActivity>(
            predicate: #Predicate { $0.userID == userID && $0.isSynced == false }
        )
        let unSyncedActivities = try context.fetch(descriptor)
        
        guard !unSyncedActivities.isEmpty else { return }
        print("Found \(unSyncedActivities.count) activities to sync")
        
        // Map to DTOs
        let activityDTOs = unSyncedActivities.compactMap { activity -> ActivityDTO? in
            guard let uid = UUID(uuidString: userID) else { return nil }
            return ActivityDTO(
                id: activity.id,
                user_id: uid,
                date: activity.date,
                minutes: activity.minutes,
                activity_type: activity.activityTypeRaw,
                language: activity.languageRaw,
                comment: activity.comment
            )
        }
        
        guard !activityDTOs.isEmpty else { return }
        
        // Push to Supabase
        // Use upsert to avoid unique constraint violations if data partially synced before
        try await authManager.supabase.from("user_activities")
            .upsert(activityDTOs, onConflict: "id")
            .execute()
        
        // Mark as synced locally
        for activity in unSyncedActivities {
            activity.isSynced = true
        }
        
        try context.save()
    }

    @MainActor
    private func pullProfile(context: ModelContext, userID: String) async throws {
        guard let uid = UUID(uuidString: userID) else { return }
        
        let response = try await authManager.supabase.from("profiles")
            .select()
            .eq("user_id", value: uid)
            .single()
            .execute()
            
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        
        let dto = try decoder.decode(ProfileDTO.self, from: response.data)
        
        // Update local profile
        let descriptor = FetchDescriptor<UserProfile>(predicate: #Predicate { $0.userID == userID })
        if let profile = try context.fetch(descriptor).first {
            // Update existing
            if let name = dto.name {
                profile.name = name
            }
            if let lang = dto.current_language { profile.currentLanguageRaw = lang }
            if let lvl = dto.current_level { profile.currentLevelRaw = lvl }
            if let proficiency = dto.proficiency_level {
                profile.proficiencyLevel = min(max(proficiency, 1), 6)
            }
            profile.dailyGoalMinutes = dto.daily_goal_minutes
            if let dc = dto.daily_card_goal { profile.dailyCardGoal = dc }
            profile.isPublic = dto.is_public
            if let tm = dto.total_minutes { profile.totalMinutes = tm }
            if let hours = dto.last_check_in_hours { profile.lastCheckInHours = hours }
            if let starting = dto.starting_hours { profile.startingHours = starting }
            if let tts = dto.tts_rate { profile.ttsRate = tts }
            if let dgm = dto.default_game_mode { profile.defaultGamePresetRaw = dgm }
            if let lgt = dto.last_game_type { profile.lastGameTypeRaw = lgt }
            if let tvg = dto.tts_voice_gender { profile.ttsVoiceGender = tvg }
            profile.onboardingVersion = dto.onboarding_version ?? 0
            profile.onboardingCompletedAt = dto.onboarding_completed_at
            
            // CRITICAL: Overwrite the 'bumped' updatedAt with the actual server timestamp 
            // to avoid a push-loop on the next sync.
            profile.updatedAt = dto.updated_at
        } else {
            // Insert new from Server
            print("Sync: Profile missing locally. Restoring from server.")
            let newProfile = UserProfile(
                name: dto.name ?? "Anonymous",
                currentLanguage: Language(rawValue: dto.current_language ?? "") ?? .spanish,
                currentLevel: LearningLevel(rawValue: dto.current_level ?? "") ?? .superBeginner,
                dailyGoalMinutes: dto.daily_goal_minutes,
                dailyCardGoal: dto.daily_card_goal ?? 20,
                userID: userID,
                totalMinutes: dto.total_minutes ?? 0,
                defaultPreset: GameConfiguration.Preset(rawValue: dto.default_game_mode ?? "") ?? .inputFocus,
                lastGameType: GameConfiguration.GameType(rawValue: dto.last_game_type ?? "") ?? .flashcards,
                lastSelectedDeckId: dto.last_selected_deck_id,
                lastCheckInHours: dto.last_check_in_hours ?? 0,
                startingHours: dto.starting_hours ?? 0,
                ttsRate: dto.tts_rate ?? 0.5,
                ttsVoiceGender: dto.tts_voice_gender ?? "female"
            )
            // Fill in other optional fields
            newProfile.isPublic = dto.is_public
            newProfile.proficiencyLevel = min(max(dto.proficiency_level ?? LevelManager.shared.normalize(newProfile.currentLevel), 1), 6)
            newProfile.fullName = dto.full_name
            newProfile.location = dto.location
            newProfile.avatarUrl = dto.avatar_url
            newProfile.updatedAt = dto.updated_at
            newProfile.email = authManager.currentUserEmail
            newProfile.onboardingVersion = dto.onboarding_version ?? 0
            newProfile.onboardingCompletedAt = dto.onboarding_completed_at
            
            context.insert(newProfile)
        }
        try context.save()
    }

    @MainActor
    private func pullActivities(context: ModelContext, userID: String) async throws {
        guard let uid = UUID(uuidString: userID) else { return }
        
        let response = try await authManager.supabase.from("user_activities")
            .select()
            .eq("user_id", value: uid)
            .order("date", ascending: false)
            .limit(100) // 100 most recent
            .execute()
            
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        
        let dtos: [ActivityDTO] = try decoder.decode([ActivityDTO].self, from: response.data)
        
        for dto in dtos {
            let id = dto.id
            let descriptor = FetchDescriptor<UserActivity>(predicate: #Predicate { $0.id == id })
            
            if let existing = try context.fetch(descriptor).first {
                // Update from server
                existing.minutes = dto.minutes
                existing.activityTypeRaw = dto.activity_type
                existing.languageRaw = dto.language
                existing.comment = dto.comment
                existing.date = dto.date
                existing.isSynced = true
            } else {
                let newActivity = UserActivity(
                    date: dto.date,
                    minutes: dto.minutes,
                    activityType: ActivityType(rawValue: dto.activity_type) ?? .appLearning,
                    language: Language(rawValue: dto.language) ?? .spanish,
                    userID: userID,
                    comment: dto.comment
                )
                newActivity.id = dto.id
                newActivity.isSynced = true
                context.insert(newActivity)
            }
        }
        try context.save()
    }

    // MARK: - Podcast Sync

    @MainActor
    private func syncPodcasts(context: ModelContext, userID: String) async throws {
        guard let uid = UUID(uuidString: userID) else { return }

        let normalizedUserID = userID.lowercased()
        let allShows = try context.fetch(FetchDescriptor<PodcastShow>())
        let otherAccountShows = allShows.filter { show in
            guard let owner = show.userID?.lowercased() else { return false }
            return owner != normalizedUserID
        }
        let orphanShows = allShows.filter { $0.userID == nil }
        if !otherAccountShows.isEmpty {
            print("[Sync] Podcasts: \(otherAccountShows.count) local show(s) belong to other account(s) and are skipped for \(userID).")
        }
        if !orphanShows.isEmpty {
            print("[Sync] Podcasts: \(orphanShows.count) local show(s) have no user ID and are skipped for \(userID).")
        }

        // Push unsynced shows
        let showDescriptor = FetchDescriptor<PodcastShow>(
            predicate: #Predicate { $0.userID == userID && $0.isSynced == false }
        )
        let unsyncedShows = try context.fetch(showDescriptor)
        var pushedShows = 0
        var pushedEpisodes = 0

        for show in unsyncedShows {
            let dto = PodcastShowDTO(
                id: show.id,
                user_id: uid,
                title: show.title,
                author: show.author,
                show_description: show.showDescription,
                feed_url: show.feedUrl,
                artwork_url: show.artworkUrl,
                language: show.languageRaw,
                added_at: show.addedAt
            )

            try await authManager.supabase.from("podcast_shows")
                .upsert(dto, onConflict: "id")
                .execute()

            show.isSynced = true
            pushedShows += 1

            // Push episodes for this show
            let unsyncedEpisodes = show.episodes.filter { !$0.isSynced }
            for episode in unsyncedEpisodes {
                let epDTO = PodcastEpisodeDTO(
                    id: episode.id,
                    show_id: show.id,
                    title: episode.title,
                    episode_description: episode.episodeDescription,
                    audio_url: episode.audioUrl,
                    published_date: episode.publishedDate,
                    duration: episode.duration,
                    playback_position: episode.playbackPosition,
                    is_played: episode.isPlayed
                )

                try await authManager.supabase.from("podcast_episodes")
                    .upsert(epDTO, onConflict: "id")
                    .execute()

                episode.isSynced = true
                pushedEpisodes += 1
            }
        }

        // Also push episodes that changed (playback position, is_played) on already-synced shows
        let allShowsDescriptor = FetchDescriptor<PodcastShow>(
            predicate: #Predicate { $0.userID == userID && $0.isSynced == true }
        )
        let syncedShows = try context.fetch(allShowsDescriptor)
        for show in syncedShows {
            let dirtyEpisodes = show.episodes.filter { !$0.isSynced }
            for episode in dirtyEpisodes {
                let epDTO = PodcastEpisodeDTO(
                    id: episode.id,
                    show_id: show.id,
                    title: episode.title,
                    episode_description: episode.episodeDescription,
                    audio_url: episode.audioUrl,
                    published_date: episode.publishedDate,
                    duration: episode.duration,
                    playback_position: episode.playbackPosition,
                    is_played: episode.isPlayed
                )

                try await authManager.supabase.from("podcast_episodes")
                    .upsert(epDTO, onConflict: "id")
                    .execute()

                episode.isSynced = true
                pushedEpisodes += 1
            }
        }

        try context.save()

        if pushedShows > 0 || pushedEpisodes > 0 {
            print("[Sync] Podcasts: Pushed \(pushedShows) shows and \(pushedEpisodes) episodes for user \(userID).")
        } else {
            let ownedShows = allShows.filter { $0.userID?.lowercased() == normalizedUserID }
            let unsyncedOwned = ownedShows.filter { !$0.isSynced }
            print("[Sync] Podcasts: No local changes to push for user \(userID) (\(ownedShows.count) owned show(s), \(unsyncedOwned.count) unsynced).")
        }
    }

    @MainActor
    private func pullPodcasts(context: ModelContext, userID: String) async throws {
        guard let uid = UUID(uuidString: userID) else { return }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        // Pull shows
        let showResponse = try await authManager.supabase.from("podcast_shows")
            .select()
            .eq("user_id", value: uid)
            .execute()

        let serverShows = try decoder.decode([PodcastShowDTO].self, from: showResponse.data)

        let localShowsDescriptor = FetchDescriptor<PodcastShow>(
            predicate: #Predicate { $0.userID == userID }
        )
        let localShows = try context.fetch(localShowsDescriptor)
        let serverShowIDs = Set(serverShows.map { $0.id })
        var deletedShows = 0

        // Delete shows removed on server
        for local in localShows {
            if local.isSynced && !serverShowIDs.contains(local.id) {
                context.delete(local)
                deletedShows += 1
            }
        }

        // Upsert shows from server
        for dto in serverShows {
            if let existing = localShows.first(where: { $0.id == dto.id }) {
                existing.title = dto.title
                existing.author = dto.author
                existing.showDescription = dto.show_description
                existing.feedUrl = dto.feed_url
                existing.artworkUrl = dto.artwork_url
                existing.languageRaw = dto.language
                existing.isSynced = true
            } else {
                let newShow = PodcastShow(
                    id: dto.id,
                    title: dto.title,
                    author: dto.author,
                    showDescription: dto.show_description,
                    feedUrl: dto.feed_url,
                    artworkUrl: dto.artwork_url,
                    language: Language(rawValue: dto.language) ?? .spanish,
                    addedAt: dto.added_at,
                    userID: userID
                )
                newShow.isSynced = true
                context.insert(newShow)
            }
        }

        try context.save()

        // Pull episodes for each server show
        let epResponse = try await authManager.supabase.from("podcast_episodes")
            .select()
            .in("show_id", values: serverShows.map { $0.id })
            .execute()

        let serverEpisodes = try decoder.decode([PodcastEpisodeDTO].self, from: epResponse.data)

        // Refetch local shows after inserts
        let refreshedShows = try context.fetch(localShowsDescriptor)

        for dto in serverEpisodes {
            guard let parentShow = refreshedShows.first(where: { $0.id == dto.show_id }) else { continue }

            if let existing = parentShow.episodes.first(where: { $0.id == dto.id }) {
                // Server wins for playback state
                existing.playbackPosition = dto.playback_position
                existing.isPlayed = dto.is_played
                existing.isSynced = true
            } else {
                let newEp = PodcastEpisode(
                    id: dto.id,
                    title: dto.title,
                    episodeDescription: dto.episode_description,
                    audioUrl: dto.audio_url,
                    publishedDate: dto.published_date,
                    duration: dto.duration,
                    playbackPosition: dto.playback_position,
                    isPlayed: dto.is_played
                )
                newEp.isSynced = true
                newEp.show = parentShow
                context.insert(newEp)
            }
        }

        try context.save()

        print("[Sync] Podcasts: Pulled \(serverShows.count) shows and \(serverEpisodes.count) episodes for user \(userID).")
        if deletedShows > 0 {
            print("[Sync] Podcasts: Deleted \(deletedShows) local shows no longer on the server.")
        }
    }

    @MainActor
    func fetchLeaderboard() async throws -> [ProfileDTO] {
        let response = try await authManager.supabase.from("profiles")
            .select()
            .eq("is_public", value: true)
            .order("total_minutes", ascending: false)
            .limit(50)
            .execute()
            
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([ProfileDTO].self, from: response.data)
    }
}

// MARK: - DTOs

struct ProfileUploadDTO: Encodable {
    let user_id: UUID
    let name: String
    let current_language: String
    let current_level: String
    let proficiency_level: Int
    let daily_goal_minutes: Int
    let daily_card_goal: Int?
    let is_public: Bool
    let updated_at: Date
    let full_name: String?
    let location: String?
    let avatar_url: String?
    let last_selected_deck_id: String?
    let last_check_in_hours: Int?
    let starting_hours: Int?
    let tts_rate: Float?
    let default_game_mode: String?
    let last_game_type: String?
    let tts_voice_gender: String?
    let onboarding_version: Int
    let onboarding_completed_at: Date?
}

struct ProfileDTO: Codable, Identifiable {
    var id: UUID { user_id }
    let user_id: UUID
    let name: String?
    let current_language: String?
    let current_level: String?
    let proficiency_level: Int?
    let daily_goal_minutes: Int
    let daily_card_goal: Int?
    let is_public: Bool
    let total_minutes: Int?
    let updated_at: Date
    let full_name: String?
    let location: String?
    let avatar_url: String?
    let last_selected_deck_id: String?
    let last_check_in_hours: Int?
    let starting_hours: Int?
    let tts_rate: Float?
    let default_game_mode: String?
    let last_game_type: String?
    let tts_voice_gender: String?
    let onboarding_version: Int?
    let onboarding_completed_at: Date?
    
    /// Display name with fallback for null names
    var displayName: String {
        name ?? "Anonymous"
    }
}

struct ActivityDTO: Codable {
    let id: UUID
    let user_id: UUID
    let date: Date
    let minutes: Int
    let activity_type: String
    let language: String
    let comment: String?
}

struct FavoriteDTO: Codable {
    let id: UUID
    let user_id: UUID
    let consumption_url: String
    let type: String
    let title: String
    let author: String?
    let image_url: String?
    let source_resource_id: String?
    let created_at: Date
}

struct SavedStudyWordDTO: Codable {
    let id: UUID
    let user_id: UUID
    let word: String
    let normalized_word: String
    let lemma: String?
    let translation: String?
    let sentence_target: String?
    let sentence_native: String?
    let language_code: String
    let level: String?
    let part_of_speech: String?
    let verb_tense: String?
    let grammar_notes: String?
    let source_type: String
    let source_id: String
    let source_title: String
    let source_url: String?
    let block_index: Int?
    let media_start: Double?
    let media_end: Double?
    let audio_word_file: String?
    let audio_sentence_file: String?
    let deck_folder_name: String?
    let source_reference: LearningCardSourceReference?
    let created_at: Date
    let updated_at: Date
}

extension SavedStudyWordDTO {
    init(word: SavedStudyWord) {
        self.init(
            id: word.id,
            user_id: UUID(uuidString: word.userID) ?? UUID(),
            word: word.word,
            normalized_word: word.normalizedWord,
            lemma: word.lemma,
            translation: word.translation,
            sentence_target: word.sentenceTarget,
            sentence_native: word.sentenceNative,
            language_code: word.languageCode,
            level: word.level,
            part_of_speech: word.partOfSpeech,
            verb_tense: word.verbTense,
            grammar_notes: word.grammarNotes,
            source_type: word.sourceTypeRaw,
            source_id: word.sourceId,
            source_title: word.sourceTitle,
            source_url: word.sourceUrl,
            block_index: word.blockIndex,
            media_start: word.mediaStart,
            media_end: word.mediaEnd,
            audio_word_file: word.audioWordFile,
            audio_sentence_file: word.audioSentenceFile,
            deck_folder_name: word.deckFolderName,
            source_reference: word.sourceReference,
            created_at: word.createdAt,
            updated_at: word.updatedAt
        )
    }

    func capture(userID: String) -> SavedStudyWordCapture {
        SavedStudyWordCapture(
            userID: userID,
            word: word,
            translation: translation,
            lemma: lemma,
            sentenceTarget: sentence_target,
            sentenceNative: sentence_native,
            languageCode: language_code,
            level: level,
            partOfSpeech: part_of_speech,
            verbTense: verb_tense,
            grammarNotes: grammar_notes,
            sourceType: SavedStudyWordSourceType(rawValue: source_type) ?? .other,
            sourceId: source_id,
            sourceTitle: source_title,
            sourceUrl: source_url,
            blockIndex: block_index,
            mediaStart: media_start,
            mediaEnd: media_end,
            audioWordFile: audio_word_file,
            audioSentenceFile: audio_sentence_file,
            deckFolderName: deck_folder_name,
            sourceReference: source_reference
        )
    }
}

struct PodcastShowDTO: Codable {
    let id: UUID
    let user_id: UUID
    let title: String
    let author: String
    let show_description: String
    let feed_url: String
    let artwork_url: String?
    let language: String
    let added_at: Date
}

struct PodcastEpisodeDTO: Codable {
    let id: UUID
    let show_id: UUID
    let title: String
    let episode_description: String
    let audio_url: String
    let published_date: Date
    let duration: Double
    let playback_position: Double
    let is_played: Bool
}
