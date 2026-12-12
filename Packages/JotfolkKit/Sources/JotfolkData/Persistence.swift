import Foundation
import SwiftData

/// Builds the app's SwiftData container.
public enum Persistence {
    /// The CloudKit container identifier. Used once iCloud sync is turned on (needs a paid
    /// Apple Developer account).
    public static let cloudKitContainerIdentifier = "iCloud.com.jotfolk.app"

    /// Creates the model container.
    ///
    /// - Parameters:
    ///   - inMemory: Keep everything in memory (tests and previews).
    ///   - cloudSync: Sync with the user's private iCloud database. Off until the app has the
    ///     iCloud entitlement; `.none` is passed explicitly so SwiftData never tries on its own.
    public static func makeContainer(inMemory: Bool = false, cloudSync: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let configuration = ModelConfiguration(
            "Jotfolk",
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            cloudKitDatabase: cloudSync ? .private(cloudKitContainerIdentifier) : .none
        )
        return try ModelContainer(
            for: schema,
            migrationPlan: JotfolkMigrationPlan.self,
            configurations: [configuration]
        )
    }
}
