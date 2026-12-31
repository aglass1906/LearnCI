import Foundation
import SwiftData

/// Opens the story behind saved story items and prepares their media. Saved items keep only a snapshot,
/// so everything here is read from the current published package.
@MainActor
struct PublishedStorySavedItems {
    enum Load {
        case story(PublishedStoryAdapter)
        /// The story or its package is gone for this learner.
        case unavailable
        /// The story could not be checked, for example while offline with nothing cached.
        case offline
    }

    /// The files prepared for one saved item. Names are registered with `StoryCardMediaCatalog` under `folderName`.
    struct Files: Equatable {
        var image: String?
        var sentenceAudio: String?
        var wordAudio: String?
    }

    static let folderName = "saved-story-items"

    let library: PublishedStoryLibrary
    let userID: String?
    let context: ModelContext?
    let catalog: StoryCardMediaCatalog

    init(library: PublishedStoryLibrary, userID: String?, context: ModelContext?, catalog: StoryCardMediaCatalog = .shared) {
        self.library = library
        self.userID = userID
        self.context = context
        self.catalog = catalog
    }

    func load(sourceID: String) async -> Load {
        guard let rowID = PublishedStoryStudyItems.rowID(forSourceID: sourceID) else { return .unavailable }
        do {
            return .story(try await library.open(id: rowID, userID: userID, context: context))
        } catch let error as PublishedStoryError {
            switch error {
            case .unavailable, .missingPackage: return .unavailable
            default: return .offline
            }
        } catch {
            return .offline
        }
    }

    static func status(of word: SavedStudyWord, in load: Load?) -> PublishedStoryStudyItems.SourceStatus? {
        guard let reference = word.sourceReference, let load else { return nil }
        switch load {
        case .story(let story):
            return PublishedStoryStudyItems.status(of: reference, isSentence: word.isStorySentence, in: story)
        case .unavailable:
            return .unavailable
        case .offline:
            return nil
        }
    }

    static func imageName(for word: SavedStudyWord) -> String { "\(word.id.uuidString.lowercased())-image" }
    static func sentenceName(for word: SavedStudyWord) -> String { "\(word.id.uuidString.lowercased())-sentence.mp3" }
    static func wordName(for word: SavedStudyWord) -> String { "\(word.id.uuidString.lowercased())-word.mp3" }

    /// Downloads and registers the image and source audio of items whose unit is unchanged. A changed unit
    /// keeps its image but not its audio until the learner accepts the new text.
    func prepare(_ words: [SavedStudyWord], in story: PublishedStoryAdapter) async -> [UUID: Files] {
        var result: [UUID: Files] = [:]
        for word in words {
            guard !Task.isCancelled, let reference = word.sourceReference,
                  let unit = PublishedStoryStudyItems.unit(for: reference, in: story) else { continue }
            var files = Files()

            if let image = story.image(forScene: unit.sceneID),
               let remote = library.mediaCache.resolver.url(forPackagePath: image.storagePath),
               let local = await library.mediaCache.imageFileURL(for: remote) {
                let name = Self.imageName(for: word)
                catalog.register(folderName: Self.folderName, filename: name, url: local)
                files.image = name
            }

            if unit.contentHash == reference.contentHash,
               let plan = PublishedStoryStudyItems.clipPlan(for: reference, isSentence: word.isStorySentence, in: story),
               let local = try? await library.mediaCache.audioURL(for: plan.asset) {
                let sentence = Self.sentenceName(for: word)
                catalog.register(
                    folderName: Self.folderName, filename: sentence, url: local,
                    start: plan.sentence?.start, end: plan.sentence?.end
                )
                files.sentenceAudio = sentence
                if let range = plan.word {
                    let name = Self.wordName(for: word)
                    catalog.register(folderName: Self.folderName, filename: name, url: local, start: range.start, end: range.end)
                    files.wordAudio = name
                }
            }
            result[word.id] = files
        }
        return result
    }
}
