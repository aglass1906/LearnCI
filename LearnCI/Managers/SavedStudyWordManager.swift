import Foundation
import SwiftData
import Supabase
import PostgREST

@Observable
@MainActor
final class SavedStudyWordManager {
    private let authManager: AuthManager
    private let openAIService: OpenAIService

    init(authManager: AuthManager, openAIService: OpenAIService = OpenAIService()) {
        self.authManager = authManager
        self.openAIService = openAIService
    }

    @discardableResult
    func save(
        capture: SavedStudyWordCapture,
        in context: ModelContext,
        enrich: Bool = true
    ) -> SavedStudyWord? {
        let trimmedWord = capture.word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedWord.isEmpty else { return nil }

        let normalized = capture.normalizedKey
        let userID = capture.userID
        let languageCode = capture.languageCode
        let sourceTypeRaw = capture.sourceType.rawValue
        let sourceId = capture.sourceId
        let descriptor = FetchDescriptor<SavedStudyWord>(
            predicate: #Predicate {
                $0.userID == userID &&
                $0.normalizedWord == normalized &&
                $0.languageCode == languageCode &&
                $0.sourceTypeRaw == sourceTypeRaw &&
                $0.sourceId == sourceId
            }
        )

        let savedWord: SavedStudyWord
        if let existing = try? context.fetch(descriptor).first {
            existing.merge(capture: capture)
            savedWord = existing
        } else {
            let newWord = SavedStudyWord(capture: capture)
            context.insert(newWord)
            savedWord = newWord
        }

        try? context.save()
        schedulePush(savedWord.id, in: context)

        if enrich, shouldEnrich(savedWord) {
            Task {
                await enrichSavedWord(savedWord.id, in: context)
            }
        }

        return savedWord
    }

    @discardableResult
    func toggleSave(
        capture: SavedStudyWordCapture,
        in context: ModelContext,
        enrich: Bool = true
    ) -> Bool {
        let trimmedWord = capture.word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedWord.isEmpty else { return false }

        if let existing = findSaved(
            normalized: capture.normalizedKey,
            userID: capture.userID,
            languageCode: capture.languageCode,
            sourceType: capture.sourceType,
            sourceId: capture.sourceId,
            in: context
        ) {
            delete(existing, in: context)
            return false
        }

        save(capture: capture, in: context, enrich: enrich)
        return true
    }

    func isSaved(capture: SavedStudyWordCapture, in context: ModelContext) -> Bool {
        findSaved(
            normalized: capture.normalizedKey,
            userID: capture.userID,
            languageCode: capture.languageCode,
            sourceType: capture.sourceType,
            sourceId: capture.sourceId,
            in: context
        ) != nil
    }

    func isSaved(
        word: String,
        userID: String,
        languageCode: String,
        sourceType: SavedStudyWordSourceType,
        sourceId: String,
        in context: ModelContext
    ) -> Bool {
        findSaved(
            normalized: SavedStudyWord.normalize(word),
            userID: userID,
            languageCode: languageCode,
            sourceType: sourceType,
            sourceId: sourceId,
            in: context
        ) != nil
    }

    func remove(
        word: String,
        userID: String,
        languageCode: String,
        sourceType: SavedStudyWordSourceType,
        sourceId: String,
        in context: ModelContext
    ) {
        guard let existing = findSaved(
            normalized: SavedStudyWord.normalize(word),
            userID: userID,
            languageCode: languageCode,
            sourceType: sourceType,
            sourceId: sourceId,
            in: context
        ) else { return }

        delete(existing, in: context)
    }

    func delete(_ word: SavedStudyWord, in context: ModelContext) {
        let wordID = word.id
        context.delete(word)
        try? context.save()
        scheduleRemoteDelete(wordID: wordID)
    }

    private func findSaved(
        normalized: String,
        userID: String,
        languageCode: String,
        sourceType: SavedStudyWordSourceType,
        sourceId: String,
        in context: ModelContext
    ) -> SavedStudyWord? {
        let sourceTypeRaw = sourceType.rawValue
        let descriptor = FetchDescriptor<SavedStudyWord>(
            predicate: #Predicate {
                $0.userID == userID &&
                $0.normalizedWord == normalized &&
                $0.languageCode == languageCode &&
                $0.sourceTypeRaw == sourceTypeRaw &&
                $0.sourceId == sourceId
            }
        )
        return try? context.fetch(descriptor).first
    }

    private func shouldEnrich(_ word: SavedStudyWord) -> Bool {
        word.translation?.isEmpty != false ||
        word.lemma?.isEmpty != false ||
        word.partOfSpeech?.isEmpty != false ||
        word.level?.isEmpty != false
    }

    private func enrichSavedWord(_ id: UUID, in context: ModelContext) async {
        let descriptor = FetchDescriptor<SavedStudyWord>(
            predicate: #Predicate { $0.id == id }
        )
        guard let savedWord = try? context.fetch(descriptor).first else { return }

        do {
            let analysis = try await openAIService.analyzeStudyWord(
                savedWord.word,
                languageCode: savedWord.languageCode,
                context: savedWord.sentenceTarget,
                existingTranslation: savedWord.translation,
                existingLevel: savedWord.level
            )
            savedWord.applyAnalysis(analysis)
            try? context.save()
            schedulePush(id, in: context)
        } catch {
            Logger.error("Saved word enrichment failed for '\(savedWord.word)': \(error.localizedDescription)", category: .general)
        }
    }

    private func schedulePush(_ wordID: UUID, in context: ModelContext) {
        guard authManager.currentUser != nil else { return }
        Task {
            await pushSavedWord(id: wordID, in: context)
        }
    }

    private func scheduleRemoteDelete(wordID: UUID) {
        guard authManager.currentUser != nil else { return }
        Task {
            await deleteRemote(wordID: wordID)
        }
    }

    private func pushSavedWord(id: UUID, in context: ModelContext) async {
        let descriptor = FetchDescriptor<SavedStudyWord>(
            predicate: #Predicate { $0.id == id }
        )
        guard let word = try? context.fetch(descriptor).first else { return }

        let dto = SavedStudyWordDTO(word: word)
        do {
            try await authManager.supabase.from("saved_study_words")
                .upsert(dto, onConflict: "id")
                .execute()
            word.isSynced = true
            try? context.save()
        } catch {
            if isMissingTableError(error) { return }
            word.isSynced = false
            try? context.save()
            Logger.error("Saved study word push failed for '\(word.word)': \(error.localizedDescription)", category: .general)
        }
    }

    private func deleteRemote(wordID: UUID) async {
        do {
            try await authManager.supabase.from("saved_study_words")
                .delete()
                .eq("id", value: wordID)
                .execute()
        } catch {
            if isMissingTableError(error) { return }
            Logger.error("Saved study word delete failed for \(wordID): \(error.localizedDescription)", category: .general)
        }
    }

    private func isMissingTableError(_ error: Error) -> Bool {
        guard let postgrestError = error as? PostgrestError else { return false }
        return postgrestError.code == "PGRST205"
    }
}
