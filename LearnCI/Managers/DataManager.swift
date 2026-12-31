import Foundation
import SwiftData
import Observation
import UIKit

struct DeckMetadata: Identifiable, Equatable, Hashable {
    let id: String
    let title: String
    let description: String?
    let language: Language
    let level: LearningLevel?
    let proficiencyLevel: Int?
    let folderName: String
    let filename: String
    let supportedModes: Set<GameConfiguration.GameType>
    let gameConfiguration: [String: DeckDefaults]?
    let coverImage: String?

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct InspirationalQuote: Codable, Identifiable {
    var id: String { text }
    let text: String
    let author: String
}

// MARK: - Taxonomy Models
struct TagTaxonomy: Codable {
    let description: String
    let tags: [String: TagDetail]
}

struct TagDetail: Codable {
    let description: String
    let words: [String]
}

struct DomainGroup: Identifiable, Hashable {
    let id: String // Domain Name
    let description: String
    var tags: [TagWithCount]
}

struct TagWithCount: Identifiable, Hashable {
    let id: String // Tag Name
    let description: String
    let count: Int
}

// Lightweight version of CardDeck for fast discovery
struct DeckMetadataSkeleton: Codable {
    let id: String
    let language: Language
    let level: LearningLevel?
    let title: String
    let description: String?
    let proficiencyLevel: Int?
    let supportedModes: Set<GameConfiguration.GameType>?
    let gameConfiguration: [String: DeckDefaults]?
    let coverImage: String?
}

@Observable
class DataManager {
    var loadedDeck: CardDeck?
    var errorMessage: String?
    var availableDecks: [DeckMetadata] = []
    var inspirationalQuotes: [InspirationalQuote] = []
    var layoutPresets: [LayoutPreset] = []
    
    // Taxonomy Data
    private var loadedTaxonomy: [String: TagTaxonomy] = [:] 
    
    // UI State
    var isFullScreen: Bool = false
    
    // Cache for loaded decks to avoid reloading
    private var deckCache: [String: CardDeck] = [:]
    
    // Cache for resource URLs to avoid repeated recursive searches
    private var resourceURLCache: [String: URL] = [:]
    
    // Cache for discovered decks to avoid repeated filesystem scans
    private var discoveryCache: [DiscoveryKey: [DeckMetadata]] = [:]
    
    struct DiscoveryKey: Hashable {
        let language: Language
        let level: LearningLevel?
        let proficiency: Int?
    }
    
    // Discover decks and return them
    @discardableResult
    func discoverDecks(language: Language, level: LearningLevel? = nil, proficiency: Int? = nil) -> [DeckMetadata] {
        let key = DiscoveryKey(language: language, level: level, proficiency: proficiency)
        
        // 1. Check discovery cache
        if let cached = discoveryCache[key] {
            // Update the observable property on the main thread for the UI
            DispatchQueue.main.async {
                self.availableDecks = cached
            }
            return cached
        }
        
        // 2. Perform discovery
        let discovered = internalDiscover(language: language, level: level, proficiency: proficiency)
        
        // Deduplicate
        let uniqueDecks = discovered.reduce(into: [DeckMetadata]()) { result, deck in
            if !result.contains(where: { $0.id == deck.id }) {
                result.append(deck)
            }
        }
        
        // 3. Update caches and observable property
        discoveryCache[key] = uniqueDecks
        
        DispatchQueue.main.async {
            self.availableDecks = uniqueDecks
        }
        
        return uniqueDecks
    }
    
    func refreshDecks() {
        discoveryCache.removeAll()
        resourceURLCache.removeAll()
        // Re-discover currently selected context if possible, or just clear.
        // Let GameView or other callers trigger re-discovery.
    }
        
    // Register a virtual deck (in-memory only)
    func registerVirtualDeck(_ deck: CardDeck) {
        deckCache[deck.id] = deck
    }
    
    /// What a story deck supports in the vocabulary games. Nil for bundled decks, which keep every option.
    func storyGameProfile(for metadata: DeckMetadata) -> StoryGameProfile? {
        guard let deck = deckCache[metadata.id], deck.isStoryDeck else { return nil }
        return StoryGameProfile(cards: deck.cards)
    }

    func loadDeck(from metadata: DeckMetadata) -> CardDeck? {
        // 1. Check Cache
        if let cached = deckCache[metadata.id] {
            self.loadedDeck = cached // Update observable property
            return cached
        }
        
        // 2. Check if Virtual (should be in cache if registered, but safeguard)
        if metadata.folderName == "Virtual" {
            print("DEBUG: Checking cache for virtual deck ID: \(metadata.id)")
            if let cached = deckCache[metadata.id] {
                 self.loadedDeck = cached // Update observable property
                 return cached
            }
            print("Error: Virtual deck \(metadata.id) not found in cache. Cache keys: \(deckCache.keys)")
            self.errorMessage = "Virtual deck \(metadata.id) not found in cache."
            return nil
        }
        
        // 3. Load from File
        guard let url = resolveURL(folderName: metadata.folderName, filename: metadata.filename) else {
            print("Starting load for deck: \(metadata.title)")
            print("Failed to resolve URL for deck: \(metadata.title), folder: \(metadata.folderName), file: \(metadata.filename)")
            self.errorMessage = "Could not find deck file for \(metadata.title)"
            return nil
        }
        
        do {
            let data = try Data(contentsOf: url)
            var deck = try JSONDecoder().decode(CardDeck.self, from: data)
            
            // Enrich with folder name for image resolution relative to deck
            deck.baseFolderName = metadata.folderName
            
            // Cache it
            deckCache[metadata.id] = deck
            self.loadedDeck = deck // Update observable property
            return deck
        } catch {
            print("Failed to load deck: \(error)")
            errorMessage = "Failed to load deck: \(error.localizedDescription)"
            return nil
        }
    }
        
    // Discover unique tags across all decks for a language
    // Discover unique tags across all decks for a language, with counts
    // Discover unique tags across all decks for a language, with counts
    func discoverTags(language: Language, level: LearningLevel? = nil, limitDeck: DeckMetadata? = nil) -> [String: Int] {
        let decks: [DeckMetadata]
        if let limit = limitDeck {
            decks = [limit]
        } else {
            decks = discoverDecks(language: language, level: level)
        }
        
        var tagCounts = [String: Int]()
        
        for meta in decks {
             // We need to load the deck to see its cards/tags
             if let url = resolveURL(folderName: meta.folderName, filename: meta.filename) {
                 do {
                     let data = try Data(contentsOf: url)
                     let deck = try JSONDecoder().decode(CardDeck.self, from: data)
                     for card in deck.cards {
                         if let cardTags = card.tags {
                             for tag in cardTags {
                                 tagCounts[tag] = (tagCounts[tag] ?? 0) + 1
                             }
                         }
                     }
                 } catch {
                     print("Error scanning tags for \(meta.title): \(error)")
                 }
             }
        }
        
        return tagCounts
    }
    
    // Discover tags grouped by domain
    func discoverDomainTags(language: Language, level: LearningLevel? = nil, limitDeck: DeckMetadata? = nil) -> [DomainGroup] {
        if loadedTaxonomy.isEmpty {
            loadTagTaxonomy()
        }
        
        let rawCounts = discoverTags(language: language, level: level, limitDeck: limitDeck)
        var groupedDomains: [DomainGroup] = []
        var assignedTags = Set<String>()
        
        // 1. Map known domains
        for (domainName, domainData) in loadedTaxonomy {
            var groupTags: [TagWithCount] = []
            
            for (tagName, tagDetail) in domainData.tags {
                if let count = rawCounts[tagName], count > 0 {
                    groupTags.append(TagWithCount(id: tagName, description: tagDetail.description, count: count))
                    assignedTags.insert(tagName)
                }
            }
            
            if !groupTags.isEmpty {
                // Sort by count desc, then name
                groupTags.sort { $0.count == $1.count ? $0.id < $1.id : $0.count > $1.count }
                groupedDomains.append(DomainGroup(id: domainName, description: domainData.description, tags: groupTags))
            }
        }
        
        // 2. Find "Other" tags (those in rawCounts but not in taxonomy)
        var otherTags: [TagWithCount] = []
        for (tagName, count) in rawCounts {
            if !assignedTags.contains(tagName) {
                // Try to guess a description or leave blank
                 otherTags.append(TagWithCount(id: tagName, description: "Uncategorized tag", count: count))
            }
        }
        
        if !otherTags.isEmpty {
            otherTags.sort { $0.count == $1.count ? $0.id < $1.id : $0.count > $1.count }
            groupedDomains.append(DomainGroup(id: "Other", description: "Miscellaneous tags not in the main taxonomy.", tags: otherTags))
        }
        
        // Sort Domains: Maybe enforce a specific order if keys are arbitrary?
        // For now, alphabetical is okay, or we could add an 'order' field to JSON later.
        // Let's hardcode "Other" to be last if we sort.
        groupedDomains.sort {
            if $0.id == "Other" { return false }
            if $1.id == "Other" { return true }
            return $0.id < $1.id
        }
        
        return groupedDomains
    }
    
    private func loadTagTaxonomy() {
        guard let url = resolveURL(folderName: nil, filename: "tag_taxonomy.json") else {
            print("Tag Taxonomy file not found")
            return
        }
        
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            self.loadedTaxonomy = try decoder.decode([String: TagTaxonomy].self, from: data)
            print("DEBUG: Loaded taxonomy with \(loadedTaxonomy.keys.count) domains")
        } catch {
            print("Error loading tag taxonomy: \(error)")
        }
    }
    
    // Create a virtual deck from multiple tags (cards matching ANY tag)
    func createVirtualDeck(tags: Set<String>, language: Language, level: LearningLevel? = nil, limitDeck: DeckMetadata? = nil) -> CardDeck {
        let decks: [DeckMetadata]
        if let limit = limitDeck {
            decks = [limit]
        } else {
            decks = discoverDecks(language: language, level: level)
        }

        var combinedCards: [LearningCard] = []
        var seenCardIds = Set<String>()

        for meta in decks {
            if let url = resolveURL(folderName: meta.folderName, filename: meta.filename) {
                do {
                    let data = try Data(contentsOf: url)
                    let deck = try JSONDecoder().decode(CardDeck.self, from: data)
                    let matching = deck.cards.filter { card in
                        guard let cardTags = card.tags else { return false }
                        return !tags.isDisjoint(with: cardTags)
                    }
                    for card in matching where !seenCardIds.contains(card.id) {
                        seenCardIds.insert(card.id)
                        combinedCards.append(card)
                    }
                } catch {
                    print("Error loading deck for virtual creation: \(error)")
                }
            }
        }

        let sortedTags = tags.sorted()
        let tagSlug = sortedTags.map { $0.lowercased().replacingOccurrences(of: " ", with: "_") }.joined(separator: "+")
        let levelSuffix = level?.rawValue ?? "All"
        let virtualId = "virtual_\(language.code)_\(tagSlug)_\(levelSuffix)"
        let title = "Focus: \(sortedTags.joined(separator: ", "))"

        return CardDeck(
            id: virtualId,
            language: language,
            level: level ?? .intermediate,
            title: title,
            description: "\(combinedCards.count) cards matching \(sortedTags.count) topic\(sortedTags.count == 1 ? "" : "s")",
            cards: combinedCards.shuffled(),
            supportedModes: [.flashcards, .memoryMatch],
            baseFolderName: nil
        )
    }

    // Create a virtual deck from a specific tag (convenience wrapper)
    func createVirtualDeck(tag: String, language: Language, level: LearningLevel? = nil, limitDeck: DeckMetadata? = nil) -> CardDeck {
        return createVirtualDeck(tags: [tag], language: language, level: level, limitDeck: limitDeck)
    }
    
    // Internal helper to reuse logic
    private func internalDiscover(language: Language?, level: LearningLevel?, proficiency: Int? = nil) -> [DeckMetadata] {
        var discoveredDecks: [DeckMetadata] = []
        let fm = FileManager.default
        
        // 1. Check local resources directory first (development)
        // Use a more robust way to find the local data path during development
        #if DEBUG
        // This is a convenience for local dev, we try a few relative paths
        let processInfo = ProcessInfo.processInfo
        let envPath = processInfo.environment["PROJECT_DIR"]
        let basePaths = [
            envPath,
            "/Users/alanglass/_dev_local/Learn Comp Input/LearnCI/LearnCI",
            "/Users/alanglass/Documents/dev/_AI/LearnCI/LearnCI"
        ].compactMap { $0 }
        
        for base in basePaths {
            let localDataPath = (base as NSString).appendingPathComponent("Resources/Data")
            if fm.fileExists(atPath: localDataPath), let enumerator = fm.enumerator(atPath: localDataPath) {
                while let path = enumerator.nextObject() as? String {
                    if path.hasSuffix(".json") {
                        let fullPath = (localDataPath as NSString).appendingPathComponent(path)
                        let fileURL = URL(fileURLWithPath: fullPath)
                        let folderName = fileURL.deletingLastPathComponent().lastPathComponent
                        
                        if let metadata = peekDeckMetadata(at: fileURL, folderName: folderName) {
                            processMetadata(metadata, language: language, level: level, proficiency: proficiency, into: &discoveredDecks)
                        }
                    }
                }
            }
        }
        #endif
        
        // 2. Check Bundle robustly (Fallback/Production)
        let bundleURL = Bundle.main.bundleURL
        if let enumerator = fm.enumerator(at: bundleURL, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let fileURL as URL in enumerator {
                if fileURL.pathExtension == "json" {
                    let folderName = fileURL.deletingLastPathComponent().lastPathComponent
                    if let metadata = peekDeckMetadata(at: fileURL, folderName: folderName) {
                        let langMatch = language == nil || metadata.language == language!
                        let deckProficiency = metadata.proficiencyLevel ?? LevelManager.shared.normalize(metadata.level)
                        
                        let levelMatch: Bool
                        if let targetProf = proficiency {
                             levelMatch = (deckProficiency == targetProf)
                        } else if let targetLevel = level {
                            if let deckLevel = metadata.level {
                                levelMatch = deckLevel == targetLevel
                            } else {
                                let targetProf = LevelManager.shared.normalize(targetLevel)
                                levelMatch = deckProficiency == targetProf
                            }
                        } else {
                            levelMatch = true // No filter
                        }
                        
                        if langMatch && levelMatch {
                            // Ensure we don't add duplicates if already found in local path
                            if !discoveredDecks.contains(where: { $0.id == metadata.id }) {
                                discoveredDecks.append(metadata)
                            }
                        }
                    }
                }
            }
        }
        
        return discoveredDecks
    }
    
    func findDeckMetadata(id: String) -> DeckMetadata? {
        // Scan everything (nil filters) and find by ID
        // Optimization: We could stop early, but reuse is cleaner for now.
        return internalDiscover(language: nil, level: nil).first { $0.id == id }
    }

    private func peekDeckMetadata(at url: URL, folderName: String) -> DeckMetadata? {
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            // USE SKELETON: We only need the top-level info, omitting the potentially massive 'cards' array.
            let skeleton = try decoder.decode(DeckMetadataSkeleton.self, from: data)
            let metadata = DeckMetadata(
                id: skeleton.id,
                title: skeleton.title,
                description: skeleton.description,
                language: skeleton.language,
                level: skeleton.level,
                proficiencyLevel: skeleton.proficiencyLevel,
                folderName: folderName,
                filename: url.lastPathComponent,
                supportedModes: skeleton.supportedModes ?? [.flashcards], // Default to flashcards
                gameConfiguration: skeleton.gameConfiguration,
                coverImage: skeleton.coverImage
            )
            return metadata
        } catch {
            return nil
        }
    }
    
    private func processMetadata(_ metadata: DeckMetadata, language: Language?, level: LearningLevel?, proficiency: Int?, into discoveredDecks: inout [DeckMetadata]) {
        let langMatch = language == nil || metadata.language == language!
        let deckProficiency = metadata.proficiencyLevel ?? LevelManager.shared.normalize(metadata.level)
        
        let levelMatch: Bool
        if let targetProf = proficiency {
             levelMatch = (deckProficiency == targetProf)
        } else if let targetLevel = level {
            if let deckLevel = metadata.level {
                levelMatch = deckLevel == targetLevel
            } else {
                let targetProf = LevelManager.shared.normalize(targetLevel)
                levelMatch = deckProficiency == targetProf
            }
        } else {
            levelMatch = true // No filter
        }
        
        if langMatch && levelMatch {
            if !discoveredDecks.contains(where: { $0.id == metadata.id }) {
                discoveredDecks.append(metadata)
            }
        }
    }
    
    // Load a specific deck
    func loadDeck(metadata: DeckMetadata) {
        self.errorMessage = nil
        let key = metadata.id
        
        if let cached = deckCache[key] {
            self.loadedDeck = cached
            return
        }
        
        // Clear stale deck synchronously to prevent UI from reading old data during async load
        self.loadedDeck = nil
        
        if let url = resolveURL(folderName: metadata.folderName, filename: metadata.filename) {
            decodeAndSet(from: url, key: key, folderName: metadata.folderName)
        } else {
            self.errorMessage = "Could not find deck file for \(metadata.title)"
        }
    }

    // Helper to resolve the URL for a resource.
    // NOTE: For Assets.xcassets, we can't get a URL.
    // If this returns nil, UI should try UIImage(named: filename).
    func resolveURL(folderName: String?, filename: String) -> URL? {
        if let url = StoryCardMediaCatalog.shared.url(folderName: folderName, filename: filename) {
            return url
        }

        let cacheKey = "\(folderName ?? "root")/\(filename)"
        if let cached = resourceURLCache[cacheKey] {
            return cached
        }
        
        let name = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        
        print("DEBUG: Looking for \(filename) (Folder: \(folderName ?? "nil"))")
        
        // 2. Specific Bundle Subdirectories
        var subdirectories = [String]()
        if let folder = folderName {
            subdirectories.append("Resources/Data/\(folder)")
            subdirectories.append("Resources/Images/\(folder)")
            subdirectories.append("Data/\(folder)")
            subdirectories.append("Images/\(folder)")
        }
        subdirectories.append("Resources/Images")
        subdirectories.append("Resources/Data")
        subdirectories.append("Images")
        subdirectories.append("Data")
        
        for subDir in subdirectories {
            if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: subDir) {
                print("DEBUG: Found in subdirectory: \(subDir)")
                resourceURLCache[cacheKey] = url
                return url
            }
        }
        
        // 3. Fallback: Standard flattened bundle search
        if let url = Bundle.main.url(forResource: name, withExtension: ext) {
            print("DEBUG: Found in root/flattened bundle")
            resourceURLCache[cacheKey] = url
            return url
        }
        
        print("DEBUG: FAILED to find \(filename) in Bundle")
        // 4. Fallback: Recursive Search (Slowest, use as last resort)
        let fm = FileManager.default
        if let enumerator = fm.enumerator(at: Bundle.main.bundleURL, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let fileURL as URL in enumerator {
                if fileURL.lastPathComponent.lowercased() == filename.lowercased() {
                    print("DEBUG: Found via recursive search at: \(fileURL)")
                    resourceURLCache[cacheKey] = fileURL
                    return fileURL
                }
            }
        }
        
        // If file not found in bundle, it might be in Assets.xcassets.
        return nil 
    }
    
    // NEW: Helper to load image transparently from either File or Asset
    func loadImage(folderName: String?, filename: String) -> UIImage? {
        // 1. Try file URL first
        if let url = resolveURL(folderName: folderName, filename: filename),
           let image = UIImage(contentsOfFile: url.path) {
            return image
        }
        
        // 2. Try Asset Catalog (stripping extension)
        let name = (filename as NSString).deletingPathExtension
        if let image = UIImage(named: name) {
            return image
        }
        
        return nil
    }

    // Legacy/Convenience: Load cards for a specific Language and Level (picks first available)
    func loadCards(language: Language, level: LearningLevel) {
        self.errorMessage = nil
        let decks = discoverDecks(language: language, level: level)
        
        if let first = decks.first {
            self.loadDeck(metadata: first)
        } else {
            self.loadedDeck = self.createFallbackDeck(language: language, level: level)
        }
    }
    
    private func decodeAndSet(from url: URL, key: String, folderName: String) {
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            var deck = try decoder.decode(CardDeck.self, from: data)
            deck.baseFolderName = folderName
            
            DispatchQueue.main.async {
                self.deckCache[key] = deck
                self.loadedDeck = deck
            }
        } catch {
            print("Error loading deck: \(error)")
            DispatchQueue.main.async {
                self.errorMessage = "Failed to load \(url.lastPathComponent): \(error.localizedDescription)"
            }
        }
    }
    
    // Fetch a deterministic Word of the Day based on language and level
    func fetchWordOfDay(language: Language, level: LearningLevel) async -> (card: LearningCard, folder: String, deckTitle: String, deckDescription: String?)? {
        // Ensure discovery is done and get results immediately
        let decks = discoverDecks(language: language, level: level)
        
        guard let metadata = decks.first else { 
            print("Word of Day: No decks found for \(language.rawValue) \(level.rawValue)")
            return nil 
        }
        
        guard let finalURL = resolveURL(folderName: metadata.folderName, filename: metadata.filename) else { return nil }
        
        do {
            let data = try Data(contentsOf: finalURL)
            let deck = try JSONDecoder().decode(CardDeck.self, from: data)
            guard !deck.cards.isEmpty else { return nil }
            
            // Seed based on current date
            let calendar = Calendar.current
            let day = calendar.ordinality(of: .day, in: .year, for: Date()) ?? 1
            let year = calendar.component(.year, from: Date())
            let seed = day + year
            
            let index = seed % deck.cards.count
            return (deck.cards[index], metadata.folderName, metadata.title, metadata.description)
        } catch {
            print("Error fetching word of day: \(error)")
            return nil
        }
    }
    
    // Inspirational Quotes support
    func loadQuotes() {
        guard let url = resolveURL(folderName: nil, filename: "quotes.json") else {
            print("Quotes file not found")
            return
        }
        
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            self.inspirationalQuotes = try decoder.decode([InspirationalQuote].self, from: data)
        } catch {
            print("Error loading quotes: \(error)")
        }
    }
    
    // Layout Configuration Support
    func loadLayouts() {
        guard let url = resolveURL(folderName: nil, filename: "layouts.json") else {
            print("Layouts file not found")
            return
        }
        
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            let container = try decoder.decode(LayoutsContainer.self, from: data)
            self.layoutPresets = container.presets
            print("DEBUG: Loaded \(container.presets.count) layout presets")
        } catch {
            print("Error loading layouts: \(error)")
        }
    }
    
    func configuration(for preset: GameConfiguration.Preset) -> GameConfiguration {
        if layoutPresets.isEmpty {
            loadLayouts()
        }
        
        // Find matching preset by key (mapped from enum)
        if let match = layoutPresets.first(where: { $0.id == preset.key }) {
             return match.toGameConfiguration()
        }
        
        // Fallback to hardcoded defaults (legacy behavior via static factory)
        return GameConfiguration.from(preset: preset)
    }
    
    func getRandomQuote() -> InspirationalQuote? {
        if inspirationalQuotes.isEmpty {
            loadQuotes()
        }
        return inspirationalQuotes.randomElement()
    }
    
    private func createFallbackDeck(language: Language, level: LearningLevel) -> CardDeck {
        return CardDeck(
            id: "fallback",
            language: language,
            level: level,
            title: "No Decks Found",
            description: "No decks match your criteria.",
            cards: [
                LearningCard(id: "f1", wordTarget: "Add Data", wordNative: "Please add JSON", sentenceTarget: "Add resources to Data folder", sentenceNative: "No matching decks found for \(language.rawValue) (\(level.rawValue))", audioWordFile: nil, audioSentenceFile: nil)
            ],
            baseFolderName: nil
        )
    }
}
